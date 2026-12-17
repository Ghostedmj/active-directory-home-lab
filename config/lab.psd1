@{
    # --- Host paths (VM disks, ISOs and secrets live OUTSIDE the repository) ---
    LabRoot        = 'K:\ADLab'
    ServerIso      = 'K:\ADLab\iso\SERVER_EVAL_x64FRE_en-us.iso'
    ClientIso      = 'C:\Users\Public\Windows.iso'   # override in lab.local.psd1

    # --- Network ---
    NetName        = 'ADLabNet'
    NetCidr        = '10.10.10.0/24'
    NetworkId      = '10.10.10.0'
    PrefixLength   = 24
    SubnetMask     = '255.255.255.0'
    Gateway        = '10.10.10.1'
    DcIp           = '10.10.10.10'
    DhcpStart      = '10.10.10.100'
    DhcpEnd        = '10.10.10.200'
    DnsForwarders  = @('1.1.1.1', '8.8.8.8')

    # --- Domain ---
    # .internal is reserved by ICANN for private networks, so it can never clash with a real domain.
    DomainName     = 'corp.internal'
    NetbiosName    = 'CORP'
    RootOu         = 'Corp'
    Departments    = @('IT', 'HR', 'Finance', 'Sales')
    # This account skips "change password at next logon" so that sign-in can be tested.
    TestUser       = 'amelia.stone'

    TimeZone       = 'Central Standard Time'

    # --- Virtual machines ---
    VMs            = @{
        DC01     = @{
            OsType = 'Windows2022_64'; MemoryMB = 4096; Cpus = 2; DiskGB = 60
            Iso = 'ServerIso'; ImageIndex = 2; UiLanguage = 'en-US'; IsClient = $false
        }
        CLIENT01 = @{
            OsType = 'Windows11_64'; MemoryMB = 4096; Cpus = 4; DiskGB = 80
            Iso = 'ClientIso'; ImageIndex = 6; UiLanguage = 'en-GB'; IsClient = $true
        }
    }
}
