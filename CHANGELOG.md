# Changelog

All notable changes to NetForge will be documented in this file.

## Unreleased

- Docs: The README screenshot shows the v1.59.0 window.

## [v1.59.0] - 2026-12-24

- Fixed: Ping Test, Ping, Traceroute, Continuous Ping, DNS Lookup, Port Scan, MTR, the Reachability Wizard, Latency Histogram, Speed Test, RDAP and the release check show their results again, and their buttons come back when the work ends.
- Fixed: The status bar keeps refreshing. It used to update once and then stop.
- Fixed: NetForge no longer crashes when Windows reports a network change, such as a new address or a dropped connection.
- Fixed: Quick DNS and profile items in the tray menu apply the entry you clicked. They used to run with an empty choice.
- Fixed: The DNS benchmark lists every server it tested. It used to show just one.
- Fixed: WiFi scan, connect and disconnect, plus MAC override and revert, report how they ended and leave their buttons usable.
- Reliability: Ping stops after 60 seconds and traceroute after 120 if Windows never answers, and the window says so.
- Fixed: The IP editor no longer keeps the last adapter's address, mask or gateway when you select an adapter that has none, so Apply can't put them on the wrong adapter.
- Fixed: A disabled adapter shows its real DHCP or static setting.
- Fixed: After an apply or a restore, the adapter is read again once. It used to repeat every half second and overwrite what you were typing.
- Removed: DNS presets that no longer work (Freenom World, Alternate DNS, Mullvad DNS, FreeDNS and puntCAT). The Freenom addresses still answer but now belong to a different company.
- Added: A warning in the profile editor when a saved profile uses one of those addresses, and again when you apply it from the window, the tray or the command line.
- Fixed: UncensoredDNS and LibreDNS only offer encrypted DNS, so their presets now fill in the DoH and DoT details and can't be applied until DoH is registered without a plain DNS fallback. Typing the address yourself or using it in a profile gets the same check.
- Fixed: The DNS catalog loads from a copy downloaded from GitHub. Its hash only matched files with Windows line endings, so a download fell back to the older built-in presets without saying so.
- Fixed garbled accents in Spanish text and in profile names. Profile, settings, language and Wi-Fi profile files saved as plain UTF-8 now read correctly on Windows PowerShell 5.1, with or without a byte order mark. Older files saved in your PC's own code page still open too.
- Fixed NetForge closing itself when you minimized it or chose Hide Window. It now stays in the system tray and opens again from there.
- Fixed an adapter being left disabled if you closed NetForge while a MAC address change was restarting it.
- Fixed auto-apply matching the Wi-Fi network you just left, which could apply the old network's profile to the new one.
- Fixed a slow ping, traceroute, RDAP lookup, port scan or reachability check replacing the result of a tool you started after it. A running MTR trace stays out of the way too, and its table comes back when you stop it.
- Closing the window ends NetForge right away, even if a speed test or address lookup is still waiting on a server that stopped answering. It used to leave a hidden process behind.
- Error messages from background tools now show the actual problem without PowerShell's wrapper text around it.
- Fixed the diagnostics export. Its JSON files are always valid now, and redaction covers the proxy bypass list, mapped drive servers, profile names (file names too) and Wi-Fi networks that only appear in the logs. Once a log line gives away a host, network or profile name, that name is removed everywhere in the export.
- The DNS benchmark tests every preset in the category you picked. A server that doesn't answer goes to the bottom marked "no answer" and can't be named the fastest anymore. One that loses queries ranks below those that answered them all.
- Applying hosts groups leaves the rest of your hosts file byte for byte as it was, accented characters and line endings included, and saves it in one step so a crash can't leave half a file. If another program has the file open, NetForge writes to it directly instead of giving up.
- The DoH health check uses HTTP/2, so working Quad9 and Hurricane Electric servers no longer show as failed. It also shows which HTTP version was used and checks the DNS answer itself.
- Full Network Reset saves your firewall rules to a dated backup file first, and stops if it can't. The new Restore Firewall Backup button brings them back.
- The adapter list updates by itself when you plug in or remove a network adapter, or when one connects or disconnects. Your selection and anything you've typed stay put. Refresh Adapters keeps your selection too.
- Export All now offers two file types, a full backup or a shareable copy that leaves out descriptions, auto-apply rules, proxy, printer and mapped drive details. Until now every export held all of it.
- Import shows how many profiles it will add, skip and reject before it saves anything, with the names and reasons in the diagnostics output.
- Fixed one settings change wiping the others when settings.json was locked by a sync or backup program. NetForge now saves nothing in that case and tells you why.
- Fixed the DNS health test, a file import and the static route list replacing newer results in the diagnostics output. Selecting an adapter doesn't touch that box anymore.
- The speed test stops after 15 seconds without any data.
- A profile file that can't be read is now reported by its file name, and only once. The warning used to replace the message after every save, delete and import.
- When the adapter you picked for the app interface guard is unplugged, the list goes empty until it's back or you pick another one. It used to fall back to the first adapter.
- The public IP lookup gives up on a server after 5 seconds.
- Closing NetForge waits up to 10 seconds for a Wi-Fi connection or Discord message it has already started, and the temporary file holding a Wi-Fi password is always deleted.
- Applying a static address now adds the new one first and removes the old ones only after Windows has checked it for a conflict. If another device already uses the address, NetForge puts your previous settings back and names the address.
- The confirmation for an IP or profile change lists every address that will be removed.
- Switching to DHCP no longer removes the gateway that came with the lease.
- A second network change can't start while one is still running.
- Short or zero-padded IPv4 addresses such as 192.168.1 are rejected. Windows reads them as a different address.
- Changed: Profile schedules now catch up. A run missed by up to 15 minutes, for example while the PC slept, happens once when it wakes. The Profiles tab shows the date and time of the next run and says that NetForge has to be running.
- Fixed: Two schedules a few minutes apart no longer get in each other's way, and a scheduled switch waits for a network change that's still running.
- Fixed: After a switch to DHCP, NetForge checks that Windows took it. If an old address or gateway is still there, the status bar names it.
- Fixed: Applying IPv4-only DNS servers also clears the IPv6 DNS servers that were set before. The preview lists the ones that go.
- Fixed: NetForge tells Windows when it changes the system proxy, so programs that are already open can pick up the new setting without a restart.
- Security: The DoQ proxy needs the full path to dnsproxy.exe, with a Browse button to pick it. NetForge used to run whatever file of that name came first on PATH, with administrator rights.
- Security: NetForge shows a dnsproxy file's signer and SHA256 before it runs that file for the first time, and warns about versions older than 0.83.1.
- Added: NetForge keeps the newest 5 packet captures and deletes older ones when a new capture starts. You can change the number, see how much space they take and open the folder.
- Security: NetForge checks the SHA256 of its bundled QR libraries before loading them and refuses a file that doesn't match.
- Changed: The bundled QR code library is now QRCoder 1.10.0 from its new home. QR codes made by earlier versions still import.
- Fixed: Applying a profile with mapped drives no longer disconnects every drive it doesn't list. A new "Disconnect other drives" box does that when you want it, and the profile preview shows which drives it would drop.
- Fixed: Share paths with spaces, like \\server\My Share, are accepted in profile drive lists.
- Fixed: NetForge maps a profile's drives for the signed-in user, the account Explorer runs as. It used to map them in its own elevated session, which Explorer can't see.
- Added: With Windows Administrator Protection on, NetForge finds your own settings and profiles, sends proxy and drive changes to your account instead of the hidden admin account, and says so once at startup. When a technician elevates with a different admin account, proxy and drive changes also go to the signed-in user.
- Accessibility: Text in every theme now meets the WCAG AA contrast minimum of 4.5:1. Muted labels are easier to read, and green buttons are a shade darker so their text stands out.
- Accessibility: Pressing Tab shows a blue outline on the focused control.
- Fixed: Dropdowns are dark in every theme instead of white with light text, and scrollbars match the theme.
- Fixed: Checked boxes show a check mark. They used to look empty.
- Accessibility: With Windows high contrast on, NetForge uses your system colors instead of its own theme.
- Accessibility: Screen readers announce a name for the interface metric box.
- NetForge no longer contacts any outside service when it starts. Click Show public IP to look up your address, and turn the public IP lookup, DNS benchmark, release check and RDAP lookup on or off one by one.
- Added the published DoH, DoT and DoQ endpoints for Quad9 Unsecured, Control D, CleanBrowsing and AdGuard. Neustar and Verisign are now one UltraDNS Public entry, and NextDNS builds its addresses from your own configuration ID.
- The DNS preset panel warns where a service has shut down in a country, like Quad9 in France or OpenDNS and Cloudflare in Belgium.
- The DNS tab shows whether each server is Not registered, Registered, In use or Blocked by policy. Registering DoH or DoT now works the same in any Windows display language, and Register DoT turns on Windows' own DoT switch when it's off.
- Wi-Fi details now come from Windows' WLAN API, so they show up in any display language, and 6 GHz and Wi-Fi 7 (802.11be) networks get the right labels.
- When Windows location access is off, the Wi-Fi tab says so and has a button that opens the location settings. The auto-apply inspector shows SSID rules as unavailable instead of not matching.
- Auto-apply profiles can match on the network ID Windows assigns, or require every filled field, like an SSID together with a gateway MAC. A priority decides between two profiles that both match, the inspector says which one won and why, and a profile won't apply twice within 30 seconds.
- Network changes can undo themselves. Tick Revert in 60 seconds and NetForge puts the old settings back unless you click Keep changes, even if the window closes. The last 10 saved states per adapter stay on disk and can be picked in Network Tools after a restart or crash.
- Profiles and the IP tab take extra IPv4 addresses, and a fixed address can sit beside a DHCP lease.
- The IP tab can find a free address. It asks each address in a range who owns it over ARP, lists the ones that answered and suggests one that didn't. With no range typed it stops after five silent addresses, so it doesn't spend ten minutes walking the whole subnet.
- With Spanish selected, status bar messages and pop-up dialogs are in Spanish too. Until now they stayed in English while the rest of the window was translated. The operation log keeps English so support can read it.
- Release IP, Renew IP, Flush DNS, NSLookup, the Winsock, TCP/IP and full network resets, Restore Firewall Backup and adapter Enable and Disable run in the background now, so the window keeps responding while Windows works. Their buttons stay greyed out until they finish.
- Apply DNS checks the new servers in the background before it asks you to confirm. Servers that don't answer no longer freeze the window for a few seconds.
- Fixed a release or renew that Windows couldn't finish, like one waiting on a DHCP server that never answered, being reported as done. The status bar now shows the error Windows gave.
- Auto-apply and the auto-apply inspector no longer stall the window for half a second while they look up the gateway's MAC address.
- Fixed: When NetForge can't read a dnsproxy file's SHA256, signature or version, its check now says why. The line used to be left out with no explanation. A DoQ proxy error log that can't be read is reported the same way.

