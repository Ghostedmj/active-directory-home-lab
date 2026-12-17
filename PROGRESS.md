# Progress log

## Status

- [x] Plan the network and domain
- [x] Build both VMs with unattended installs
- [x] Create the `corp.internal` domain
- [x] Set up DNS and DHCP
- [x] Create OUs, groups, users and help desk delegation
- [x] Share department folders
- [x] Apply Group Policy
- [x] Join CLIENT01 and verify everything
- [x] Record a demo video
- [ ] Run `Build-Lab.ps1` from nothing to finished in one go
- [ ] Test the Control Panel block, account lockout and admin password policy

## 2026-12-17: Lab built and verified

**Host:** Ryzen 7 7700X, 32 GB memory, VirtualBox 7.2.20.

Built DC01 and CLIENT01, created the domain, and passed all 41 checks: 24 on DC01, 9 on CLIENT01 and 8 as an ordinary user. The details are in the [step-by-step guide](docs/GUIDE.md).

### Problems and fixes

| Problem | Cause | Fix |
|---|---|---|
| CLIENT01 was reported "ready" before Windows was installed | The script looked for the word `READY`, ignoring case, and matched VirtualBox's error "Guest Additions are not installed or **not ready**" | Match the exact case, and require the command to succeed |
| VirtualBox's background service crashed | It happened when two VM builds were started at the same moment | Started the builds one after the other; it did not happen again |
| A failed build left an answer file with a password on disk | Cleanup only ran when the build succeeded | Moved the cleanup into a `finally` block |
| The host could not restart DC01 after promotion | A new domain controller refuses new sign-ins until it restarts | The guest script now schedules its own restart before it ends |
| Looking up a user's nested groups failed | `tokenGroups` is only returned when the user is looked up by distinguished name | Look up the distinguished name first |
| "Access denied" tests failed although permissions were correct | Access-based enumeration makes a forbidden folder look as if it doesn't exist, so the error is "not found" | Test that the folder is hidden *and* that writing to it is denied |

### Lessons

- Check the result, not the success message.
- Test permissions as an ordinary user. An administrator's view hides mistakes.
- Most Active Directory problems lead back to DNS.

## 2026-12-17: Demo video

Recorded the running lab and made a captioned [demo video](media/active-directory-home-lab-demo.mp4) with original music.

| Problem | Cause | Fix |
|---|---|---|
| VirtualBox's screen recorder saved no file | Not identified | Captured the screen as a fast series of screenshots instead |
| GitHub would not play the video from the repository folder | GitHub showed a "too big" message even at 8 MB | Uploaded it as a GitHub attachment, which gets an inline player in the README |
| Dark areas looked too dark in the first version | The encoder read full-range colours as video-range | Adjusted the levels before encoding, then measured the result |

## Next ideas

- Add DC02 and practise replication and moving FSMO roles
- Move the share to a separate file server
- Collect security logs centrally and look for failed sign-ins
- Delete a user and restore it from the AD Recycle Bin
- Set up Windows LAPS to manage local administrator passwords
