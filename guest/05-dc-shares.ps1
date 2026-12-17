# Step 5 (DC01): one share with a private folder for each department.
# In production this belongs on a separate file server; the lab uses DC01 to save memory.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
$path = 'C:\Shares\Departments'
$nb = $Lab.NetbiosName

New-Item -ItemType Directory -Force $path | Out-Null

# Top folder: remove inherited rights; staff may list this folder only.
icacls.exe $path /inheritance:r /grant 'SYSTEM:(OI)(CI)F' 'BUILTIN\Administrators:(OI)(CI)F' "$nb\Domain Users:(RX)" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'icacls failed on the top folder' }

foreach ($dept in $Lab.Departments) {
    $folder = Join-Path $path $dept
    New-Item -ItemType Directory -Force $folder | Out-Null
    icacls.exe $folder /grant "$nb\DL_${dept}_Share_RW:(OI)(CI)M" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed on $folder" }
    Set-Content "$folder\Welcome to $dept.txt" "Only members of GG_$dept can open this folder."
}

# Access-based enumeration hides folders that a user is not allowed to open.
if (-not (Get-SmbShare -Name Departments -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name Departments -Path $path -ChangeAccess 'Authenticated Users' -FullAccess 'BUILTIN\Administrators' `
        -FolderEnumerationMode AccessBased -Description 'Department folders' | Out-Null
}

'--- Share ---'
Get-SmbShare Departments | Format-List Name, Path, FolderEnumerationMode | Out-String
Get-SmbShareAccess Departments | Format-Table AccountName, AccessControlType, AccessRight -AutoSize | Out-String
'--- NTFS permissions ---'
foreach ($dept in $Lab.Departments) { icacls.exe (Join-Path $path $dept) | Where-Object { $_ -notmatch '^Successfully' } }
