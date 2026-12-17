# Step 6 (DC01): Group Policy for workstation security, drive mapping and user restrictions.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
Import-Module GroupPolicy, ActiveDirectory
$dn = (Get-ADDomain).DistinguishedName
$root = "OU=$($Lab.RootOu),$dn"

function Initialize-Gpo($Name, $Comment, [string[]]$Targets) {
    $gpo = Get-GPO -Name $Name -ErrorAction SilentlyContinue
    if (-not $gpo) { $gpo = New-GPO -Name $Name -Comment $Comment }
    foreach ($t in $Targets) {
        if ((Get-GPInheritance -Target $t).GpoLinks.DisplayName -notcontains $Name) { New-GPLink -Name $Name -Target $t | Out-Null }
    }
    $gpo
}
function Set-Policy($Gpo, $Key, $ValueName, $Type, $Value) {
    Set-GPRegistryValue -Name $Gpo -Key $Key -ValueName $ValueName -Type $Type -Value $Value | Out-Null
}

# --- 1. Workstation security ---
$g1 = 'LAB - Workstation Security'
Initialize-Gpo $g1 'Security baseline for client PCs' @("OU=Workstations,$root") | Out-Null
$system = 'HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\System'
Set-Policy $g1 $system 'InactivityTimeoutSecs' DWord 900
Set-Policy $g1 $system 'legalnoticecaption' String 'CORP home lab'
Set-Policy $g1 $system 'legalnoticetext' String 'Authorised users only. Activity on this lab computer may be logged.'
# LLMNR is an old name-lookup fallback that attackers abuse to capture password hashes.
Set-Policy $g1 'HKLM\Software\Policies\Microsoft\Windows NT\DNSClient' 'EnableMulticast' DWord 0
# Records every PowerShell script block in the event log.
Set-Policy $g1 'HKLM\Software\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' 'EnableScriptBlockLogging' DWord 1
foreach ($p in 'DomainProfile', 'PrivateProfile', 'PublicProfile') {
    Set-Policy $g1 "HKLM\Software\Policies\Microsoft\WindowsFirewall\$p" 'EnableFirewall' DWord 1
}

# --- 2. Map S: to the department share (Group Policy Preferences) ---
$g2 = 'LAB - Map Department Drive'
$gpo = Initialize-Gpo $g2 'Maps S: to \\DC01\Departments' @("OU=Users,$root")
$gpoDn = "CN={$($gpo.Id)},CN=Policies,CN=System,$dn"
$sysvol = "C:\Windows\SYSVOL\domain\Policies\{$($gpo.Id)}"
$drivesXml = "$sysvol\User\Preferences\Drives\Drives.xml"
if (-not (Test-Path $drivesXml)) {
    New-Item -ItemType Directory -Force (Split-Path $drivesXml) | Out-Null
    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<Drives clsid="{8FDDCC1A-0C3C-43cd-A6B4-71A6DF20DA8C}"><Drive clsid="{935D1B74-9CB8-4e3c-9914-7DD559B7A417}" name="S:" status="S:" image="2" changed="$stamp" uid="{$([guid]::NewGuid().ToString().ToUpper())}"><Properties action="U" thisDrive="NOCHANGE" allDrives="NOCHANGE" userName="" path="\\$env:COMPUTERNAME.$($Lab.DomainName)\Departments" label="Departments" persistent="0" useLetter="1" letter="S"/></Drive></Drives>
"@
    [IO.File]::WriteAllText($drivesXml, $xml)

    # There is no cmdlet for drive maps, so register the preference extension and raise the GPO's user version by hand.
    $ext = '[{00000000-0000-0000-0000-000000000000}{2EA1A81B-48E5-45E9-8BB7-A6E3AC170006}]' +
           '[{5794DAFD-BE60-433F-88A2-1A31939AC01F}{2EA1A81B-48E5-45E9-8BB7-A6E3AC170006}]'
    $version = [int](Get-ADObject $gpoDn -Properties versionNumber).versionNumber + 65536
    Set-ADObject $gpoDn -Replace @{ gPCUserExtensionNames = $ext; versionNumber = $version }
    Set-Content "$sysvol\GPT.INI" "[General]`r`nVersion=$version`r`ndisplayName=New Group Policy Object" -Encoding Ascii
}

# --- 3. Block Control Panel and Settings for everyone except IT ---
$g3 = 'LAB - Standard User Restrictions'
$targets = $Lab.Departments | Where-Object { $_ -ne 'IT' } | ForEach-Object { "OU=$_,OU=Users,$root" }
Initialize-Gpo $g3 'Hides Control Panel and Settings for non-IT staff' $targets | Out-Null
Set-Policy $g3 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoControlPanel' DWord 1

'--- Group Policy objects ---'
Get-GPO -All | Sort-Object DisplayName | Format-Table DisplayName, GpoStatus, @{ n = 'UserVer'; e = { $_.User.DSVersion } }, @{ n = 'ComputerVer'; e = { $_.Computer.DSVersion } } -AutoSize | Out-String -Width 140
'--- Where they are linked ---'
Get-ADOrganizationalUnit -Filter * -SearchBase $root | ForEach-Object {
    $links = (Get-GPInheritance -Target $_.DistinguishedName).GpoLinks.DisplayName
    if ($links) { '{0,-45} {1}' -f ($_.DistinguishedName -replace ",$dn$"), ($links -join '; ') }
}
