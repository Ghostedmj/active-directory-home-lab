# Step-by-step guide

Each step has a script, the reason for it, and a log of what really happened. Scripts in `host/` run on the physical PC. Scripts in `guest/` run inside a virtual machine, sent there by [Invoke-LabStep.ps1](../host/Invoke-LabStep.ps1).

| Step | Runs on | Script | Result |
|---|---|---|---|
| 0. Create the VMs | Host | [New-LabVM.ps1](../host/New-LabVM.ps1) | Screenshot below |
| 1. Fixed IP address | DC01 | [01-dc-network.ps1](../guest/01-dc-network.ps1) | [log](logs/01-dc-network.log) |
| 2. Create the domain | DC01 | [02-dc-promote.ps1](../guest/02-dc-promote.ps1) | [log](logs/02-dc-promote.log) |
| 3. DNS and DHCP | DC01 | [03-dc-dns-dhcp.ps1](../guest/03-dc-dns-dhcp.ps1) | [log](logs/03-dc-dns-dhcp.log) |
| 4. OUs, groups, users | DC01 | [04-dc-directory.ps1](../guest/04-dc-directory.ps1) | [log](logs/04-dc-directory.log) |
| 5. Shared folders | DC01 | [05-dc-shares.ps1](../guest/05-dc-shares.ps1) | [log](logs/05-dc-shares.log) |
| 6. Group Policy | DC01 | [06-dc-gpos.ps1](../guest/06-dc-gpos.ps1) | [log](logs/06-dc-gpos.log) |
| 7. Join the PC | CLIENT01 | [07-client-join.ps1](../guest/07-client-join.ps1) | [log](logs/07-client-join.log) |
| 8. Check the PC | CLIENT01 | [08-client-verify.ps1](../guest/08-client-verify.ps1) | [log](logs/08-client-verify.log) |
| 9. Check the domain | DC01 | [09-dc-verify.ps1](../guest/09-dc-verify.ps1) | [log](logs/09-dc-verify.log) |
| 10. Check as a user | CLIENT01 | [10-user-access.ps1](../guest/10-user-access.ps1) | [log](logs/10-user-access.log) |

## Step 0: Create the virtual machines

```powershell
.\host\New-LabVM.ps1 -Name DC01
.\host\New-LabVM.ps1 -Name CLIENT01
```

The script:

1. Creates a private VirtualBox network, `10.10.10.0/24`. VirtualBox's own DHCP is off, because DC01 will do that job.
2. Fills in an answer file so Windows Setup runs without clicking, and puts it on a small ISO.
3. Creates the VM. CLIENT01 also gets a virtual TPM 2.0 and Secure Boot, which Windows 11 requires.
4. Installs Windows and VirtualBox Guest Additions, which let the host run scripts inside the VM.
5. Deletes the answer file, because it contains the administrator password.

![Windows Server installing without any input](images/dc01-unattended-setup.png)

## Step 1: Give the server a fixed address

DC01 gets `10.10.10.10`. Every PC finds the domain through this server's DNS, so its address must not change.

## Step 2: Create the domain

This installs Active Directory Domain Services and creates a new forest, `corp.internal`. The name ends in `.internal` because ICANN reserves it for private networks, so it can't clash with a real website. The server restarts and comes back as a domain controller.

## Step 3: Set up DNS and DHCP

- **DNS** turns names into addresses. DC01 answers for `corp.internal` and forwards everything else to public resolvers. A reverse zone turns addresses back into names.
- **DHCP** gives each PC an address and tells it to use DC01 for DNS. The DHCP server must be *authorised* in Active Directory, which stops rogue Windows DHCP servers on the domain.

## Step 4: Create OUs, groups and users

```text
corp.internal
└── Corp
    ├── Users            (IT, HR, Finance, Sales)
    ├── Groups
    ├── Workstations     (new PCs land here)
    ├── Servers
    └── Admin Accounts
```

- **Organizational units** group objects so that policies and permissions can target them.
- **Groups follow AGDLP**: accounts go into a *global* group for their role (`GG_HR`), which goes into a *domain-local* group for one permission (`DL_HR_Share_RW`). When someone changes department, only their role group changes.
- **Admins have separate accounts.** Daniel Reyes uses `daniel.reyes` for daily work and `adm.daniel.reyes` for admin tasks, with a stricter password policy.
- **The help desk is delegated** the rights to reset passwords and unlock accounts, and nothing else. This is least privilege in practice.

## Step 5: Share the department folders

There is one share, `\\DC01\Departments`, with a folder for each department. NTFS permissions decide who can open each folder, and access-based enumeration hides the rest.

## Step 6: Apply Group Policy

| Policy | Linked to | What it does |
|---|---|---|
| LAB - Workstation Security | Workstations | Sign-in notice, 15-minute lock, LLMNR off, PowerShell script logging, firewall on |
| LAB - Map Department Drive | Users | Connects `S:` to the department share |
| LAB - Standard User Restrictions | HR, Finance, Sales | Blocks Control Panel and Settings |

LLMNR is an old name-lookup fallback that attackers abuse to capture password hashes, so turning it off is a common hardening step.

## Step 7: Join the Windows 11 PC

CLIENT01 gets its address from DC01, finds the domain controller through DNS, joins `corp.internal` and restarts. If a domain join ever fails, check DNS first: the PC must be using the domain controller as its DNS server.

## Steps 8 to 10: Prove that it works

- **CLIENT01:** 9 of 9 checks passed, including the trust with the domain and the security policies.
- **DC01:** 24 of 24 checks passed, including `dcdiag`, and that the help desk can force a password change but can't edit a job title.
- **As an ordinary user:** 8 of 8 checks passed. Amelia Stone (IT) can use the IT folder. HR, Finance and Sales are hidden, and writing to them is denied.

Amelia was also signed in at the CLIENT01 screen. The notice from Group Policy appeared first:

![The sign-in notice on CLIENT01](images/client-logon-notice.png)

After sign-in, `S:` was already connected and showed only the IT folder:

![The S: drive open in File Explorer](images/client-mapped-drive.png)

**Not tested yet:** the Control Panel block for HR, Finance and Sales, the account lockout, and the stricter admin password policy at an actual password change.

## Everyday use

Start the lab, DC01 first:

```powershell
& "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" startvm DC01
```

```powershell
& "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" startvm CLIENT01
```

Passwords are in the `secrets` folder under `LabRoot`: `administrator.secret` for `CORP\Administrator`, and `newuser.secret` for staff accounts. Staff other than Amelia must choose a new password at first sign-in.

To undo an experiment, shut down **both** VMs and restore the `Lab complete` snapshot on both, so that the PC and the domain stay in step.