## [v1.58.1] - 2026-09-28

- Docs: Replaced the one-line pasted install command and the git-clone install option with download-first links (Releases page, and GitHub's Download ZIP for the current main branch).

## [v1.58.0] - 2026-08-12

- Performance: Move connection-status adapter, address, route, and WLAN queries to a non-overlapping background runspace.
- Performance: Cache `netsh wlan show interfaces` output for status and auto-apply consumers with a 60-second TTL.
- Performance: Share one selected-adapter network snapshot between summary and detail views, eliminating duplicate cmdlet calls.
- Reliability: Validate and normalize rollback snapshots before mutation, with branch coverage for restore and mutation failure control flow.
- Security: Warn before contacting remote SMB servers from mapped-drive profile actions, and fail closed during silent applies.
- Performance: Restart adapters for MAC override/revert in a guarded background runspace with re-enable recovery.
- Security: Bound managed hosts data to 64 groups, 256 entries per group, 2,048 total entries, and 16 hostnames per entry.
- Fixed: Use dynamic theme brush resources and replace frozen brushes so startup and runtime theme changes cannot fail on read-only WPF resources.

## [v1.57.0] - 2026-07-01

- Security: Add 10 MB file size limit to profile/configuration import to prevent memory exhaustion.
- Security: Block ProfileStorePath from targeting system directories (Windows, Program Files) when app runs elevated.
- Security: Add consistent Test-ValidDiagnosticTarget to DiagPing, DnsLookup, ContinuousPing, and MTR entry points.
- Fixed: RDAP URL construction missing / separator between endpoint path and ip/ query.
- Fixed: Continuous ping double-timer race on rapid stop-then-start (timer not stopped in stop path).
- Fixed: Missing .GetNewClosure() on Invoke-Ping and Invoke-Traceroute timer callbacks (variable shadowing on re-invocation).
- Fixed: Replace Start-Sleep 500ms UI thread blocks with non-blocking DispatcherTimers in Invoke-ApplyProfileObject and Apply-IPConfiguration.
- Added: 11 tests covering hosts section replacement, DNS catalog edge cases, settings schema validation, RDP launch plan edge cases.

## [v1.56.0] - 2026-07-01

- Performance: Cache Get-NetAdapter results with 10-second TTL to avoid 6+ redundant WMI calls per 30-second cycle.
- Security: Mask Discord webhook URL in UI TextBox; shows redacted form, preserves stored URL on re-save.
- Fixed: Add confirmation dialog before writing to system hosts file.
- Fixed: Eliminate startup theme color flash by injecting resolved BgPrimary into XAML before parsing.
- Added: Schedule validation edge case tests (Weekends, midnight, end-of-day, case-insensitive days).

## [v1.55.0] - 2026-07-01

- Security: Hosts group names now reject newline characters; defense-in-depth strip in section builder.
- Security: Elevation argument quoting escapes trailing backslashes to prevent argument boundary breakout.
- Security: RDP file path quoting applies same trailing-backslash escape.
- Security: QR payload decompression capped at 1 MB to prevent decompression bombs.
- Fixed: SettingsReadWarning key no longer persisted to settings.json on next save.
- Fixed: Stop-MtrTrace now Disposes the PowerShell runspace instead of only stopping it.
- Fixed: Invoke-RestoreLastNetworkState uses non-blocking DispatcherTimer instead of Start-Sleep 500ms.
- Fixed: Remove-SelectedStaticRoute and Remove-SelectedAppRoutingPolicy now require confirmation.
- Fixed: DNS preset list shows empty-state message when filter yields zero results.
- Fixed: Adapter classification regex for Cellular (LTE/5G/4G) used word boundaries to prevent false positive on "Controller".
- Fixed: es-ES.json diacritical marks added throughout (~50 words missing accents/tildes).
- Fixed: DoH/DoT status messages no longer expose internal netsh commands to users.
- Added: 9 MAC address validation tests and 6 adapter classification tests.
- Added: Hosts group name newline rejection test and QR round-trip test.

## [v1.54.0] - 2026-07-01

- Fixed: Diagnostic targets (ping, traceroute, nslookup, port scan, RDAP) now validated for safe characters before use.
- Fixed: Proxy server and bypass values validated before registry write; rejects dangerous characters.
- Added: Five tests for Get-ProfileApplyTarget covering DHCP, static, invalid IP, invalid DNS, and proxy cases.
- Fixed: Continuous ping overlap guard prevents runspace accumulation when probes take longer than the 2-second interval.
- Fixed: ARP cache priming uses 500ms Ping instead of synchronous Test-Connection to avoid blocking UI thread.
- Fixed: Hosts file write uses atomic temp-file-then-copy pattern; backup directory capped at 20 files.
- Fixed: Settings corruption now shows a warning in the status bar after initialization.
- Added: Empty-state guidance text for adapter list and profile list when no items exist.
- Fixed: Ping/traceroute jobs handle timeout (60s/120s) and Failed/Stopped states instead of polling forever.
- Fixed: Hardcoded English strings (Connected, Disconnected, Select an adapter, Not configured, Saved, New) now localized via Get-UiString with en-US and es-ES entries.
- Added: Tooltips on abbreviated buttons (Cable Diag, Auto Metric, Export QR, Import QR).
- Fixed: DoQ proxy path resolution restricted to .exe files only.
- Fixed: Release packager verifies version consistency before packaging.

## [v1.53.0] - 2026-07-01

- Fixed: RDAP CIDR prefix matching used float division; non-byte-aligned prefixes could select wrong endpoints.
- Fixed: Inline RDAP lookup missing partial-byte bit comparison and HTTPS endpoint validation.
- Fixed: 11 async timer callbacks leaked PowerShell runspaces on exception paths (Dispose moved to finally).
- Fixed: Window close now disposes ContinuousPingPS, PortScanPowerShell, and ReachabilityWizardPowerShell.
- Fixed: ~30 hardcoded GitHub Dark hex colors in adapter, WiFi, DNS preset, and profile list items now use theme brushes.
- Fixed: Status bar, RDP status, and profile store status used system named Brushes instead of theme colors.
- Fixed: Connection status dot, adapter status indicator, MAC override, WiFi signal, and continuous ping colors now theme-aware.
- Fixed: ipconfig release/renew adapter name quoting for names with spaces.
- Fixed: Wireshark pcapng path quoting for paths with spaces.
- Fixed: Profile filename length capped at 200 to prevent MAX_PATH failures.
- Fixed: DNS lookup error message now includes exception detail instead of vague text.
- Fixed: Win32_NetworkAdapterConfiguration query uses WQL filter instead of full enumeration.
- Fixed: Spanish locale placeholder.releaseVersion was untranslated.
- Removed: Dead code Get-PrefixFromSubnet (never called).
- Added: PSScriptAnalyzer exclusions now documented with per-rule justification.
- Added: Configuration export privacy modes (full backup vs shareable/redacted) with import preview showing accepted/conflicting/rejected counts.
- Added: Network List Manager identity as an auto-apply match source (network name/GUID/category via COM).
- Added: DNS resolver benchmark in DNS tab (5-query latency test, sorted results, fastest resolver identification).
- Added: RDAP IP ownership lookup in Network Tools (IANA bootstrap endpoint selection, netblock/name/country/entity display).

## [v1.52.0] - 2026-07-01

- Added: DoQ proxy binary trust report (SHA256, Authenticode, version, modified time) and stdout/stderr session logging.
- Added: In-app release and checksum verification in Diagnostics tab (GitHub API, version comparison, asset display).
- Added: DNS provider catalog freshness tool (`tools\Test-DnsCatalogFreshness.ps1`) with capability/endpoint mismatch detection.
- Added: Vendored DLL dependency manifest (`lib\dependencies.json`) with version drift and license file validation.
- Added: Settings schema validation (SettingsSchemaVersion, known-key check, corrupt-file quarantine, migration backups).
- Added: DHCP lease timing and server identity in adapter info panel (lease obtained/expires/remaining, expired flag).
- Added: Auto-apply priority and match-status inspector in Profiles tab.
- Added: GUI locale selector in Diagnostics tab (backed by shipped resource files, persists via settings, restart to apply).
- Added: Capability preflight matrix in Diagnostics tab (admin, modules, cmdlets, executables).

## [v1.51.0] - 2026-06-29

- Added: Diagnostics export privacy mode with a preview manifest and bundled `redaction-report.json`.
- Changed: Diagnostics exports now redact webhook URLs, proxy hosts, mapped-drive UNC paths, SSIDs, MACs, adapter names, and local paths when privacy mode is enabled.
- Added: Pester coverage for diagnostics export redaction, privacy-off behavior, and preview manifest formatting.

## [v1.50.0] - 2026-06-29

- Changed: App interface guards now persist the program path and allowed adapter so they can be reconciled after adapter changes.
- Added: Startup, NetworkChange, and manual Refresh Guards repair for missing or stale NetForge-owned firewall interface rules.
- Added: Pester coverage for persisted app guard policies, added adapters, removed adapters, and unchanged topology.

## [v1.49.0] - 2026-06-29

- Changed: Discord webhook URLs now migrate from plaintext settings to current-user DPAPI-protected storage.
- Added: Pester coverage for protected webhook storage, legacy migration, missing secret, and invalid protected data cases.

## [v1.48.0] - 2026-06-29

- Added: Network Tools app interface guard for restricting a selected executable to one allowed adapter using Windows Firewall/WFP interface filters.
- Added: Apply, remove, refresh, and list controls for NetForge-owned per-app interface rules.
- Added: Pester coverage for app interface guard validation, firewall rule naming, and rule row formatting.

## [v1.47.0] - 2026-06-29

- Added: Optional Discord webhook notification after successful profile applies from GUI, tray, scheduled, auto-apply, RDP, or CLI paths.
- Added: Diagnostics endpoint-policy controls for enabling the webhook and saving the Discord webhook URL.
- Added: Pester coverage for Discord webhook URL validation, redacted logging, and profile payload generation.

## [v1.46.0] - 2026-06-29

- Added: Integrated reachability wizard for DNS, gateway, route, TCP/firewall, and MTU checks from Network Tools.
- Changed: Network diagnostics actions wrap on smaller windows to keep all tools reachable.
- Added: Pester coverage for reachability target parsing and report formatting.

## [v1.45.0] - 2026-06-29

- Added: Network Tools RDP launch workflow that applies a saved profile, starts `mstsc.exe`, and monitors the client process.
- Added: Automatic network-state revert when the RDP client exits, plus manual RDP profile revert.
- Added: Pester coverage for conservative RDP host and `.rdp` file launch-plan parsing.

## [v1.44.0] - 2026-06-29

- Added: CLI profile apply with `-ApplyProfile`, optional `-AdapterName`, and `-Silent` for scripting.
- Changed: CLI applies profiles through the same validation, rollback snapshot, DNS, IP, and environment-action path as GUI/tray applies.
- Added: Pester coverage for CLI profile and adapter resolution.

## [v1.43.0] - 2026-06-29

- Added: Profile QR export/import as PNG using bundled QRCoder and ZXing.Net libraries.
- Added: Versioned compressed NetForge profile QR payloads with duplicate-safe import.
- Added: Pester coverage for QR payload round-trips and non-NetForge payload rejection.

## [v1.42.0] - 2026-06-29

- Added: Persistent compact mode checkbox for laptop-friendly density.
- Changed: Compact mode reduces window minimums and scales captured WPF margins, padding, and font sizes while preserving the default layout.
- Added: Pester coverage for compact-mode setting parsing and density scaling helpers.

## [v1.41.0] - 2026-06-29

- Added: Persistent header theme selector with GitHub Dark, Catppuccin Mocha, and Nord palettes.
- Changed: Core WPF palette brushes now update at runtime for backgrounds, text, borders, accents, hover, selection, and button states.
- Added: Pester coverage for theme catalog completeness and theme-name fallback behavior.

## [v1.40.0] - 2026-06-29

- Added: System tray mode with Open, Hide, Refresh, and Exit actions.
- Added: Tray quick DNS switching with categorized preset menus and rollback-protected apply.
- Added: Tray profile switching for saved profiles against the selected or first active adapter.

## [v1.39.0] - 2026-06-29

- Added: IPv4 First and IPv6 First adapter binding-priority presets in the interface metric panel.
- Changed: Binding priority presets set explicit IPv4/IPv6 metrics while preserving the existing manual and automatic metric controls.
- Added: Pester coverage for the IPv4-first and IPv6-first metric plans.

## [v1.38.0] - 2026-06-29

- Added: Hosts file group editor in Network Tools with add, toggle, remove, refresh, and apply actions.
- Added: NetForge-managed hosts section rendering that preserves unmanaged hosts lines and writes timestamped backups.
- Added: Pester coverage for hosts entry validation, section parsing/replacement, and group output formatting.

## [v1.37.0] - 2026-06-29

- Added: Static route editor in Network Tools for selected-adapter IPv4 and IPv6 manual routes.
- Added: Route validation for CIDR destination prefixes, matching next-hop address family, and route metrics.
- Added: Pester coverage for static route validation, manual-route filtering, and formatted route output.

## [v1.36.0] - 2026-06-29

- Added: Optional static IPv6 address, prefix length, and gateway controls to the IP Configuration tab.
- Changed: IP apply transactions now preserve and roll back manual IPv6 addresses and default routes.
- Added: Pester coverage for IPv6 address/prefix validation and optional IPv6 apply targets.

## [v1.35.0] - 2026-06-29

- Added: Timed endpoint latency histogram from the Diagnostics ping panel.
- Added: Bucketed latency distribution with min/avg/max, p50/p95, and loss percentage.
- Added: Duration validation and Pester coverage for histogram bucket/report formatting.

## [v1.34.0] - 2026-06-29

- Added: WiFi spectrum channel-utilization view after scans.
- Added: Per-BSSID parser retention for channel, signal, band, and radio data from `netsh wlan show networks mode=bssid`.
- Added: Pester coverage for channel aggregation and formatted spectrum output.

## [v1.33.0] - 2026-06-29

- Added: Selected-adapter cable/transceiver diagnostics from the Network Tools diagnostics row.
- Added: Best-effort report for adapter hardware, counters, and driver-exposed cable, SFP, DDM/DOM, optical, and transceiver properties.
- Changed: Diagnostics explicitly report when the selected adapter driver exposes no cable/SFP telemetry.
- Added: Pester coverage for cable/transceiver property matching and report formatting.

## [v1.32.0] - 2026-06-29

- Added: Start/stop packet capture from the Network Tools diagnostics row using Windows `pktmon`.
- Added: Capture output under `%APPDATA%\NetForge\Captures` with ETL plus Wireshark-readable `.pcapng` conversion.
- Added: Optional Wireshark launch when `wireshark.exe` is available, while keeping capture functional without Npcap/Wireshark.
- Added: Pester coverage for timestamped capture paths and packet-capture summary rendering.

## [v1.31.0] - 2026-06-29

- Added: Async TCP port scanner for host and bounded IPv4 CIDR targets from the Network Tools diagnostics row.
- Added: Compact LAN discovery port set for CIDR scans and broader common-service port set for single-host scans.
- Added: Open-service output with service labels, latency, target count, port set, and elapsed time.
- Added: Pester coverage for CIDR expansion, default port selection, and formatted scan results.

## [v1.30.0] - 2026-06-29

- Added: MTR-style continuous traceroute from the Network Tools diagnostics row.
- Added: Per-hop sent, received, loss, last, best, average, and worst latency history with destination detection.
- Changed: Continuous route probes run asynchronously with a five-second cycle and stop cleanly on window close.
- Added: Pester coverage for MTR history aggregation and rendered route table output.

## [v1.29.0] - 2026-06-29

- Added: Scheduled profile switching by day and 24-hour time.
- Added: Profile schema v3 schedule fields with editor controls, diff preview output, and one-minute DispatcherTimer evaluation.
- Changed: Scheduled profile applies reuse the existing rollback-protected profile apply path in quiet mode.
- Added: Pester coverage for schedule day/time normalization, due-minute matching, and invalid schedule rejection.

## [v1.28.0] - 2026-06-29

- Added: Import support for Windows WLAN profile XML files exported by `netsh wlan export profile`.
- Added: WLAN XML imports create DHCP/DNS-auto NetForge profiles with SSID auto-apply metadata while excluding wireless key material.
- Added: Pester coverage for namespaced WLAN XML parsing, SSID hex fallback, and invalid XML rejection.
- Changed: The import dialog now accepts NetForge JSON and WLAN XML files through the same validated dry-run import flow.

## [v1.27.0] - 2026-06-29

- Added: Profile schema v2 environment actions for Windows network category, system proxy, default printer, and mapped drives.
- Added: Profile editor controls for environment actions plus preview diff output for each configured action.
- Added: Rollback snapshot coverage for network category, system proxy, default printer, and mapped-drive state.
- Added: Pester coverage for schema v2 normalization, mapped-drive parsing, and invalid environment profile validation.
- Changed: Profile apply now runs optional environment actions inside the existing rollback mutation wrapper.

## [v1.26.0] - 2026-06-29

- Added: Diagnostics endpoint-policy panel for public-IP lookup and external speed-test controls.
- Added: Persisted `PublicIpLookupEnabled`, `ExternalSpeedTestEnabled`, and `SpeedTestEndpoint` settings.
- Changed: Speed test now uses a selected HTTPS-only endpoint with no hidden HTTP fallback.
- Added: Operation logs for public-IP and speed-test endpoint contacts, skips, failures, and policy saves.
- Added: Pester coverage for endpoint boolean parsing, HTTPS-only catalogs, invalid endpoint fallback, and old HTTP URL removal.

## [v1.25.0] - 2026-06-29

- Added: `strings/en-US.json` and `strings/es-ES.json` resource files for UI localization.
- Added: XAML localization pass that replaces static user-visible text from the resource table before WPF loads the window.
- Added: Runtime localized button/footer strings for controls that change state after launch.
- Added: Pester coverage for locale key parity, static XAML text coverage, dynamic localization keys, and fallback behavior.
- Changed: Release packaging and local checks now include the `strings` directory.

## [v1.24.0] - 2026-06-29

- Added: `dns-providers.json` catalog with provider capabilities for IPv4, IPv6, DoH, DoT, DoQ, filtering category, and DHCP/default entries.
- Added: SHA256 sidecar validation for the DNS provider catalog with embedded preset fallback if the catalog is missing, stale, or invalid.
- Changed: DNS preset list now loads from the validated catalog and shows capability tags in provider descriptions.
- Added: Pester coverage for catalog hash verification, provider conversion, encrypted DNS capability loading, and invalid-provider rejection.
- Changed: Release packaging and local checks now include and validate the DNS provider catalog files.

## [v1.23.0] - 2026-06-29

- Added: Release package builder now writes `NetForge-vX.Y.Z.zip.sha256` beside the zip.
- Added: Optional Authenticode signing for the staged `NetForge.ps1` when a valid code-signing certificate is available.
- Added: Local checks now validate the release zip and checksum file names and contents when `dist` exists.
- Added: README install instructions for verifying downloaded release archives with `certutil`.

## [v1.22.0] - 2026-06-28

- Added: Central `version.json` metadata for release version, date, and package name.
- Added: Version updater for script header, UI labels, README badge, changelog heading, and local working notes.
- Added: Release package builder that names the zip from version metadata and emits SHA256 metadata.
- Changed: Local checks now fail when version metadata drifts across script, README, changelog, working notes, or existing dist zip names.

## [v1.21.0] - 2026-06-28

- Added: Profile storage controls for choosing a custom folder, using a detected OneDrive folder, reverting to local storage, and checking path health.
- Added: Profile store migration with existing-profile copy, same-name conflict blocking, invalid-profile reporting, and backup manifest JSON.
- Added: Atomic app settings persistence for the selected profile store path.
- Added: Pester coverage for profile store path normalization, migration planning, conflict detection, manifest writing, and settings persistence.

## [v1.20.0] - 2026-06-28

- Added: DNS health output now shows configured adapter DNS, selected target resolvers, config leak guard, DoH/DoT endpoint probes, UDP fallback state, resolver latency, and DoQ local listener state.
- Added: DNS apply confirmation now previews target resolver latency and fallback reachability before changing adapter DNS.
- Added: Pester coverage for DNS health formatting, leak guard comparison, UDP probe validation, and DNS wire-query construction.

## [v1.19.0] - 2026-06-28

- Added: Automation names for primary WPF controls.
- Added: Explicit tab order for core adapter, IP, DNS, profile, and diagnostics workflows.
- Added: Accessibility smoke coverage in local Pester tests.

## [v1.18.0] - 2026-06-28

- Added: Local `tools\Test-NetForge.ps1` quality gate.
- Added: PSScriptAnalyzer allowlist settings and Pester tests for parser, profile validation, endpoint parsing, atomic writes, and network signature keys.

## [v1.17.0] - 2026-06-28

- Added: Network-change event handlers for profile auto-apply.
- Changed: Auto-apply now logs trigger sources and uses a five-minute timer fallback.
- Changed: Auto-apply suppresses repeated applies for the same profile and unchanged network signature.

## [v1.16.0] - 2026-06-28

- Added: Persistent operation logs under `%APPDATA%\NetForge\Logs`.
- Added: Crash log files for unhandled dispatcher/domain exceptions.
- Added: Diagnostics zip export with logs, profiles, and selected-adapter state.
- Changed: Empty catch blocks now record warning details.

## [v1.15.0] - 2026-06-28

- Added: Schema-versioned profile normalization and validation.
- Added: Atomic temp-file profile writes with duplicate-name protection.
- Added: Import dry-run summary with accepted/rejected profile rows in diagnostics output.

## [v1.14.0] - 2026-06-28

- Added: Rollback snapshots before IP, DNS, and profile apply operations.
- Added: Manual restore action for the last captured network state in Network Tools.
- Changed: IP, DNS, and profile apply paths now validate target fields before mutating adapter state.

## [v1.13.0] - 2026-06-28

- Added: Profile diff preview against the selected adapter.
- Added: Same/change comparison output for IP mode, address, prefix, gateway, DNS, and auto-apply match fields.

## [v1.12.0] - 2026-06-28

- Added: Profile auto-apply rules for current WiFi SSID and gateway MAC matching.
- Added: Capture-current-network helper in the profile editor.
- Added: Background auto-apply timer that applies the first matching profile to the active adapter.

## [v1.11.0] - 2026-06-28

- Added: NextDNS config ID helper for account-specific encrypted endpoint capture.
- Added: One-click population of DoH template, DoT host, and DoQ upstream fields for NextDNS accounts.

## [v1.10.0] - 2026-06-28

- Added: DoQ local proxy panel for external `dnsproxy.exe` compatible binaries.
- Added: DoQ proxy validation, start/stop controls, bootstrap DNS setting, and local DNS apply action for port 53 listeners.
- Changed: Window cleanup stops any NetForge-managed DoQ proxy process.

## [v1.9.0] - 2026-06-28

- Added: Encrypted DNS health testing for the selected DoH template and DoT host.
- Added: DoH HTTPS DNS-message probe and DoT TCP/TLS DNS-message probe against `example.com`.
- Changed: Health testing runs in a background job and reports per-protocol results in the DNS panel.

## [v1.8.0] - 2026-06-28

- Added: Windows DoT encryption registration using `netsh dns add encryption dothost` with `set encryption` fallback for existing entries.
- Added: DoT host metadata for Google, Cloudflare, Quad9, and AdGuard presets plus custom DoT host entry.
- Changed: Preset switching clears stale encrypted DNS metadata when the selected provider has no DoH or DoT endpoint.

## [v1.7.0] - 2026-06-27

- Added: Windows DoH encryption registration panel using `netsh dns add encryption` with `set encryption` fallback for existing entries.
- Added: DoH template metadata for Google, Cloudflare, Quad9, and AdGuard presets plus custom DoH template entry.

## [v1.6.0] - 2026-06-27

- Added: Adapter priority/interface metric editor for IPv4 and IPv6.
- Added: Automatic metric restore controls for selected address families.

## [v1.5.0] - 2026-06-27

- Added: Adapter-scoped MAC address override panel with validation, random local-unicast generation, apply, and revert.
- Added: Registry-backed `NetworkAddress` management with selected-adapter restart when the adapter is active.

## [v1.4.0] - 2026-06-27

- Added: Advanced adapter switch for Hyper-V, VMware, VirtualBox, VPN/TAP, and other virtual adapters.
- Changed: Adapter classification now labels advanced virtual adapter families separately from physical Ethernet.

## [v1.3.0] - 2026-06-27

- Added: Bluetooth PAN and cellular/mobile broadband adapter enumeration in the adapter list.
- Changed: Connection status and adapter details now use a shared adapter classification path for Ethernet, WiFi, VPN, Bluetooth PAN, and Cellular.

## [v1.2.0] - 2026-06-27

- Added: WiFi network scanner with signal, channel, band, security, and BSSID detail.
- Added: WiFi connect/disconnect controls using Windows WLAN profiles and generated profiles for open or secured personal networks.
- Changed: README version badge, install URLs, feature list, and ASCII-safe configuration storage tree.

## [v1.1.0] - %Y->- (HEAD -> main, tag: v1.1.0, origin/main)

- Added: Add project icon to README
- Added: Add screenshot to README
- v1.1.0 - Ping monitor, connection status, WiFi info, speed test, DNS lookup
- Initial commit - NetForge

## Roadmap archive — 2026-08-10 — ROADMAP.md

<details>
<summary>Original roadmap snapshot</summary>

```markdown
# Roadmap

PowerShell/WPF network adapter manager: IP/DHCP switching, 40+ DNS presets, profile system, diagnostics. Roadmap targets laptop roaming, advanced diagnostics, and deeper DNS-over-* support.

## Planned Features

### Adapter Control

### DNS Over HTTPS/TLS/QUIC

### Profiles

### Diagnostics

### IPv6 & Advanced

### UX

## Competitive Research
- **NetSetMan** — the reference for profile switching; borrow its per-SSID auto-apply pattern.
- **NetAdapter Repair All-in-One** — leader on repair actions; mirror its reset depth.
- **Simple DNSCrypt** — UX reference for encrypted DNS configuration.
- **YogaDNS** — DoH/DoT proxy layer on Windows; study integration approach.

## Nice-to-Haves

## Open-Source Research (Round 2)

### Related OSS Projects
- https://github.com/allisonsteranko/IP-Config-GUI — classic Win7/8 IP config GUI, reference for adapter enumeration patterns
- https://github.com/microsoft/windows-networking-tools — official Microsoft samples, INetworkListManager COM + Windows.Networking.NetworkInformation WinRT APIs
- https://github.com/katlogic/bindip — app-to-adapter binding (poor-man's NETNS) via registry mapping
- https://github.com/xcesco/argon-network-switcher — Java network/proxy/printer/mapped-drive profile switcher, Apache 2.0
- https://github.com/Zaczero/DNSChanger — .NET DNS changer with DoH/DNSCrypt, bundled profiles for Cloudflare/Google/AdGuard/NextDNS/Quad9
- https://github.com/AdguardTeam/dnsproxy — DoH/DoT/DoQ/DNSCrypt proxy for local resolver
- https://github.com/gpailler/DnsProxy — .NET 8 DNS forwarder with interface-change monitoring, runs as Windows service
- https://github.com/HirbodBehnam/Proxy-Switcher — system proxy toggling with tray minimize
- https://github.com/lion06/autoproxyswitcher — auto-proxy based on network change detection, documented Windows APIs
- https://github.com/DnsChanger/dnsChanger-desktop — cross-platform Electron DNS changer

### Features to Borrow
- Per-application adapter binding (bindip) — pin Zoom to Wi-Fi, pin backup to Ethernet, without VPN split tunneling
- System-service mode that watches for interface changes and re-applies policy (gpailler/DnsProxy)

### Patterns & Architectures Worth Studying
- INetworkListManager COM events vs WMI adapter-change polling — Microsoft's own sample uses INetworkListManager; more efficient than our WMI polling
- Profile schema: (SSID/network-name match rules) → (IP config, DNS, proxy, firewall category, printers) — argon-network-switcher's XML schema is a clean reference
- Documented Windows API proxy switching vs registry-poke (lion06/autoproxyswitcher) — survives Windows updates better
- Modern Windows.Networking.NetworkInformation WinRT vs legacy netsh/WMI — NetForge is PowerShell WPF, consider WinRT cmdlets for faster enumeration
- PS5.1 compatibility shim — none of these projects target PS5.1; NetForge's edge is working on LTSC without .NET updates

## Audit Findings (2026-07-01)

### P1

- [ ] P1 -- Move Update-ConnectionStatus networking calls to background runspace
  Why: ConnStatusTimer fires every 30s and runs Get-NetIPAddress, Get-NetRoute, netsh wlan show interfaces synchronously on the UI thread.
  Where: `NetForge.ps1` Update-ConnectionStatus, Update-WifiInfo

- [ ] P1 -- Consolidate duplicate networking cmdlet calls in Update-AdapterDisplay / Update-AdapterDetails
  Why: 10+ networking cmdlet calls with 3 duplicates (Get-NetIPInterface, Get-NetRoute, Get-NetIPAddress) every time adapter selection changes.
  Where: `NetForge.ps1` Update-AdapterDisplay, Update-AdapterDetails

### P2

- [ ] P2 -- Add test coverage for Restore-NetworkSnapshot / Invoke-NetworkMutation control flow
  Why: Safety-critical rollback code has zero test coverage. Extract a testable planning step.
  Where: `tests/NetForge.Tests.ps1`

- [ ] P2 -- Add mapped drive UNC path external-server warning
  Why: Profile QR code imports can map drives to attacker-controlled SMB servers, leaking NTLM hashes from the elevated process.
  Where: `NetForge.ps1` Set-MappedDriveState

- [ ] P2 -- Move Invoke-AdapterRestartForMac to background runspace
  Why: 2.4 seconds of Start-Sleep blocking the UI thread during MAC override/revert.
  Where: `NetForge.ps1` Invoke-AdapterRestartForMac

- [ ] P2 -- Cache netsh wlan show interfaces output with TTL
  Why: Called independently by Update-WifiInfo (every 30s) and Get-CurrentNetworkSignature (every 5m).
  Where: `NetForge.ps1` Update-WifiInfo, Get-CurrentNetworkSignature

### P3

- [ ] P3 -- Add maximum entry count per hosts group
  Why: No limit on entries per group or total groups allows unbounded hosts file growth via crafted import.
  Where: `NetForge.ps1` ConvertTo-HostsManagedSection
```

</details>
