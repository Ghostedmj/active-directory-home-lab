# Step 9 (DC01): health check of the domain, including what users can and cannot do.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
Import-Module ActiveDirectory, GroupPolicy
$dn = (Get-ADDomain).DistinguishedName
$root = "OU=$($Lab.RootOu),$dn"
$script:failed = 0
function Test-Item($Name, [scriptblock]$Check) {
    $ok = try { [bool](& $Check) } catch { $false }
    if (-not $ok) { $script:failed++ }
    '{0}  {1}' -f $(if ($ok) { '[PASS]' } else { '[FAIL]' }), $Name
}

foreach ($s in 'NTDS', 'DNS', 'Kdc', 'Netlogon', 'DFSR', 'DHCPServer', 'W32Time') {
    Test-Item "Service $s is running" { (Get-Service $s).Status -eq 'Running' }
}
Test-Item 'SYSVOL and NETLOGON are shared' { @(Get-SmbShare SYSVOL, NETLOGON).Count -eq 2 }
foreach ($t in 'Connectivity', 'Advertising', 'SysVolCheck', 'Services', 'NetLogons', 'FsmoCheck', 'KnowsOfRoleHolders', 'MachineAccount') {
    Test-Item "dcdiag $t" { (dcdiag.exe /test:$t | Out-String) -match "passed test $t" }
}
Test-Item 'All 12 staff accounts exist and are enabled' { @(Get-ADUser -Filter 'Enabled -eq $true' -SearchBase "OU=Users,$root").Count -eq 12 }
Test-Item 'CLIENT01 is in the Workstations OU' { (Get-ADComputer CLIENT01).DistinguishedName -like "*OU=Workstations,$root" }
Test-Item 'CLIENT01 holds a DHCP lease' { Get-DhcpServerv4Lease -ScopeId $Lab.NetworkId | Where-Object HostName -like 'CLIENT01*' }
Test-Item 'Admins get the 16-character password policy' { (Get-ADUserResultantPasswordPolicy adm.daniel.reyes).MinPasswordLength -eq 16 }

# Act as the test user (IT, help desk) to check that permissions allow AND deny correctly.
$credential = New-Object PSCredential("$($Lab.NetbiosName)\$($Lab.TestUser)", (ConvertTo-SecureString $env:LAB_USER_PW -AsPlainText -Force))
# Ordinary users may not sign in to a DC, so use an LDAP bind for delegation and effective access for folders.
# tokenGroups (nested groups included) is only returned when the user is looked up by distinguished name.
$userDn = (Get-ADUser $Lab.TestUser).DistinguishedName
$userGroups = (Get-ADUser $userDn -Properties tokenGroups).tokenGroups | ForEach-Object Value
function Test-FolderAccess($Dept) {
    $acl = (Get-Acl "C:\Shares\Departments\$Dept").GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    [bool]($acl | Where-Object { $_.IdentityReference.Value -in $userGroups -and $_.FileSystemRights -band [Security.AccessControl.FileSystemRights]::ReadData })
}
Test-Item "$($Lab.TestUser) can open the IT folder" { Test-FolderAccess 'IT' }
Test-Item "$($Lab.TestUser) cannot open the HR folder" { -not (Test-FolderAccess 'HR') }
Test-Item 'Help desk can force a password change (delegated)' {
    Set-ADUser kofi.mensah -ChangePasswordAtLogon $true -Credential $credential -Server $env:COMPUTERNAME; $true
}
Test-Item 'Help desk cannot edit other attributes' {
    try { Set-ADUser kofi.mensah -Title 'Changed' -Credential $credential -Server $env:COMPUTERNAME; $false } catch { $true }
}
''
'--- FSMO roles ---'
netdom.exe query fsmo | Where-Object { $_ -and $_ -notmatch 'completed' }
''
'--- DHCP leases ---'
Get-DhcpServerv4Lease -ScopeId $Lab.NetworkId | Format-Table IPAddress, HostName, AddressState -AutoSize | Out-String
"$script:failed check(s) failed."
exit [int]($script:failed -gt 0)
