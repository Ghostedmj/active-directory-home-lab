# Runs once, automatically, at the first sign-in after Windows Setup.
# Installs VirtualBox Guest Additions so the host can run scripts in this VM, then restarts.
New-Item -ItemType Directory -Force C:\Lab | Out-Null
Start-Transcript C:\Lab\firstlogon.log

# Keep the VM awake and stop pop-ups that would get in the way.
powercfg.exe /change monitor-timeout-ac 0
powercfg.exe /change standby-timeout-ac 0
New-Item 'HKLM:\SYSTEM\CurrentControlSet\Control\Network\NewNetworkWindowOff' -Force | Out-Null
if ((Get-CimInstance Win32_OperatingSystem).ProductType -ne 1) {
    Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\ServerManager' DoNotOpenServerManagerAtLogon 1 -Type DWord
}

$drive = Get-PSDrive -PSProvider FileSystem | Where-Object { Test-Path "$($_.Root)VBoxWindowsAdditions.exe" } | Select-Object -First 1
if (-not $drive) { throw 'Guest Additions CD not found.' }
$root = $drive.Root

# Trust Oracle's driver certificates first; otherwise the silent install stops at a prompt.
foreach ($cert in Get-ChildItem "${root}cert\vbox*.cer") {
    & "${root}cert\VBoxCertUtil.exe" add-trusted-publisher $cert.FullName --root $cert.FullName
}
$p = Start-Process "${root}VBoxWindowsAdditions.exe" -ArgumentList '/S' -Wait -PassThru
"Guest Additions installer exit code: $($p.ExitCode)"

Stop-Transcript
Set-Content C:\Lab\firstlogon-done.txt (Get-Date -Format o)
shutdown.exe /r /t 5
