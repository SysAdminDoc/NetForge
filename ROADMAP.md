# Roadmap

Actionable work only. Historical and completed roadmap material is archived in CHANGELOG.md; blocked work is kept in Roadmap_Blocked.md.

## Actionable Items

### IPv6 & Advanced

## Research-Driven Additions

From the 2026-12-23 research pass. Findings, labels and sources are in RESEARCH.md. Bare line numbers mean `NetForge.ps1` at `aa3eaf1`.

### P0

### P1

### P2

- [ ] P2 — Build source-module boundaries while preserving single-file release output
  Re-tested 2026-12-24: not blocked. Do it last, after the other items land, with a build step that writes the same single NetForge.ps1.
  Evidence: `NetForge.ps1` is a single file with 355+ functions.
  Touches: new `src\` directory, `NetForge.ps1`, `tools\New-NetForgeReleasePackage.ps1`, `tools\Test-NetForge.ps1`, `tests\NetForge.Tests.ps1`.
  Complexity: XL

### P3

