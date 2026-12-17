# Step 8 (CLIENT01): prove that the join and the computer policies work.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Lab = Import-PowerShellDataFile C:\Lab\lab.psd1
$script:failed = 0
function Test-Item($Name, [scriptblock]$Check) {
    $ok = try { [bool](& $Check) } catch { $false }
    if (-not $ok) { $script:failed++ }
    '{0}  {1}' -f $(if ($ok) { '[PASS]' } else { '[FAIL]' }), $Name
}

gpupdate.exe /target:computer /force | Out-Null
$policies = 'HKLM:\SOFTWARE\Policies\Microsoft'

Test-Item "Member of $($Lab.DomainName)" { (Get-CimInstance Win32_ComputerSystem).Domain -eq $Lab.DomainName }
Test-Item 'Trust with the domain is healthy' { Test-ComputerSecureChannel }
Test-Item 'Address came from the DHCP scope' { Get-NetIPAddress -AddressFamily IPv4 -PrefixOrigin Dhcp | Where-Object IPAddress -like '10.10.10.*' }
Test-Item 'DNS finds the domain controller' { Resolve-DnsName "dc01.$($Lab.DomainName)" -Type A }
Test-Item 'DNS resolves internet names' { Resolve-DnsName www.microsoft.com -Type A }
Test-Item 'GPO: LLMNR is off' { (Get-ItemPropertyValue "$policies\Windows NT\DNSClient" EnableMulticast) -eq 0 }
Test-Item 'GPO: PowerShell script block logging is on' { (Get-ItemPropertyValue "$policies\Windows\PowerShell\ScriptBlockLogging" EnableScriptBlockLogging) -eq 1 }
Test-Item 'GPO: screen locks after 15 minutes' { (Get-ItemPropertyValue HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System InactivityTimeoutSecs) -eq 900 }
Test-Item 'GPO: firewall is on for the domain profile' { (Get-ItemPropertyValue "$policies\WindowsFirewall\DomainProfile" EnableFirewall) -eq 1 }
''
"$script:failed check(s) failed."
exit [int]($script:failed -gt 0)
