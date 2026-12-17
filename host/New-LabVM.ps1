<#
.SYNOPSIS
    Creates one lab VM and installs Windows in it without any clicking.
.EXAMPLE
    .\New-LabVM.ps1 -Name DC01
#>
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('DC01', 'CLIENT01')][string]$Name)

. "$PSScriptRoot\Lab.Common.ps1"
$spec = $Lab.VMs[$Name]
$windowsIso = $Lab[$spec.Iso]
$vmDir = Join-Path $Lab.LabRoot "vms\$Name"
$configIso = Join-Path $Lab.LabRoot "build\$Name-config.iso"

if (-not (Test-Path $windowsIso)) { throw "Windows ISO not found: $windowsIso" }
if ((Invoke-VBox @('list', 'vms')) -match "^`"$Name`"") { throw "A VM named $Name already exists. Nothing was changed." }

# ---------------------------------------------------------------- network ---
if (-not ((Invoke-VBox @('natnetwork', 'list')) -match "\b$($Lab.NetName)\b")) {
    Write-Host "Creating NAT network $($Lab.NetName) ($($Lab.NetCidr)), DHCP off because DC01 will provide it"
    Invoke-VBox @('natnetwork', 'add', "--netname=$($Lab.NetName)", "--network=$($Lab.NetCidr)", '--enable', '--dhcp=off') | Out-Null
}

# ------------------------------------------------------- answer-file ISO -----
function New-IsoFromFolder {
    <# Builds an ISO with the IMAPI2 component that ships with Windows, so no extra tools are needed. #>
    param([string]$Folder, [string]$IsoPath, [string]$Label)
    if (-not ('IsoWriter' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class IsoWriter {
    public static void Write(object comStream, string path) {
        IStream input = (IStream)comStream;
        IntPtr readPtr = Marshal.AllocHGlobal(4);
        try {
            using (FileStream output = File.Create(path)) {
                byte[] buffer = new byte[65536];
                while (true) {
                    input.Read(buffer, buffer.Length, readPtr);
                    int read = Marshal.ReadInt32(readPtr);
                    if (read == 0) break;
                    output.Write(buffer, 0, read);
                }
            }
        } finally { Marshal.FreeHGlobal(readPtr); }
    }
}
'@
    }
    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $image.FileSystemsToCreate = 3   # ISO9660 + Joliet
    $image.VolumeName = $Label
    $image.Root.AddTree($Folder, $false)
    [IsoWriter]::Write($image.CreateResultImage().ImageStream, $IsoPath)
}

Write-Host "[$Name] Building the answer-file ISO"
$password = Get-LabSecret administrator
$xml = [IO.File]::ReadAllText("$RepoRoot\config\autounattend.template.xml")
$productKey = ''
$localAccounts = ''
if ($spec.IsClient) {
    # Microsoft's published KMS client key for Windows 11 Pro. It only selects the edition; it does not activate Windows.
    $productKey = '<ProductKey><Key>W269N-WFGWX-YVC9B-4J6C9-T83GX</Key><WillShowUI>Never</WillShowUI></ProductKey>'
    $localAccounts = '<LocalAccounts><LocalAccount wcm:action="add"><Name>labadmin</Name><Group>Administrators</Group>' +
        "<Password><Value>$password</Value><PlainText>true</PlainText></Password></LocalAccount></LocalAccounts>"
}
$tokens = @{
    UILANGUAGE = $spec.UiLanguage; IMAGEINDEX = $spec.ImageIndex; PRODUCTKEY = $productKey
    COMPUTERNAME = $Name; TIMEZONE = $Lab.TimeZone; PASSWORD = $password; LOCALACCOUNTS = $localAccounts
}
foreach ($t in $tokens.Keys) { $xml = $xml.Replace("{{$t}}", "$($tokens[$t])") }
$null = [xml]$xml   # fail early if the XML is not well formed

$staging = Join-Path $Lab.LabRoot "build\$Name"
New-Item -ItemType Directory -Force $staging | Out-Null
try {
    [IO.File]::WriteAllText("$staging\autounattend.xml", $xml)
    Copy-Item "$RepoRoot\guest\firstlogon.ps1" $staging
    New-IsoFromFolder -Folder $staging -IsoPath $configIso -Label 'LABCONFIG'
}
finally { Remove-Item "$staging\autounattend.xml" -ErrorAction SilentlyContinue }   # holds a password

# --------------------------------------------------------------------- VM ---
Write-Host "[$Name] Creating the VM"
New-Item -ItemType Directory -Force (Split-Path $vmDir) | Out-Null
Invoke-VBox @('createvm', "--name=$Name", "--ostype=$($spec.OsType)", "--basefolder=$(Split-Path $vmDir)", '--register') | Out-Null
Invoke-VBox @('modifyvm', $Name, "--memory=$($spec.MemoryMB)", "--cpus=$($spec.Cpus)", '--firmware=efi', '--vram=128',
    '--graphicscontroller=vboxsvga', '--nic1=natnetwork', "--nat-network1=$($Lab.NetName)", '--nic-type1=82540EM',
    '--audio-enabled=off', '--mouse=usbtablet', '--usb-xhci=on', '--boot1=disk', '--boot2=dvd', '--boot3=none') | Out-Null

if ($spec.IsClient) {
    # Windows 11 requires TPM 2.0 and Secure Boot; VirtualBox can emulate both.
    Invoke-VBox @('modifyvm', $Name, '--tpm-type=2.0') | Out-Null
    Invoke-VBox @('modifynvram', $Name, 'inituefivarstore') | Out-Null
    Invoke-VBox @('modifynvram', $Name, 'enrollmssignatures') | Out-Null
    Invoke-VBox @('modifynvram', $Name, 'enrollorclpk') | Out-Null
    Invoke-VBox @('modifynvram', $Name, 'secureboot', '--enable') | Out-Null
}

$disk = Join-Path $vmDir "$Name.vdi"
Invoke-VBox @('createmedium', 'disk', "--filename=$disk", "--size=$($spec.DiskGB * 1024)", '--variant=Standard') | Out-Null
Invoke-VBox @('storagectl', $Name, '--name=SATA', '--add=sata', '--controller=IntelAhci', '--portcount=4', '--hostiocache=on') | Out-Null
$port = 0
foreach ($m in @(@('hdd', $disk), @('dvddrive', $windowsIso), @('dvddrive', $configIso), @('dvddrive', $GuestAdditionsIso))) {
    Invoke-VBox @('storageattach', $Name, '--storagectl=SATA', "--port=$port", '--device=0', "--type=$($m[0])", "--medium=$($m[1])") | Out-Null
    $port++
}

# ---------------------------------------------------------------- install ---
Write-Host "[$Name] Starting Windows Setup"
Invoke-VBox @('startvm', $Name, '--type=headless') | Out-Null
foreach ($i in 1..30) {
    # Answers "Press any key to boot from CD or DVD".
    Start-Sleep -Seconds 1
    Invoke-VBox @('controlvm', $Name, 'keyboardputscancode', '1c', '9c') -AllowFailure | Out-Null
}

# firstlogon.ps1 writes a marker just before its restart, so "ready" means: marker exists AND Windows booted after it.
$test = @'
$m = Get-Item C:\Lab\firstlogon-done.txt -ErrorAction SilentlyContinue
if ($m -and (Get-CimInstance Win32_OperatingSystem).LastBootUpTime -gt $m.LastWriteTime) { 'READY' }
'@
Wait-Guest $Name -Test $test -TimeoutMin 120 -Reason 'Windows Setup and Guest Additions to finish (about 15-60 minutes)'

# The answer file contains the administrator password, so remove every copy of it.
foreach ($p in 1, 2, 3) {
    Invoke-VBox @('storageattach', $Name, '--storagectl=SATA', "--port=$p", '--device=0', '--type=dvddrive', '--medium=emptydrive', '--forceunmount') | Out-Null
}
Invoke-VBox @('closemedium', 'dvd', $configIso) -AllowFailure | Out-Null
Remove-Item $configIso -ErrorAction SilentlyContinue
Invoke-GuestCommand $Name 'Remove-Item C:\Windows\Panther\unattend.xml, C:\Windows\Panther\autounattend.xml, C:\Windows\System32\Sysprep\unattend.xml -Force -ErrorAction SilentlyContinue' -AllowFailure | Out-Null
Write-Host "[$Name] Windows is installed and ready" -ForegroundColor Green
exit 0
