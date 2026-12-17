# Step 1 (DC01): give the server a fixed IP address.
# Clients find the domain through this server's DNS, so its address must never change.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1

$nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1
if (-not (Get-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $Lab.DcIp -ErrorAction SilentlyContinue)) {
    Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled
    Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
    Get-NetRoute -InterfaceIndex $nic.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false
    New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $Lab.DcIp -PrefixLength $Lab.PrefixLength -DefaultGateway $Lab.Gateway | Out-Null
}
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $Lab.DnsForwarders
Start-Sleep -Seconds 5

"Computer name : $env:COMPUTERNAME"
"Windows       : $((Get-CimInstance Win32_OperatingSystem).Caption)"
Get-NetIPConfiguration -InterfaceIndex $nic.ifIndex |
    Select-Object InterfaceAlias,
        @{ n = 'IPv4'; e = { $_.IPv4Address.IPAddress } },
        @{ n = 'Gateway'; e = { $_.IPv4DefaultGateway.NextHop } },
        @{ n = 'DNS'; e = { ($_.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', ' } } |
    Format-List | Out-String -Width 120
