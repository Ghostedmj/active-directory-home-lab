# Active Directory Home Lab

A small company network built in VirtualBox: a Windows Server 2022 domain controller and a Windows 11 PC joined to its domain. Every step is a PowerShell script, and the output in [docs/logs](docs/logs) comes from the real build.

```mermaid
flowchart LR
    Internet((Internet)) --- NAT["NAT gateway<br/>10.10.10.1"]
    subgraph ADLabNet["ADLabNet: 10.10.10.0/24"]
        NAT --- DC01["DC01<br/>Windows Server 2022<br/>10.10.10.10<br/>AD DS, DNS, DHCP, file share"]
        NAT --- CLIENT01["CLIENT01<br/>Windows 11 Pro<br/>address from DHCP"]
    end
    CLIENT01 -. "sign-in, DNS, Group Policy" .-> DC01
```

## Watch the demo

[![Play the demo video: the S: drive on CLIENT01 showing only the IT folder](media/demo-preview.png)](media/active-directory-home-lab-demo.mp4)

**[Demo video](media/active-directory-home-lab-demo.mp4)** (2 min 42 s, 24 MB): each build step, then a staff member signing in and being refused access to another department's folder. If it doesn't play on the page, download it.

The video uses screen captures of the running lab, with waiting time cut, and saved output from the original build. The music is original: [New-DemoMusic.ps1](media/New-DemoMusic.ps1) generates it from scratch, with no samples or recordings.

## What it includes

| Area | Details |
|---|---|
| Domain | `corp.internal` (NetBIOS name `CORP`) |
| Network services | DNS with forward and reverse zones; DHCP for `10.10.10.100-200` |
| Directory | OUs for users, groups, workstations, servers and admins; 12 fictional staff created from [a CSV file](config/users.csv) |
| Access control | Department folders with permissions through nested groups (AGDLP); users see only the folders they can open |
| Password policy | 12 characters for staff; a stricter 16-character policy for admins |
| Delegation | Help desk can reset passwords without being domain admins |
| Group Policy | Sign-in notice, 15-minute lock, LLMNR off, PowerShell logging, firewall on, mapped drive, Control Panel blocked for non-IT staff |

![Amelia Stone signed in to CLIENT01, with the S: drive showing only the IT folder](docs/images/client-mapped-drive.png)

## Read more

- **[Step-by-step guide](docs/GUIDE.md)**: how the lab was built and why
- **[Progress log](PROGRESS.md)**: what was done, what broke, how it was fixed, and what's next

## Build it yourself

You need Windows 10 or 11 with VirtualBox 7.2, about 10 GB of free memory, 60 GB of free disk space, and two ISOs from Microsoft: the Windows Server 2022 Evaluation and Windows 11.

1. Set the paths in [config/lab.psd1](config/lab.psd1). Check that `ImageIndex` selects the right edition in your ISOs.
2. Run this from the repository folder:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\host\Build-Lab.ps1
   ```

The scripts accept Microsoft's licence terms during setup, so read those first. The steps were run one at a time during the original build; `Build-Lab.ps1` chains them together but has not yet been run from start to finish.

## Security notes

- Passwords are randomly generated on the host and stored outside this repository. Logs are scrubbed before they are saved.
- This is a learning lab. One domain controller with a file share on it is a deliberate shortcut; a real company would have at least two domain controllers and a separate file server.
