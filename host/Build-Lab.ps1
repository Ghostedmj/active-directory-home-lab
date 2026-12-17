<#
.SYNOPSIS
    Builds the whole lab, from nothing to a verified domain with one joined client.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\host\Build-Lab.ps1
#>
[CmdletBinding()]
param()

. "$PSScriptRoot\Lab.Common.ps1"
$step = "$PSScriptRoot\Invoke-LabStep.ps1"
$vms = Invoke-VBox @('list', 'vms')
$running = Invoke-VBox @('list', 'runningvms')

foreach ($name in 'DC01', 'CLIENT01') {
    if (-not ($vms -match "^`"$name`"")) { & "$PSScriptRoot\New-LabVM.ps1" -Name $name }
    elseif (-not ($running -match "^`"$name`"")) { Invoke-VBox @('startvm', $name, '--type=headless') | Out-Null }
    Wait-Guest $name
}

& $step -VM DC01 -Script 01-dc-network.ps1
& $step -VM DC01 -Script 02-dc-promote.ps1
Wait-Guest DC01 -TimeoutMin 25 -Reason 'Active Directory to start' -Test @'
try { Get-ADDomain -ErrorAction Stop | Out-Null; if (Get-SmbShare SYSVOL -ErrorAction Stop) { 'READY' } } catch { }
'@
& $step -VM DC01 -Script 03-dc-dns-dhcp.ps1
& $step -VM DC01 -Script 04-dc-directory.ps1
& $step -VM DC01 -Script 05-dc-shares.ps1
& $step -VM DC01 -Script 06-dc-gpos.ps1
& $step -VM CLIENT01 -Script 07-client-join.ps1
& $step -VM CLIENT01 -Script 08-client-verify.ps1
& $step -VM DC01 -Script 09-dc-verify.ps1
& $step -VM CLIENT01 -Script 10-user-access.ps1 -AsTestUser
Write-Host 'Lab is built and verified.' -ForegroundColor Green
