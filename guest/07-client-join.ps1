# Step 7 (CLIENT01): get an address from DC01 and join the domain. The PC restarts at the end.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1

if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { 'Already joined to a domain.'; exit 0 }

ipconfig.exe /renew | Out-Null
$ip = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
'--- Address received from DHCP ---'
"IPv4 : $($ip.IPv4Address.IPAddress)"
"DNS  : $(($ip.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', ')"
''
'--- Finding a domain controller through DNS ---'
Resolve-DnsName "_ldap._tcp.dc._msdcs.$($Lab.DomainName)" -Type SRV | Where-Object Type -eq 'SRV' |
    Format-Table Name, NameTarget, Port -AutoSize | Out-String -Width 140

$dn = 'DC=' + ($Lab.DomainName -replace '\.', ',DC=')
$password = ConvertTo-SecureString $env:LAB_ADMIN_PW -AsPlainText -Force
$credential = New-Object PSCredential("$($Lab.NetbiosName)\Administrator", $password)
Add-Computer -DomainName $Lab.DomainName -Credential $credential -OUPath "OU=Workstations,OU=$($Lab.RootOu),$dn" -Force -WarningAction SilentlyContinue
"Joined $($Lab.DomainName). A restart completes the join."
shutdown.exe /r /t 20
'RESTARTING'
