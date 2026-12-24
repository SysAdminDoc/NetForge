# Roadmap

Actionable work only. Historical and completed roadmap material is archived in CHANGELOG.md; blocked work is kept in Roadmap_Blocked.md.

## Actionable Items

### IPv6 & Advanced

## Research-Driven Additions

From the 2026-12-23 research pass. Findings, labels and sources are in RESEARCH.md. Bare line numbers mean `NetForge.ps1` at `aa3eaf1`.

### P0

### P1

- [ ] P1 — Keep the rollback snapshot on disk and offer a timed revert
  Why: The snapshot is lost if the app closes, and a change that cuts off a remote session can't undo itself.
  Evidence: `$script:LastNetworkSnapshot` (170, 3700) lives only in memory. NetHop keeps 10 history entries (https://github.com/agateeno/net-hop).
  Touches: `Register-LastNetworkSnapshot` (3700), `Invoke-RestoreLastNetworkState` (3884), `$script:RdpRestoreSnapshot` (12885), a new `snapshots` folder under the config path, and a one-time scheduled task that does the revert if the window is gone. Show the countdown in a bar inside the window, not a dialog.
  Acceptance: After a forced close, reopening NetForge offers the last 10 snapshots per adapter. With "Revert in 60 seconds" on, a change the user doesn't keep is undone at 60 seconds, including after the window is closed.
  Complexity: M

- [ ] P1 — Match auto-apply rules on network identity, with an order and a cooldown
  Why: An SSID alone is a weak key, two matching profiles have no defined order, and v1.53.0's Network List Manager match was never wired in.
  Evidence: `Test-NetworkListManagerMatch` (11980) has no caller. `Test-ProfileAutoApplyMatch` (12064) uses SSID or gateway MAC only. `Get-CurrentNetworkSignature` (12008) takes the first adapter that is up. https://github.com/rana-gmbh/NetFluss, https://learn.microsoft.com/en-us/windows/win32/api/netlistmgr/nn-netlistmgr-inetwork
  Touches: those functions, the profile schema (`MatchNetworkId`, `Priority`), the auto-apply inspector.
  Acceptance: A rule can require a network ID, or an SSID together with a gateway MAC. With two matches the higher priority wins, and the inspector says why. The same rule doesn't apply twice within 30 seconds. Existing profiles load unchanged.
  Complexity: M

- [ ] P1 — Support several IPv4 addresses per profile, and a static address beside DHCP
  Why: It's the most repeated request across this category, and technicians use it to reach several machine networks without switching.
  Evidence: https://github.com/KurtisLiggett/Simple-IP-Config/issues/8 (15 comments), https://github.com/BornToBeRoot/NETworkManager/issues/2264, https://superuser.com/questions/679134/add-a-static-ip-alias-to-a-dhcp-interface-on-windows-8-and-above (45,950 views), https://old.reddit.com/r/PLC/comments/10q7a2e/; `dhcpstaticipcoexistence` is documented at https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/netsh-interface
  Touches: profile schema (an `AdditionalAddresses` list), IP tab, apply preview, `Invoke-AdapterIPTarget`, QR payload, import and export. Depends on the static apply item above.
  Acceptance: A profile with one main and two extra addresses applies all three and restores the original set on rollback. DHCP plus one static address survives a reboot. Profiles saved by v1.58.1 load with an empty list. Extra addresses set no gateway unless the user asks for one.
  Complexity: L

### P2

- [ ] P2 — Read Wi-Fi details from the native WLAN API
  Why: The parsers expect English `netsh` text, so Wi-Fi details are blank on other display languages, and 802.11ax and 802.11be bands are guessed.
  Evidence: https://www.johnlose.de/2018/08/wifi-diagnose-mit-windows-10-bordmitteln-wlan-support-verbindung/, https://learn.microsoft.com/en-us/windows/win32/nativewifi/dot11-phy-type; `ConvertFrom-WlanInterfaceOutput` (5558)
  Touches: `ConvertFrom-WlanInterfaceOutput`, `Invoke-WifiNetworkScan` (6011), `Update-ConnectionStatus` (5660), `Get-CurrentNetworkSignature`.
  Acceptance: SSID, band, radio type, channel, signal and security match Windows Settings on an English and a German system, including a 6 GHz network where one is available.
  Complexity: L

- [ ] P2 — Say when Windows location services block Wi-Fi scanning
  Why: With location off, Windows refuses the scan and NetForge shows no useful message.
  Evidence: https://learn.microsoft.com/en-us/windows/win32/nativewifi/wi-fi-access-location-changes; https://www.netsetman.com/en/version (5.4.0 added a dialog for this).
  Touches: `Invoke-WifiNetworkScan`, `Update-ConnectionStatus`, the auto-apply inspector for SSID rules.
  Acceptance: With location services off, the Wi-Fi tab says so and offers a button that opens `ms-settings:privacy-location`. SSID rules show "SSID unavailable" instead of "no match".
  Complexity: S

- [ ] P2 — Show whether Windows is using encrypted DNS, not only that it's registered
  Why: NetForge treats a matching English line of `netsh` output as success, so it can claim encryption that isn't on.
  Evidence: `Register-DohEncryption` (8611), `Register-DotEncryption` (8669); https://techcommunity.microsoft.com/blog/networkingblog/dns-over-tls-available-to-windows-insiders/3565859 also requires `dot=yes`; https://github.com/helgeklein/Win-DNS-DoH-PoSh reports a `DohFlags` value. Needs live validation first.
  Touches: both functions, a new state reader for `netsh dns show global`, `Get-DnsClientDohServerAddress` and the DNS client policy keys.
  Acceptance: The DNS tab shows Registered, In use or Blocked by policy for each server. "In use" agrees with a packet capture on a test machine, with no port 53 traffic to that server. The success check doesn't depend on the display language.
  Complexity: M

- [ ] P2 — Give each online lookup its own switch and stop the public IP lookup at startup
  Why: One setting controls the public IP lookup, DNS benchmark, release check and RDAP, and it's on by default, so every launch contacts an outside service.
  Evidence: `PublicIpLookupEnabled` (135, 6455, 7426, 7643, 15343). NetFluss has a switch per lookup (https://github.com/rana-gmbh/NetFluss).
  Touches: settings schema, `Update-PublicIP` (6454), the endpoint policy panel.
  Acceptance: A first launch makes no outbound request until the user clicks Show public IP. Each lookup has its own saved switch, and an old settings file with the lookup off keeps all of them off.
  Complexity: S

- [ ] P2 — Fill in the DNS catalog's missing endpoints and merge duplicates
  Why: Neustar UltraDNS and Verisign are the same two addresses, many providers lack DoH and DoT values they publish, and the NextDNS IPv6 addresses look like one person's profile.
  Evidence: https://quad9.net/service/service-addresses-and-features/, https://docs.controld.com/docs/free-dns, https://cleanbrowsing.org/filters; `dns-providers.json` (NextDNS IPv6 ends in `c4:4c6f`, inferred to be a profile ID)
  Touches: `dns-providers.json`, its `.sha256` file, the embedded table, and `tools/New-NetForgeReleasePackage.ps1` so the embedded table is generated from the JSON.
  Acceptance: No two presets share an address. Quad9 Unsecured, Control D and the three CleanBrowsing entries have DoH and DoT values that pass the health check. NextDNS asks for the user's own profile ID. Editing the JSON alone updates the packaged script.
  Complexity: M

- [ ] P2 — Add a live mode to the DNS catalog check, and regional notes
  Why: The current check works offline, which is how dead presets stayed in for months. Some providers also refuse whole countries now.
  Evidence: `tools/Test-DnsCatalogFreshness.ps1`; https://quad9.net/news/blog/quad9-service-deactivation-in-france/; https://itdaily.com/blogs/network/cloudflare-opendns-belgium-dns/ (OpenDNS off in Belgium on 2026-12-17, Cloudflare to follow on 2027-01-09)
  Touches: `tools/Test-DnsCatalogFreshness.ps1`, `dns-providers.json` (a `Note` field), the preset details panel.
  Acceptance: `-Live` queries every address and endpoint and lists the ones that don't answer. Quad9 shows a note about France, and OpenDNS and Cloudflare about Belgium.
  Complexity: M

- [ ] P2 — Meet WCAG AA contrast and show keyboard focus
  Why: Muted text in the GitHub Dark theme is 4.12:1 at best against a 4.5:1 minimum, and the custom button templates show no focus.
  Evidence: Computed from the theme table (377): `#6e7681` is 4.12:1, 3.77:1 and 3.31:1 on the three backgrounds, and primary button text is 4.25:1. https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html, https://www.w3.org/WAI/WCAG22/Understanding/focus-visible.html
  Touches: the theme table (377-425), button templates, `Initialize-AccessibilityMetadata` (3448), and the accessibility name `txtMetricValue` (201), which should be `txtInterfaceMetric` (1825).
  Acceptance: Every text and background pair in every theme is at least 4.5:1. Tab shows a visible outline on each control. The metric box has a screen reader name. With Windows high contrast on, NetForge uses the system colors instead of only logging it.
  Complexity: M

- [ ] P2 — Leave other mapped drives alone, and map them for the signed-in user
  Why: Applying a drive profile disconnects every drive that isn't in it, share paths with spaces are rejected, and drives mapped by an elevated process don't appear in Explorer.
  Evidence: `Set-MappedDriveState` (10139), `ConvertFrom-MappedDriveText` (9949); https://learn.microsoft.com/en-us/troubleshoot/windows-client/networking/mapped-drives-not-available-from-elevated-command
  Touches: both functions, the apply preview.
  Acceptance: Only letters named in the profile change, unless "Disconnect other drives" is on. `\\server\My Share` is accepted. A drive mapped by a profile shows in the signed-in user's Explorer.
  Complexity: M

- [ ] P2 — Detect Administrator Protection and warn about the separate profile
  Why: When it's on, elevated apps run as a hidden account, so settings, proxy values and drives would go to the wrong user. Microsoft's security baselines turn it on from October 2026.
  Evidence: https://learn.microsoft.com/en-us/windows/security/application-security/application-control/administrator-protection/. Needs live validation on a test machine with it switched on.
  Touches: the startup elevation block (30-60), the config path, `Set-SystemProxyState`, `Set-MappedDriveState`.
  Acceptance: With the feature on, NetForge finds the signed-in user's existing profiles, or shows one message that explains where they are. Proxy and drive settings either reach the signed-in user or are disabled with a reason.
  Complexity: M

- [ ] P2 — Move blocking network calls off the UI thread
  Why: The window freezes during lease renewals, resets, lookups and DNS preview checks.
  Evidence: `Invoke-DnsApplyHealthPreview` (8472) tries up to 4 servers at 900 ms each on the UI thread. `Get-CurrentNetworkSignature` (12008) pings for up to 500 ms there.
  Touches: those two, `ipconfig` release and renew, `nslookup`, `Invoke-NetworkReset`, adapter enable and disable. Depends on the P0 handler item.
  Acceptance: With unreachable DNS servers, the window can still be moved and no single UI thread block lasts over 100 ms during any of these actions.
  Complexity: L

- [ ] P2 — Add current release screenshot and visual/package smoke
  Re-tested 2026-12-24: not blocked. The runtime harness already loads made-up adapters (tests/runtime/FakeAdapter.ps1), so a screenshot can show no real names or addresses.
  Evidence: Private-desktop WPF rendering and package smoke now work locally, but `screenshot.png` still shows v1.13.0 and README still says "Coming soon".
  Touches: `screenshot.png`, `README.md`, `tools\Test-NetForge.ps1`.
  Acceptance: screenshot shows current version and current tabs, README screenshot section no longer contradicts the asset, it shows only made-up adapters.
  Complexity: M

- [ ] P2 — Add rendered UI, theme, compact-mode, and accessibility smoke tests
  Re-tested 2026-12-24: not blocked. Checks run locally, so the hosted CI part is dropped. Build the render check on the existing runtime harness.
  Evidence: v1.58.0 was self-rendered with `RenderTargetBitmap` on the local isolated display; this machine-specific setup is not available in hosted CI.
  Touches: `tools\Test-NetForge.ps1`, `tests\`, theme/compact/accessibility helpers.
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

- [ ] P3 — Find a free address on the current subnet
  Why: Technicians on undocumented machine networks have to guess an address and hope it's unused.
  Evidence: https://old.reddit.com/r/PLC/comments/1tvneel/ (103 comments). The same thread reports that fast scans crash older controllers.
  Touches: IP tab, a new ARP-only probe that sends no TCP or ICMP traffic.
  Acceptance: For a chosen range, NetForge sends one ARP request at a time with at least 50 ms between them, lists the addresses that answered, and suggests one that didn't. The result says that a powered-off device can still own the address.
  Complexity: M
