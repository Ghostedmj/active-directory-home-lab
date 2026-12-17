# Step 4 (DC01): password policies, OUs, groups, users and help desk delegation.
# Safe to run again: anything that already exists is left alone.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
Import-Module ActiveDirectory
$domain = Get-ADDomain
$dn = $domain.DistinguishedName
$root = "OU=$($Lab.RootOu),$dn"
$password = ConvertTo-SecureString $env:LAB_USER_PW -AsPlainText -Force

# --- Domain password and lockout policy ---
Set-ADDefaultDomainPasswordPolicy -Identity $Lab.DomainName -MinPasswordLength 12 -ComplexityEnabled $true `
    -PasswordHistoryCount 24 -MaxPasswordAge 90.00:00:00 -MinPasswordAge 1.00:00:00 `
    -LockoutThreshold 5 -LockoutDuration 00:15:00 -LockoutObservationWindow 00:15:00

# --- Recycle Bin, so deleted objects can be restored ---
if (-not (Get-ADOptionalFeature 'Recycle Bin Feature').EnabledScopes) {
    Enable-ADOptionalFeature 'Recycle Bin Feature' -Scope ForestOrConfigurationSet -Target $Lab.DomainName -Confirm:$false -WarningAction SilentlyContinue
}

# --- Organizational units ---
function Add-Ou($Name, $Path) {
    if (-not (Get-ADOrganizationalUnit -LDAPFilter "(ou=$Name)" -SearchBase $Path -SearchScope OneLevel)) {
        New-ADOrganizationalUnit -Name $Name -Path $Path -ProtectedFromAccidentalDeletion $true
    }
}
Add-Ou $Lab.RootOu $dn
foreach ($ou in 'Users', 'Groups', 'Workstations', 'Servers', 'Admin Accounts') { Add-Ou $ou $root }
foreach ($dept in $Lab.Departments) { Add-Ou $dept "OU=Users,$root" }

# New computers land in Workstations instead of the default container, so GPOs reach them.
redircmp.exe "OU=Workstations,$root" | Out-Null

# --- Groups (AGDLP): users -> global role group (GG_) -> domain-local permission group (DL_) -> resource ---
function Add-Group($Name, $Scope, $Description) {
    if (-not (Get-ADGroup -LDAPFilter "(sAMAccountName=$Name)")) {
        New-ADGroup -Name $Name -GroupScope $Scope -GroupCategory Security -Path "OU=Groups,$root" -Description $Description
    }
}
foreach ($dept in $Lab.Departments) {
    Add-Group "GG_$dept" Global "Everyone in $dept"
    Add-Group "DL_${dept}_Share_RW" DomainLocal "Read/write access to the $dept folder"
    Add-ADGroupMember "DL_${dept}_Share_RW" -Members "GG_$dept"
}
Add-Group 'GG_HelpDesk' Global 'Can reset passwords and unlock accounts in the Users OU'
Add-Group 'GG_PrivilegedAdmins' Global 'Separate admin accounts; gets a stricter password policy'

# --- Users ---
foreach ($u in Import-Csv C:\Lab\users.csv) {
    $sam = "$($u.GivenName).$($u.Surname)".ToLower()
    if (-not (Get-ADUser -LDAPFilter "(sAMAccountName=$sam)")) {
        New-ADUser -Name "$($u.GivenName) $($u.Surname)" -DisplayName "$($u.GivenName) $($u.Surname)" `
            -GivenName $u.GivenName -Surname $u.Surname -SamAccountName $sam -UserPrincipalName "$sam@$($Lab.DomainName)" `
            -Department $u.Department -Title $u.Title -Path "OU=$($u.Department),OU=Users,$root" `
            -AccountPassword $password -ChangePasswordAtLogon ($sam -ne $Lab.TestUser) -Enabled $true
    }
    Add-ADGroupMember "GG_$($u.Department)" -Members $sam
}
Add-ADGroupMember 'GG_HelpDesk' -Members $Lab.TestUser

# Administrators use a separate account for admin work, never their everyday one.
if (-not (Get-ADUser -LDAPFilter '(sAMAccountName=adm.daniel.reyes)')) {
    New-ADUser -Name 'Daniel Reyes (Admin)' -SamAccountName 'adm.daniel.reyes' -UserPrincipalName "adm.daniel.reyes@$($Lab.DomainName)" `
        -Path "OU=Admin Accounts,$root" -AccountPassword $password -ChangePasswordAtLogon $true -Enabled $true
}
Add-ADGroupMember 'GG_PrivilegedAdmins' -Members 'adm.daniel.reyes'
Add-ADGroupMember 'Domain Admins' -Members 'adm.daniel.reyes'

# --- Fine-grained password policy for admins ---
if (-not (Get-ADFineGrainedPasswordPolicy -Filter "Name -eq 'PSO_PrivilegedAdmins'")) {
    New-ADFineGrainedPasswordPolicy -Name 'PSO_PrivilegedAdmins' -Precedence 10 -MinPasswordLength 16 -ComplexityEnabled $true `
        -PasswordHistoryCount 24 -MaxPasswordAge 60.00:00:00 -MinPasswordAge 1.00:00:00 `
        -LockoutThreshold 3 -LockoutDuration 00:30:00 -LockoutObservationWindow 00:30:00
    Add-ADFineGrainedPasswordPolicySubject 'PSO_PrivilegedAdmins' -Subjects 'GG_PrivilegedAdmins'
}

# --- Delegation: help desk can reset passwords and unlock accounts, and nothing else ---
$trustee = "$($domain.NetBIOSName)\GG_HelpDesk"
$usersOu = "OU=Users,$root"
foreach ($ace in "${trustee}:CA;Reset Password;user", "${trustee}:RPWP;pwdLastSet;user", "${trustee}:RPWP;lockoutTime;user") {
    dsacls.exe $usersOu /I:S /G $ace | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "dsacls failed for $ace" }
}

'--- Organizational units ---'
Get-ADOrganizationalUnit -Filter * -SearchBase $root | Sort-Object { ($_.DistinguishedName -split ',').Count }, Name | ForEach-Object DistinguishedName
''
'--- Users ---'
Get-ADUser -Filter * -SearchBase $root -Properties Department, Title | Sort-Object Department, Name |
    Format-Table Name, SamAccountName, Department, Title, Enabled -AutoSize | Out-String -Width 160
'--- Groups and members ---'
Get-ADGroup -Filter * -SearchBase $root | Sort-Object Name | ForEach-Object {
    '{0,-24} {1,-12} {2}' -f $_.Name, $_.GroupScope, ((Get-ADGroupMember $_ | ForEach-Object SamAccountName) -join ', ')
}
''
'--- Password policies ---'
Get-ADDefaultDomainPasswordPolicy | Format-List MinPasswordLength, PasswordHistoryCount, MaxPasswordAge, LockoutThreshold, LockoutDuration | Out-String
Get-ADFineGrainedPasswordPolicy -Filter * | Format-List Name, Precedence, MinPasswordLength, LockoutThreshold, AppliesTo | Out-String -Width 160
'--- Help desk delegation on the Users OU ---'
(Get-Acl "AD:\$usersOu").Access | Where-Object IdentityReference -eq $trustee |
    Format-Table IdentityReference, ActiveDirectoryRights, AccessControlType -AutoSize | Out-String -Width 160
