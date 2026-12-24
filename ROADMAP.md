# Roadmap

Actionable work only. Historical and completed roadmap material is archived in CHANGELOG.md; blocked work is kept in Roadmap_Blocked.md.

## Actionable Items

### IPv6 & Advanced

## Research-Driven Additions

From the 2026-12-23 research pass. Findings, labels and sources are in RESEARCH.md. Bare line numbers mean `NetForge.ps1` at `aa3eaf1`.

### P0

### P1

### P2

- [ ] P2 — Move blocking network calls off the UI thread
  Why: The window freezes during lease renewals, resets, lookups and DNS preview checks.
  Evidence: `Invoke-DnsApplyHealthPreview` (8472) tries up to 4 servers at 900 ms each on the UI thread. `Get-CurrentNetworkSignature` (12008) pings for up to 500 ms there.
  Touches: those two, `ipconfig` release and renew, `nslookup`, `Invoke-NetworkReset`, adapter enable and disable. Depends on the P0 handler item.
  Acceptance: With unreachable DNS servers, the window can still be moved and no single UI thread block lasts over 100 ms during any of these actions.
  Complexity: L

- [ ] P2 — Route all Update-Status and Show-MessageBox strings through Get-UiString for full localization
  Re-tested 2026-12-24: not blocked. Write the Spanish strings now; a native speaker can review them later.
  Evidence: All Update-Status and Show-MessageBox calls use hardcoded English strings.
  Touches: `NetForge.ps1`, `strings/en-US.json`, `strings/es-ES.json`.
  Complexity: XL

- [ ] P2 — Build source-module boundaries while preserving single-file release output
  Re-tested 2026-12-24: not blocked. Do it last, after the other items land, with a build step that writes the same single NetForge.ps1.
  Evidence: `NetForge.ps1` is a single file with 355+ functions.
  Touches: new `src\` directory, `NetForge.ps1`, `tools\New-NetForgeReleasePackage.ps1`, `tools\Test-NetForge.ps1`, `tests\NetForge.Tests.ps1`.
  Complexity: XL

### P3

