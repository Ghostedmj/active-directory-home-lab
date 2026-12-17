# Shared helpers for the host-side scripts. Dot-source this file; do not run it directly.
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$Lab = Import-PowerShellDataFile "$RepoRoot\config\lab.psd1"
if (Test-Path "$RepoRoot\config\lab.local.psd1") {
    $local = Import-PowerShellDataFile "$RepoRoot\config\lab.local.psd1"
    foreach ($key in $local.Keys) { $Lab[$key] = $local[$key] }
}

$VBoxManage = "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe"
$GuestAdditionsIso = "$env:ProgramFiles\Oracle\VirtualBox\VBoxGuestAdditions.iso"
$SecretsDir = Join-Path $Lab.LabRoot 'secrets'
$PowerShellExe = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'

function Invoke-VBox {
    <# Runs VBoxManage, returns its output, and throws if it fails (unless -AllowFailure). #>
    param([Parameter(Mandatory)][string[]]$Arguments, [switch]$AllowFailure)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $output = & $VBoxManage @Arguments 2>&1 | ForEach-Object { "$_" } }
    finally { $ErrorActionPreference = $previous }
    $script:LastVBoxExitCode = $LASTEXITCODE
    if ($LASTEXITCODE -ne 0 -and -not $AllowFailure) {
        throw "VBoxManage $($Arguments[0]) $($Arguments[1]) failed ($LASTEXITCODE):`n$($output -join "`n")"
    }
    $output
}

function New-RandomPassword {
    <# Letters and digits only, so it types correctly on any keyboard layout. Always meets AD complexity. #>
    param([int]$Length = 20)
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789'
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $pick = {
        param($set)
        $b = New-Object byte[] 4
        $rng.GetBytes($b)
        $set[[int]([BitConverter]::ToUInt32($b, 0) % $set.Length)]
    }
    $chars = @(foreach ($s in $sets) { & $pick $s })
    $all = -join $sets
    while ($chars.Count -lt $Length) { $chars += & $pick $all }
    -join $chars
}

function Get-LabSecret {
    <# Returns a lab password, generating it on first use. Stored outside the repository. #>
    param([Parameter(Mandatory)][ValidateSet('administrator', 'dsrm', 'newuser')][string]$Name)
    New-Item -ItemType Directory -Force $SecretsDir | Out-Null
    $path = Join-Path $SecretsDir "$Name.secret"
    if (-not (Test-Path $path)) { [IO.File]::WriteAllText($path, (New-RandomPassword)) }
    [IO.File]::ReadAllText($path)
}

function Get-GuestAuth {
    Get-LabSecret administrator | Out-Null
    @('--username=Administrator', "--passwordfile=$SecretsDir\administrator.secret")
}

function Invoke-GuestCommand {
    <# Runs a short PowerShell command in the VM and returns its output. #>
    param([string]$VM, [string]$Command, [int]$TimeoutSec = 60, [switch]$AllowFailure)
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ProgressPreference='SilentlyContinue'; $Command"))
    $vboxArgs = @('guestcontrol', $VM, 'run', "--exe=$PowerShellExe") + (Get-GuestAuth) +
        @("--timeout=$($TimeoutSec * 1000)", '--wait-stdout', '--wait-stderr', '--', '-NoProfile', '-EncodedCommand', $encoded)
    Invoke-VBox $vboxArgs -AllowFailure:$AllowFailure
}

function Get-GuestBootTime {
    <# Returns the VM's last boot time as ticks, or $null when it is not answering. #>
    param([string]$VM)
    $out = Invoke-GuestCommand $VM '(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.Ticks' -TimeoutSec 45 -AllowFailure
    if ($script:LastVBoxExitCode -eq 0 -and "$out" -match '(\d{18})') { [long]$Matches[1] }
}

function Wait-Guest {
    <# Waits until a command in the VM prints READY. #>
    param([string]$VM, [string]$Test = "'READY'", [int]$TimeoutMin = 20, [string]$Reason = 'guest to respond')
    Write-Host "[$VM] Waiting for $Reason..."
    $deadline = (Get-Date).AddMinutes($TimeoutMin)
    while ((Get-Date) -lt $deadline) {
        $out = Invoke-GuestCommand $VM $Test -TimeoutSec 60 -AllowFailure
        # Check the exit code and match case: VirtualBox's own error text contains "not ready".
        if ($script:LastVBoxExitCode -eq 0 -and "$out" -cmatch '\bREADY\b') { return }
        Start-Sleep -Seconds 10
    }
    throw "[$VM] Timed out after $TimeoutMin minutes waiting for $Reason."
}

function Wait-GuestRestart {
    <# Waits until Windows in the VM has booted more recently than $Before (from Get-GuestBootTime). #>
    param([string]$VM, [long]$Before, [int]$TimeoutMin = 25)
    Write-Host "[$VM] Restarting..."
    $deadline = (Get-Date).AddMinutes($TimeoutMin)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 10
        $now = Get-GuestBootTime $VM
        if ($now -and $now -gt $Before) { return }
    }
    throw "[$VM] Did not come back after a restart within $TimeoutMin minutes."
}

function Save-LabScreenshot {
    param([string]$VM, [string]$Name)
    $dir = "$RepoRoot\docs\images"
    New-Item -ItemType Directory -Force $dir | Out-Null
    Invoke-VBox @('controlvm', $VM, 'screenshotpng', "$dir\$Name.png") | Out-Null
}

function Hide-LabSecret {
    <# Removes every lab password from text before it is written to a log. #>
    param([string[]]$Text)
    $secrets = Get-ChildItem $SecretsDir -Filter *.secret | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }
    foreach ($line in $Text) {
        foreach ($s in $secrets) { $line = $line.Replace($s, '********') }
        $line
    }
}
