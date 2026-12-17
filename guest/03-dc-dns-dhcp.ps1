# Step 3 (DC01): finish DNS, then install and authorise DHCP.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
$fqdn = "$env:COMPUTERNAME.$($Lab.DomainName)".ToLower()

# --- DNS: the DC asks itself first, and forwards internet names to public resolvers ---
$nic = Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $Lab.DcIp, '127.0.0.1'
Set-DnsServerForwarder -IPAddress $Lab.DnsForwarders -WarningAction SilentlyContinue

$networkCidr = "$($Lab.NetworkId)/$($Lab.PrefixLength)"
$o = $Lab.NetworkId.Split('.')
$reverseZone = "$($o[2]).$($o[1]).$($o[0]).in-addr.arpa"
if (-not (Get-DnsServerZone -Name $reverseZone -ErrorAction SilentlyContinue)) {
    Add-DnsServerPrimaryZone -NetworkId $networkCidr -ReplicationScope Forest -DynamicUpdate Secure
}
$hostPart = $Lab.DcIp.Split('.')[3]
if (-not (Get-DnsServerResourceRecord -ZoneName $reverseZone -Name $hostPart -RRType Ptr -ErrorAction SilentlyContinue)) {
    Add-DnsServerResourceRecordPtr -ZoneName $reverseZone -Name $hostPart -PtrDomainName "$fqdn."
}

# --- DHCP ---
Install-WindowsFeature DHCP -IncludeManagementTools | Out-Null
Add-DhcpServerSecurityGroup
Restart-Service DHCPServer
if (-not (Get-DhcpServerInDC | Where-Object DnsName -eq $fqdn)) {
    Add-DhcpServerInDC -DnsName $fqdn -IPAddress $Lab.DcIp
}
if (-not (Get-DhcpServerv4Scope -ScopeId $Lab.NetworkId -ErrorAction SilentlyContinue)) {
    Add-DhcpServerv4Scope -Name 'Lab clients' -StartRange $Lab.DhcpStart -EndRange $Lab.DhcpEnd `
        -SubnetMask $Lab.SubnetMask -LeaseDuration 1.00:00:00 -State Active
}
Set-DhcpServerv4OptionValue -ScopeId $Lab.NetworkId -Router $Lab.Gateway -DnsServer $Lab.DcIp -DnsDomain $Lab.DomainName
# Tells Server Manager that the DHCP post-install steps are done.
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12' ConfigurationState 2

'--- DNS zones ---'
Get-DnsServerZone | Where-Object { -not $_.IsAutoCreated } | Format-Table ZoneName, ZoneType, IsDsIntegrated, IsReverseLookupZone -AutoSize | Out-String -Width 140
'--- DHCP scope ---'
Get-DhcpServerv4Scope | Format-Table ScopeId, Name, State, StartRange, EndRange, LeaseDuration -AutoSize | Out-String -Width 140
'--- DHCP servers authorised in Active Directory ---'
Get-DhcpServerInDC | Format-Table -AutoSize | Out-String
'--- Name resolution tests ---'
foreach ($q in @($fqdn, "_ldap._tcp.dc._msdcs.$($Lab.DomainName)", 'www.microsoft.com')) {
    $type = if ($q -like '_ldap*') { 'SRV' } else { 'A' }
    $r = Resolve-DnsName $q -Type $type -Server $Lab.DcIp -ErrorAction SilentlyContinue
    '{0,-45} {1}' -f $q, $(if ($r) { 'OK' } else { 'FAILED' })
}
