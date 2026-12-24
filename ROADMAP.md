# Roadmap

Actionable work only. Historical and completed roadmap material is archived in CHANGELOG.md; blocked work is kept in Roadmap_Blocked.md.

## Actionable Items

- [ ] P1 - Walk v1.59.0's network changes on a real adapter in a VM
  Why: v1.59.0 shipped after 428 passing tests, but those drive stand-ins for the adapter, so these flows have never run against a real one.
  Do: on a Windows 11 VM with the released zip, run a static apply plus rollback, the 60-second timed revert (let it fire, and once with Keep changes), Release/Renew, an extra address beside a DHCP lease (then reboot and check it's still there), Find Free Address on the VM subnet, and a profile with a mapped drive, checking that Explorer shows the drive.
  Note: skipped at release time on 2026-12-24 because the build machine had no memory to spare for a VM.
  Acceptance: each flow leaves the adapter as expected, and any failure gets a fix and a CHANGELOG bullet.

### IPv6 & Advanced

## Research-Driven Additions

From the 2026-12-23 research pass. Findings, labels and sources are in RESEARCH.md. Bare line numbers mean `NetForge.ps1` at `aa3eaf1`.

### P0

### P1

### P2

### P3

