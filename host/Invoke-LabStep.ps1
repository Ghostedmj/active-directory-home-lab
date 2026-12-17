<#
.SYNOPSIS
    Copies one guest script into a VM, runs it there, and saves its real output to docs/logs.
.EXAMPLE
    .\Invoke-LabStep.ps1 -VM DC01 -Script 01-dc-network.ps1
.EXAMPLE
    .\Invoke-LabStep.ps1 -VM DC01 -Script 02-dc-promote.ps1   # restarts the VM and waits for it
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('DC01', 'CLIENT01')][string]$VM,
    [Parameter(Mandatory)][string]$Script,
    [int]$TimeoutMin = 45,
    [switch]$AsTestUser   # run as the ordinary domain user from lab.psd1 instead of Administrator
)

. "$PSScriptRoot\Lab.Common.ps1"
$source = "$RepoRoot\guest\$Script"
if (-not (Test-Path $source)) { throw "No such guest script: $source" }
$auth = Get-GuestAuth

Write-Host "[$VM] Running $Script"
Invoke-VBox (@('guestcontrol', $VM, 'copyto') + $auth + @('--target-directory=C:\Lab\', $source,
    "$RepoRoot\config\lab.psd1", "$RepoRoot\config\users.csv")) | Out-Null

if ($AsTestUser) {
    Get-LabSecret newuser | Out-Null
    $auth = @("--username=$($Lab.TestUser)", "--domain=$($Lab.NetbiosName)", "--passwordfile=$SecretsDir\newuser.secret")
}

# Passwords travel as environment variables, so they never appear in a script or a log.
$secretEnv = @()
if (-not $AsTestUser) {
    $secretEnv = @("--putenv=LAB_ADMIN_PW=$(Get-LabSecret administrator)", "--putenv=LAB_DSRM_PW=$(Get-LabSecret dsrm)",
        "--putenv=LAB_USER_PW=$(Get-LabSecret newuser)")
}
$run = @('guestcontrol', $VM, 'run', "--exe=$PowerShellExe") + $auth +
    @("--timeout=$($TimeoutMin * 60000)", '--wait-stdout', '--wait-stderr') + $secretEnv +
    @('--', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "C:\Lab\$Script")
$bootTime = Get-GuestBootTime $VM
$output = Invoke-VBox $run -AllowFailure
$exit = $script:LastVBoxExitCode

$logDir = "$RepoRoot\docs\logs"
New-Item -ItemType Directory -Force $logDir | Out-Null
$status = if ($exit -eq 0) { 'SUCCESS' } else { "FAILED (exit $exit)" }
$log = @("# $Script on $VM - $(Get-Date -Format 'yyyy-MM-dd HH:mm') - $status", '') + (Hide-LabSecret $output)
[IO.File]::WriteAllLines("$logDir\$([IO.Path]::GetFileNameWithoutExtension($Script)).log", [string[]]$log)
$log | ForEach-Object { Write-Host $_ }

if ($exit -ne 0) { throw "[$VM] $Script failed. See docs\logs." }
if ($output -ccontains 'RESTARTING') { Wait-GuestRestart $VM -Before $bootTime }
