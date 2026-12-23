# Roadmap

Actionable work only. Historical and completed roadmap material is archived in CHANGELOG.md; blocked work is kept in Roadmap_Blocked.md.

## Actionable Items

### IPv6 & Advanced

## Research-Driven Additions

From the 2026-12-23 research pass. Findings, labels and sources are in RESEARCH.md. Bare line numbers mean `NetForge.ps1` at `aa3eaf1`.

### P0

- [ ] P0 — Give background result handlers access to the app's state
  Why: Ping Test, Network Tools Ping, Continuous Ping, DNS Lookup, Port Scan, MTR, Reachability Wizard and Latency Histogram never show a result, and the status bar refreshes only once.
  Evidence: Reproduced on loopback; `$script:` inside a `GetNewClosure()` block belongs to another module (https://learn.microsoft.com/en-us/dotnet/api/system.management.automation.scriptblock.getnewclosure). Three of these also fail in public v1.51.0.
  Touches: `NetForge.ps1` handlers at 4855, 5720, 6184, 6370, 6507, 6586, 6904, 6981, 7011, 7141, 7248, 7525, 7694, 13889, 13929, 14117, 14622, 14746, 15433; `tests/NetForge.Tests.ps1`. Add one helper that takes the work, a state hashtable kept in the timer's `Tag`, and the name of a completion function, then move all 19 onto it. Its tick handler must be a plain script block without `GetNewClosure()`, because a closure also loses the app's functions when NetForge is started as `.\NetForge.ps1` from an elevated prompt.
  Acceptance: Pester runs each handler that can target 127.0.0.1 or a local stub through to the end. The output shows the result, the button is enabled again and the running flag is false. The status bar completes three refreshes in a row. The tests pass with the script started by `-File` and by the call operator, and they fail against `aa3eaf1`.
  Complexity: L

- [ ] P0 — Stop the one-shot refresh timers after a single tick
  Why: Each apply or restore leaves a 500 ms timer running for good, which re-queries the adapter on the UI thread and overwrites what the user types in the IP editor.
  Evidence: One restore called `Update-AdapterDisplay` 10 times in 5.2 seconds. `$refreshTimer` is out of scope when the tick runs.
  Touches: `NetForge.ps1` 3889, 12122, 12519. Use one `Start-OneShotTimer` function that stops the timer passed in as the event sender.
  Acceptance: A test counts exactly one `Update-AdapterDisplay` call in the 3 seconds after a restore, a profile apply and a manual IP apply.
  Complexity: S

- [ ] P0 — Clear the IP editor when the selected adapter has no IPv4 address
  Why: The fields keep the previous adapter's address, so Apply puts it on the wrong adapter.
  Evidence: Reproduced with stand-in snapshots: 10.10.10.5, its mask, its gateway and Static stayed on screen after switching to an adapter with no address.
  Touches: `Update-AdapterDisplay` (5354).
  Acceptance: After switching to an adapter with no IPv4 address, the IP, prefix, mask and gateway fields are empty and DHCP or Static matches that adapter's real setting. A regression test covers it.
  Complexity: S

- [ ] P0 — Retire DNS presets that are dead or changed owner
  Why: `80.80.80.80` and `80.80.81.81` now belong to CheckMe S.r.l. and still answer, so the Freenom preset sends lookups to a company the user never chose. Six more presets don't work as offered.
  Evidence: https://rdap.db.ripe.net/ip/80.80.80.80, https://rdap.arin.net/registry/ip/76.76.19.19, https://mullvad.net/en/help/dns-over-https-and-dns-over-tls, https://blog.uncensoreddns.org/dns-servers/, https://libredns.gr/, https://freedns.zone/en/; no answer from the FreeDNS and puntCAT addresses on 2026-12-23.
  Touches: `dns-providers.json`, `dns-providers.json.sha256`, the embedded table in `NetForge.ps1` (about 790 to 935), `README.md` 74-78, `tests/NetForge.Tests.ps1`. Remove Freenom World, FreeDNS, puntCAT, Mullvad and Alternate DNS. Mark UncensoredDNS and LibreDNS as encrypted only and add their DoH and DoT endpoints. Add a `Retired` list to the JSON.
  Acceptance: The removed addresses appear only in the `Retired` list, not in any preset, the embedded table or the README. An encrypted-only preset can't be applied as plain DNS. A saved profile that uses a retired address shows a warning naming the address when it's selected.
  Complexity: M

### P1

- [ ] P1 — Read UTF-8 files as UTF-8
  Why: Windows PowerShell 5.1 reads files without a BOM as ANSI, so Spanish text and accented profile names are garbled.
  Evidence: https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_character_encoding?view=powershell-5.1; the existing Spanish locale test fails on 5.1.
  Touches: `Read-StringResourceFile` (976), `Get-ProfileImportRecords` (9796), and any other `Get-Content -Raw` on JSON.
  Acceptance: The Spanish locale test passes on Windows PowerShell 5.1, and a profile named "Café Ñandú" survives export and import unchanged.
  Complexity: S

- [ ] P1 — Redact the diagnostics export before it becomes JSON
  Why: The export can be invalid JSON, and it leaks the proxy bypass list.
  Evidence: Ran `ConvertTo-DiagnosticsRedactedText` (15644) on sample data. The parser reported "Unrecognized escape sequence" and `ProxyBypass` came through unchanged.
  Touches: `ConvertTo-DiagnosticsRedactedText`, the diagnostics export caller, the auto-apply log lines built from `Get-NetworkSignatureKey` (12082). Redact fields on the object first and use text patterns only for log text.
  Acceptance: Every JSON file in an export parses with `ConvertFrom-Json`. A seeded proxy bypass host, share path, SSID, gateway MAC and profile name are absent from every file in the archive.
  Complexity: M

- [ ] P1 — Apply static addresses without losing the others, and roll back on a duplicate
  Why: Applying a static address deletes every other IPv4 address on the adapter without warning, and an address conflict goes unreported.
  Evidence: `Invoke-AdapterIPTarget` (4224) removes before it adds. Windows reports `Duplicate` through `AddressState` (https://learn.microsoft.com/en-us/powershell/module/nettcpip/get-netipaddress?view=windowsserver2025-ps). A duplicate cost one plant hours of downtime (https://old.reddit.com/r/PLC/comments/1u4fnv1/). Octet checks before applying (https://github.com/octet-app/octet).
  Touches: `Invoke-AdapterIPTarget`, `Invoke-NetworkMutation`, `Restore-NetworkSnapshot` (3791), the apply preview.
  Acceptance: The preview names every address that will be removed. After an apply the code waits for `Preferred` or `Duplicate`, up to 5 seconds. On `Duplicate` it restores the snapshot and shows the conflicting address. A failed add leaves the original addresses in place. Tests use stubbed cmdlets, plus one check on a real adapter.
  Complexity: M

- [ ] P1 — Keep the rollback snapshot on disk and offer a timed revert
  Why: The snapshot is lost if the app closes, and a change that cuts off a remote session can't undo itself.
  Evidence: `$script:LastNetworkSnapshot` (170, 3700) lives only in memory. NetHop keeps 10 history entries (https://github.com/agateeno/net-hop).
  Touches: `Register-LastNetworkSnapshot` (3700), `Invoke-RestoreLastNetworkState` (3884), `$script:RdpRestoreSnapshot` (12885), a new `snapshots` folder under the config path, and a one-time scheduled task that does the revert if the window is gone. Show the countdown in a bar inside the window, not a dialog.
  Acceptance: After a forced close, reopening NetForge offers the last 10 snapshots per adapter. With "Revert in 60 seconds" on, a change the user doesn't keep is undone at 60 seconds, including after the window is closed.
  Complexity: M

- [ ] P1 — Connect export privacy and import preview to the Export and Import buttons
  Why: v1.53.0 announced both, but nothing calls the code, and `Export-AllConfiguration` (15877) writes every profile unredacted.
  Evidence: `Get-ConfigExportManifest` (9841), `Get-ProfileImportPreview` (9871) and `Format-ImportPreviewReport` (9905) have no callers. The manifest lists `ProxyBypassList`, a field that doesn't exist. The real one is `ProxyBypass`.
  Touches: those three functions, `Export-AllConfiguration`, the import handler, the Settings tab.
  Acceptance: Export offers Full backup and Shareable. A shareable file holds no gateway MAC, proxy server, proxy bypass or drive path. Import shows accepted, conflicting and rejected counts before it writes anything.
  Complexity: M

- [ ] P1 — Match auto-apply rules on network identity, with an order and a cooldown
  Why: An SSID alone is a weak key, two matching profiles have no defined order, and v1.53.0's Network List Manager match was never wired in.
  Evidence: `Test-NetworkListManagerMatch` (11980) has no caller. `Test-ProfileAutoApplyMatch` (12064) uses SSID or gateway MAC only. `Get-CurrentNetworkSignature` (12008) takes the first adapter that is up. https://github.com/rana-gmbh/NetFluss, https://learn.microsoft.com/en-us/windows/win32/api/netlistmgr/nn-netlistmgr-inetwork
  Touches: those functions, the profile schema (`MatchNetworkId`, `Priority`), the auto-apply inspector.
  Acceptance: A rule can require a network ID, or an SSID together with a gateway MAC. With two matches the higher priority wins, and the inspector says why. The same rule doesn't apply twice within 30 seconds. Existing profiles load unchanged.
  Complexity: M

- [ ] P1 — Confirm that switching back to DHCP took effect
  Why: Other tools leave the adapter static when the cable is unplugged, and NetForge reports success without checking.
  Evidence: https://github.com/KurtisLiggett/Simple-IP-Config/issues/60, https://github.com/KurtisLiggett/Simple-IP-Config/issues/213. Needs live validation on NetForge first.
  Touches: `Invoke-AdapterIPTarget` (4231), the status message after an apply.
  Acceptance: With the cable unplugged, going from static to DHCP leaves `Dhcp` as `Enabled` and no manual address, both right away and after the cable is plugged back in. If not, the status bar says which setting is left.
  Complexity: S

- [ ] P1 — Back up the firewall policy before Full Network Reset
  Why: The reset wipes every custom firewall rule and NetForge keeps no copy.
  Evidence: `Invoke-NetworkReset` (13844) runs `netsh advfirewall reset`. The command accepts `export <file>` (https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/netsh-advfirewall).
  Touches: `Invoke-NetworkReset`, a "Restore firewall backup" button on the same panel.
  Acceptance: A reset writes a dated `.wfw` file first and stops if that fails. The status message shows its path, and the button imports it again.
  Complexity: S

- [ ] P1 — Save the hosts file without changing characters, in one atomic step
  Why: Accented characters in a user's own comments are destroyed, and a crash mid-copy can leave a partial file. Other hosts editors lost user trust over damaged files.
  Evidence: `Set-Content -Encoding ASCII` (15021) turned `é` into `??` in a test, and `File.Copy` (15022) isn't atomic. https://github.com/oldj/SwitchHosts/issues/656, https://github.com/microsoft/PowerToys/issues/39856
  Touches: `Save-HostsGroups` (14996). Detect and keep the file's encoding, then use `File.Replace` with a backup, as 10401 and 10747 already do.
  Acceptance: For ANSI, UTF-8 and UTF-8 with BOM files, every byte outside the NetForge block is unchanged after a save, and the previous file exists as a backup.
  Complexity: S

- [ ] P1 — Fix the DNS benchmark's server list and ranking
  Why: It returns one failed row for all servers and can name a dead server the fastest.
  Evidence: Three loopback presets gave one row because of `-ArgumentList @(,$servers), 5` (7521). `Format-DnsBenchmarkReport` (7400) ranked a server with 100% failures first at 0 ms. Only the first 15 presets are ever tested.
  Touches: `Invoke-DnsBenchmark` (7425), `Format-DnsBenchmarkReport`.
  Acceptance: With three local DNS stubs, one of them silent, the report has three rows, the silent one is last and marked "no answer", and "Fastest" names a server that replied. Every preset in the selected category is tested.
  Complexity: S

- [ ] P1 — Run the DoH health check over HTTP/2
  Why: Healthy Quad9 and Hurricane Electric servers are reported as failed.
  Evidence: `HttpWebRequest` (8905) got 505 from both, while `Windows.Web.Http.HttpClient` got HTTP/2 and 200 from four providers on the same PC. https://quad9.net/news/blog/doh-http-1-1-retirement/
  Touches: `Invoke-DohHealthProbe` (8896). Load `System.Runtime.WindowsRuntime`, wrap the async call, and run it off the UI thread.
  Acceptance: The check passes for dns.quad9.net, ordns.he.net, cloudflare-dns.com and dns.google, shows the HTTP version used, and still fails for a host with an invalid certificate.
  Complexity: S

- [ ] P1 — Refresh the adapter list when an adapter is added or removed
  Why: Technicians plug in USB network adapters all day, and the list stays stale until Refresh is clicked.
  Evidence: The network change handler (12350-12357) clears the cache but never calls `Refresh-AdapterList` (5235). https://github.com/KurtisLiggett/Simple-IP-Config/issues/206
  Touches: `Register-NetworkChangeAutoApply`, `Refresh-AdapterList`.
  Acceptance: A USB adapter shows up within 3 seconds of being plugged in and disappears when removed. The current selection and any unsaved edits stay as they were.
  Complexity: S

- [ ] P1 — Publish a release once the P0 items are in
  Why: The public download is v1.51.0, whose ping tools don't work, and seven minor versions have never shipped.
  Evidence: https://github.com/SysAdminDoc/NetForge/releases
  Touches: `version.json`, `CHANGELOG.md`, `tools/New-NetForgeReleasePackage.ps1`.
  Acceptance: Waiting on the maintainer's go-ahead. Recommend: release right after the four P0 items, because the public build has visibly broken tools and a DNS preset that now leads to another company. The risk is shipping eight versions of change at once, so walk every tab on a clean PC first. Fallback: a v1.51.1 with only the P0 fixes that apply there.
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

- [ ] P2 — Tell running programs when the system proxy changes
  Why: NetForge writes the registry values, but open programs keep the old proxy until they re-read it.
  Evidence: `Set-SystemProxyState` (10052) sends no notification. https://learn.microsoft.com/en-us/windows/win32/wininet/option-flags documents options 37 and 95 for this.
  Touches: `Set-SystemProxyState`.
  Acceptance: An open browser that follows the system proxy picks up the change without a restart.
  Complexity: S

- [ ] P2 — Detect Administrator Protection and warn about the separate profile
  Why: When it's on, elevated apps run as a hidden account, so settings, proxy values and drives would go to the wrong user. Microsoft's security baselines turn it on from October 2026.
  Evidence: https://learn.microsoft.com/en-us/windows/security/application-security/application-control/administrator-protection/. Needs live validation on a test machine with it switched on.
  Touches: the startup elevation block (30-60), the config path, `Set-SystemProxyState`, `Set-MappedDriveState`.
  Acceptance: With the feature on, NetForge finds the signed-in user's existing profiles, or shows one message that explains where they are. Proxy and drive settings either reach the signed-in user or are disabled with a reason.
  Complexity: M

- [ ] P2 — Require a full path and a current version for dnsproxy
  Why: NetForge runs whatever `dnsproxy` it finds on `PATH` with administrator rights, and versions before 0.83.1 have published advisories.
  Evidence: `Resolve-DoqProxyPath` (9160), `Get-DoqProxyTrustReport` (9214), https://github.com/AdguardTeam/dnsproxy/security/advisories
  Touches: both functions, the DoQ panel.
  Acceptance: A bare file name is refused with a message asking for the full path. NetForge shows the file's version, signer and hash before running it for the first time. A version below 0.83.1 shows a warning with a link to the releases page.
  Complexity: S

- [ ] P2 — Update the bundled QR library and pin dependencies
  Why: QRCoder is three releases behind, its project moved, and the manifest has no hashes to check the DLLs against.
  Evidence: `lib/dependencies.json`; https://github.com/Shane32/QRCoder/releases (v1.10.0, 2026-12-19) and https://github.com/Shane32/QRCoder/pull/728; https://github.com/pester/Pester/releases (6.3.0); `tools/Test-NetForge.ps1:167`
  Touches: `lib/QRCoder.dll`, `lib/dependencies.json`, the DLL loading code, `tools/Test-NetForge.ps1`.
  Acceptance: The manifest has a SHA256 for each DLL and NetForge won't load a file that doesn't match. A QR code made by v1.58.1 still imports. The test script names the Pester major version it was tested with.
  Complexity: S

- [ ] P2 — Move blocking network calls off the UI thread
  Why: The window freezes during lease renewals, resets, lookups and DNS preview checks.
  Evidence: `Invoke-DnsApplyHealthPreview` (8472) tries up to 4 servers at 900 ms each on the UI thread. `Get-CurrentNetworkSignature` (12008) pings for up to 500 ms there.
  Touches: those two, `ipconfig` release and renew, `nslookup`, `Invoke-NetworkReset`, adapter enable and disable. Depends on the P0 handler item.
  Acceptance: With unreachable DNS servers, the window can still be moved and no single UI thread block lasts over 100 ms during any of these actions.
  Complexity: L

- [ ] P2 — Remove leftover IPv6 DNS when an IPv4-only preset is applied
  Why: Windows can keep using the old provider's IPv6 servers after the user switches.
  Evidence: `Get-DnsPresetApplyTarget` (4048) and `Invoke-AdapterDNSTarget` (4267) send only the new addresses. https://github.com/DnsChanger/dnsChanger-desktop/issues/75. Needs live validation first.
  Touches: `Invoke-AdapterDNSTarget`, the DNS preview text.
  Acceptance: After switching from a preset with IPv6 to one without, the adapter has no manual IPv6 DNS servers left and the preview says they'll be removed.
  Complexity: S

- [ ] P2 — Make profile schedules catch up and show the next run
  Why: A schedule fires only while NetForge is open and only in its exact minute, and "Next scheduled" almost never shows a time.
  Evidence: `Test-ProfileScheduleDue` (9653), read in code.
  Touches: `Test-ProfileScheduleDue`, the schedule timer, the profile editor text.
  Acceptance: A schedule missed by up to 15 minutes, for example while the PC slept, runs once on wake. The Profiles tab shows the next run's date and time. The editor says that NetForge has to be running.
  Complexity: S

- [ ] P2 — Limit how much packet capture data is kept
  Why: Each capture can reach 128 MB and nothing ever deletes the files.
  Evidence: `Start-PacketCapture` (15103), `--file-size 128` (15119), folder set at 15046.
  Touches: `Start-PacketCapture`, the Settings tab.
  Acceptance: NetForge keeps the newest 5 captures by default, the number can be changed, and the panel shows the folder's size with an Open folder button.
  Complexity: S

- [ ] P2 — Correct the README
  Why: It claims 40+ presets when the catalog has 36, and doesn't mention that Smart App Control blocks unsigned scripts. (The screenshot section is covered in the blocked list.)
  Evidence: `README.md` 73-78; https://support.microsoft.com/en-us/windows/security/threat-malware-protection/smart-app-control-frequently-asked-questions; https://www.netsetman.com/en/freeware
  Touches: `README.md`.
  Acceptance: The preset count matches the catalog, a Requirements note covers Smart App Control, and one line says NetForge is free for work use under MIT.
  Complexity: S

- [ ] P2 — Remove functions that nothing calls
  Why: Unused code looks like finished features.
  Evidence: `Get-DynamicLocalizationKeyList` (1001), `Resolve-CompactModeSetting` (3300), `Select-RdapBootstrapEndpoint` (7271) and `Format-AppRoutingRuleRows` (13216) have no callers in the app.
  Touches: `NetForge.ps1`, their tests.
  Acceptance: Each is either called by the feature it was written for or deleted along with its tests.
  Complexity: S

### P3

- [ ] P3 — Find a free address on the current subnet
  Why: Technicians on undocumented machine networks have to guess an address and hope it's unused.
  Evidence: https://old.reddit.com/r/PLC/comments/1tvneel/ (103 comments). The same thread reports that fast scans crash older controllers.
  Touches: IP tab, a new ARP-only probe that sends no TCP or ICMP traffic.
  Acceptance: For a chosen range, NetForge sends one ARP request at a time with at least 50 ms between them, lists the addresses that answered, and suggests one that didn't. The result says that a powered-off device can still own the address.
  Complexity: M
