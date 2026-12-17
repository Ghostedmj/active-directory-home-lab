# Step 2 (DC01): install Active Directory Domain Services and create a new forest.
# The server restarts at the end, which completes the promotion.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1

if ((Get-CimInstance Win32_ComputerSystem).DomainRole -ge 4) { "Already a domain controller."; exit 0 }

'Installing the AD DS and DNS roles...'
Install-WindowsFeature AD-Domain-Services, DNS -IncludeManagementTools |
    Select-Object Success, RestartNeeded, ExitCode | Format-List | Out-String

"Creating forest $($Lab.DomainName)..."
$dsrm = ConvertTo-SecureString $env:LAB_DSRM_PW -AsPlainText -Force
$result = Install-ADDSForest -DomainName $Lab.DomainName -DomainNetbiosName $Lab.NetbiosName `
    -ForestMode WinThreshold -DomainMode WinThreshold -InstallDns `
    -SafeModeAdministratorPassword $dsrm -NoRebootOnCompletion -Force -WarningAction SilentlyContinue
$result | Select-Object Status, Message, RebootRequired | Format-List | Out-String -Width 160
if ("$($result.Status)" -ne 'Success') { exit 1 }

# Must be scheduled from here: until it restarts, a new DC refuses new sign-ins, so the host cannot do it.
shutdown.exe /r /t 20
'RESTARTING'
