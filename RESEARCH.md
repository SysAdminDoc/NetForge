# Research — NetForge

Date: 2026-12-23 — replaces all prior research.

Based on commit `aa3eaf1` (v1.58.1, 2026-09-28). Line numbers refer to `NetForge.ps1` at that commit. Each finding carries one of these labels:

- **Verified**: reproduced by running the real function on Windows PowerShell 5.1 against loopback targets, stand-in adapters or temp files, or read directly on the cited page.
- **Likely**: read in the code, and it follows a pattern that was reproduced elsewhere.
- **Assumption**: a judgment, not a measurement.
- **Needs live validation**: has to be tried on a real adapter or a test machine before anyone builds on it.

## Executive Summary

NetForge covers more ground than any free Windows IP switcher found in this pass, but much of its diagnostics side doesn't work. Eight features were run and none of them ever shows a result, because their result handlers lose access to the app's own state (Verified). The Ping Test, Network Tools Ping and Continuous Ping also fail in v1.51.0, the version people can download today. Two more defects can put a wrong address on an adapter, and several DNS presets are dead or now belong to a different company. Fix those before adding anything. After that, the best openings are the things field technicians ask for and scripts do badly: several addresses on one adapter, a warning when an address is already taken, and a rollback that survives a lost connection.

Top opportunities, in order:

1. Repair the result handlers behind 19 background jobs (P0).
2. Stop the one-shot refresh timers that never stop, and clear the IP editor when the selected adapter has no address (P0).
3. Retire DNS presets that are dead or changed owner, above all `80.80.80.80` (P0).
4. Make the diagnostics export valid JSON and redact the fields it misses (P1).
5. Apply static addresses without losing the others, and roll back when Windows reports a duplicate (P1).
6. Keep the rollback snapshot on disk and offer a timed revert (P1).
7. Connect the export privacy, import preview and network identity code that v1.53.0 announced but never wired in (P1).
8. Test DNS over HTTPS with HTTP/2, so healthy Quad9 and Hurricane Electric servers stop failing (P1).
9. Support several addresses per profile, plus a static address beside DHCP (P1).
10. Publish a release once the P0 items are in, since the public build is seven minor versions behind (P1, needs the maintainer's go-ahead).

## Product Map

**Core workflows**

- Pick an adapter, then set DHCP or a static IPv4/IPv6 address, gateway, DNS, metric or MAC address.
- Save that as a profile. Apply it from the window, the tray, the command line (`-ApplyProfile`, `-AdapterName`, `-Silent`), a schedule, or a network change.
- Choose DNS from a 37-entry catalog, register DoH or DoT with Windows, or run a local dnsproxy for DoQ.
- Diagnose with ping, traceroute, MTR, latency histogram, port scan, reachability wizard, DNS lookup, RDAP, speed test, packet capture and a cable check.
- Edit hosts groups, static routes and per-app firewall rules, and start RDP sessions from a profile.

**User personas**

- Controls and field technicians who move between isolated machine networks. This is the clearest demand: r/PLC threads from 2023 and 2026, and r/sysadmin in 2026.
- IT staff who support those technicians and don't want to hand out administrator rights.
- Home and power users who switch DNS providers.

**Platforms and distribution**

- Windows 10 and 11, Windows PowerShell 5.1, WPF. The whole app runs elevated.
- Ships as a zip on GitHub Releases, unsigned. The latest public release is v1.51.0 (published 2026-06-29, 25 downloads as of 2026-12-23). v1.52.0 through v1.58.1 exist only in source.

**Integrations and data flows**

- Reads and writes through NetTCPIP, DnsClient and NetSecurity cmdlets, `netsh`, `pktmon`, Network List Manager COM and the WinINet proxy registry values.
- Stores settings, profiles, logs and captures under `%APPDATA%\NetForge`. Sensitive settings use DPAPI.
- Outbound calls: public IP lookup, release check, RDAP, speed test and an optional Discord webhook. There is no telemetry.
- Bundled files: `lib/QRCoder.dll` 1.8.0.0, `lib/zxing.dll` 0.16.11.0, `dns-providers.json`, `strings/en-US.json`, `strings/es-ES.json`.

## Competitive Landscape

Star counts and versions were read on 2026-12-23.

**Octet** (7 stars, MIT, v0.4.3, 2026-12-15). Closest new rival.
- Does well: asks the network whether an address is taken before applying it, pings the gateway and DNS afterward, supports several addresses, and elevates only for the change itself.
- Learn: the conflict check and the check after applying.
- Avoid: needing Npcap for the switch-port feature.

**NetHop** (0 stars, MIT, v0.6.0 prerelease, 2026-10-23).
- Does well: touches only what differs, rolls back the adapters it touched, keeps 10 history entries, and gives automations a cooldown and loop protection.
- Learn: minimal-diff apply, and matching adapters by GUID, then MAC, then name.
- Avoid: a background service before the core is stable.

**NetFluss** (691 stars, GPL-3.0, v2.9, 2026-12-13).
- Does well: DNS rules per Wi-Fi network that can be pinned to one access point because "an SSID alone is a weak key". It waits out captive portals and has a switch for each online lookup.
- Learn: all three. Its closed issue #69 is a warning too, since its rules silently never ran when an unrelated option was off.
- Avoid: copying code. It's GPL and NetForge is MIT.

**NETworkManager** (9,094 stars, GPL-3.0, 2026.12.18.0, 2026-12-17).
- Does well: breadth, release pace and documentation.
- Learn: its users asked for several IPv4 addresses per profile (#157) and DHCP with static coexistence (#2264). Both shipped.
- Avoid: competing on breadth. NetForge can't win that with one script.

**Simple IP Config** (408 stars, last release 2.9.7, 2023-03-13).
- Does well: small, fast, and still the name people recommend on r/PLC.
- Learn: its open bugs are a test list. Adapters don't return to automatic (#60, #213) and the adapter list doesn't refresh after a network card is plugged in (#206).
- Avoid: one address per profile, its most discussed request (#8, 15 comments).

**dnsChanger** (1,382 stars, v3.0.0 prerelease, 2026-12-22).
- Does well: a simple DNS-only switcher.
- Learn: #74 (12 reactions) is a crash caused by the missing `wmic` tool, and #75 reports IPv6 DNS servers that stay behind.
- Avoid: depending on tools Windows is removing.

**DNS Hop** (148 stars, v2.4.10, 2026-12-14).
- Does well: DNS benchmarks and one-click switching.
- Learn: a user couldn't make sense of its leak test result (#5), so any verdict needs a plain explanation.
- Avoid: a bare pass or fail badge.

**SwitchHosts** (27,596 stars, v5.0.4-beta.2, 2026-12-18) and **Hosts File Editor** (1,276 stars, v1.5.2, 2026-07-14).
- Do well: hosts groups and quick toggles.
- Learn: SwitchHosts issues #656 and #622 report an emptied hosts file, the worst failure this feature has.
- Avoid: rewriting lines the user didn't ask to change.

**simplewall** (9,525 stars, 3.9.3 prerelease, 2026-12-20).
- Does well: per-app firewall control.
- Learn: per-app rules break when a program's path changes (#1727, 16 reactions). NetForge's app guard rules share that limit.
- Avoid: becoming a firewall.

**Network Profile Changer** (3 stars, v1.1.1, 2026-10-14).
- Does well: aimed at controls technicians, with vendor presets and an address scan.
- Learn: the audience is specific and named.
- Avoid: aggressive scanning of control networks. r/PLC users report crashed controllers and robots.

**NetSetMan** (commercial, 5.4.0, 2025-03-05).
- Does well: the reference product. Several addresses per adapter, automatic switching on many conditions, and a service for non-admin users.
- Learn: its free edition is for non-commercial use only. NetForge is MIT and free at work, which deserves a line in the README.
- Avoid: gating basics by edition.

**YogaDNS** (commercial, v1.51). Does per-hostname DNS rules well. Learn: show which rule answered. Avoid: a DNS proxy driver inside NetForge.

**GlassWire** (commercial, Premium from $2.99 a month billed yearly). Does history and alerts well, and sells DNS and proxy change monitoring as a paid feature. Learn: "something changed your DNS" is worth money to people. Avoid: a resident monitor.

**DNS Jumper** (freeware, v2.3, 2023-11-09) and **PingPlotter** (commercial, from $6.99 a month). Learn: apply the fastest resolver in one click, and make path history readable. Avoid: copying either in full.

**Scripts** are the real incumbent. The top answer in the 2023 r/PLC thread is "make batch files", and the 2026 r/networking thread asking for a free NetSetMan alternative mostly got scripts as answers. NetForge has to beat a script on safety: conflict detection, rollback, and never applying to the wrong adapter.

## Reported Issues

The repository has no open or closed issues, no pull requests and no discussions as of 2026-12-23. With 9 stars and 25 downloads of the current release, that silence isn't evidence that the features work. The ping tools have been broken in the public build since at least v1.51.0 and nobody has reported it.

Problems in other projects' trackers that NetForge shares or should test for:

| Source | Report | NetForge status |
| --- | --- | --- |
| Simple IP Config #60, #213 | Adapter doesn't return to automatic | Never confirms the change took effect. Needs live validation with the cable unplugged |
| Simple IP Config #206 | Adapter list is stale after a USB network card is added | Likely. The network change handler clears a cache but never refreshes the list (12350-12357) |
| Simple IP Config #8, NETworkManager #157, #2264 | Several addresses, or static beside DHCP | Missing, and applying a static profile deletes the extra addresses |
| dnsChanger #75 | IPv6 DNS stays behind | Likely when an IPv4-only preset follows an IPv6 one. Needs live validation |
| SwitchHosts #656, #622, PowerToys #39856 | Hosts file emptied or damaged | Keeps unmanaged lines, but damages non-ASCII characters (Verified) |

## Security, Privacy, and Reliability

**Result handlers can't reach the app's state (Verified).** A script block returned by `GetNewClosure()` is bound to its own dynamic module, so `$script:` inside it isn't the app's `$script:`. Writes vanish and reads return nothing. Of the 33 `GetNewClosure()` calls, 19 use `$script:`.
- Ran and failed: Ping Test (6586), Latency Histogram (6904), Continuous Ping (6981, 7011), DNS Lookup (7248), Network Tools Ping (13889), MTR (14117), Reachability Wizard (14622), Port Scan (14746).
- The connection status bar (5720) refreshes once and then never again. This one is new in v1.58.0 (commit `fbec56b`) and works in v1.51.0.
- Same pattern, not run (Likely): MAC restart (4855), Wi-Fi scan (6184), Wi-Fi connect (6370), public IP (6507), speed test (7141), DNS benchmark (7525), release check (7694), traceroute (13929), RDAP (15433).
- v1.51.0 was run as well. Ping Test, Network Tools Ping and Continuous Ping fail there the same way.
- There's a second failure on top of this. When a script is started as `.\NetForge.ps1` from a prompt that's already elevated (README line 209), a closure can't find the script's functions either, so it stops at the first call to one. A small test script confirmed this. NetForge itself wasn't started that way (Likely).
- Fix that works (Verified on a real `DispatcherTimer` with the script started by `-File`, by the call operator and dot-sourced): a plain handler without `GetNewClosure()`, its state in the timer's `Tag`, and the timer taken from the event's sender argument.

**One-shot timers that never stop (Verified for restore, Likely for the other two).** The timers at 3889, 12122 and 12519 have the opposite problem: no closure, so `$refreshTimer` is gone by the time the tick runs and `Stop()` hits nothing. One restore called `Update-AdapterDisplay` 10 times in 5.2 seconds. Every apply leaves another timer that queries the adapter twice a second on the UI thread and overwrites whatever the user is typing in the IP editor.

**The IP editor keeps the previous adapter's address (Verified).** `Update-AdapterDisplay` (5354) doesn't clear the fields when the newly selected adapter has no IPv4 address. Switching from an adapter at 10.10.10.5/16 to an empty one left 10.10.10.5, the mask, the gateway and the Static choice in place. Clicking Apply would then put the first adapter's address on the second.

**DNS presets that point at the wrong place (Verified).**
- `Freenom World` (80.80.80.80, 80.80.81.81) still answers, but both addresses were registered to CheckMe S.r.l., San Marino, on 2026-09-16. Anyone using this preset now sends their DNS to a company they didn't choose.
- `Alternate DNS` lists 76.76.19.19, which is registered to Twingate Inc. The provider now documents other addresses.
- `Mullvad DNS`: the public service ended on 2026-11-02, and its addresses never accepted plain DNS.
- `UncensoredDNS` and `LibreDNS` document encrypted DNS only, while the catalog offers them as plain DNS.
- `FreeDNS`: its domain is for sale. `FreeDNS` and `puntCAT` gave no answer on 2026-12-23.

**Diagnostics export (Verified).** `ConvertTo-DiagnosticsRedactedText` (15644) runs text patterns over finished JSON. The network path pattern also matches the doubled backslashes in ordinary paths, and the result no longer parses. `ProxyBypass` isn't redacted. SSIDs are redacted only when a saved profile names them, and the auto-apply log holds SSID, gateway and MAC address (Likely).

**Applying a static address (Likely).** `Invoke-AdapterIPTarget` (4224) deletes every existing IPv4 address and default route, then adds one address. Extra addresses go without warning, and if the add fails the adapter is left with none until the rollback runs. Windows reports a duplicate through the `AddressState` value of `Get-NetIPAddress`, and NetForge never reads it.

**Rollback (Likely).** The snapshot is one variable in memory (170, 3700). It's lost if the app closes, and nothing reverts by itself when a change cuts off a remote session.

**Resets (Likely).** `Invoke-NetworkReset` (13844) runs `netsh advfirewall reset` without a backup, although the command takes `export <file>` for exactly that.

**Hosts file (Verified on a temp file).** `Save-HostsGroups` (14996) writes ASCII, so `é` in a user's own comment became `??`. It replaces the file with `File.Copy`, which isn't atomic, while the profile and settings writers already use `File.Replace` (10401, 10747).

**DNS over HTTPS probe (Verified).** `Invoke-DohHealthProbe` (8896) uses `HttpWebRequest`, which speaks only HTTP/1.x. Quad9 retired DoH over HTTP/1.1 on 2025-12-15, and both Quad9 and Hurricane Electric answered 505. Windows' built-in `Windows.Web.Http.HttpClient` got HTTP/2 and 200 from all four servers tried, from the same PowerShell version and with nothing installed.

**DNS benchmark (Verified).** Line 7521 passes the server list nested one level too deep, so three presets came back as one failed row. `Format-DnsBenchmarkReport` (7400) then sorts on average time alone and named a server with 100% failures "Fastest" at 0 ms. The benchmark also stops at the first 15 presets of the 36 that have addresses, without saying so.

**Encrypted DNS claims (Needs live validation).** NetForge registers a DoH template or DoT host and treats matching English `netsh` text as success (8611, 8669). It doesn't check whether Windows uses it. Microsoft's DoT post also requires `netsh dns add global dot=yes`. A third-party script author reports that a per-interface `DohFlags` value is needed too, which conflicts with Microsoft's description.

**Running elevated.**
- `Resolve-DoqProxyPath` (9160) falls back to searching `PATH`, and `Get-DoqProxyTrustReport` (9214) then runs what it finds with administrator rights.
- dnsproxy has five published advisories, one medium and four low, all fixed by v0.83.1. NetForge gives no version warning. The latest version is v0.87.1 (2026-12-07).
- Administrator Protection arrived with KB5120998. It's off by default, but Microsoft's security baselines turn it on from October 2026. It runs elevated apps under a separate hidden account with its own profile. NetForge's settings, HKCU proxy values and mapped drives would then belong to that account (Needs live validation).
- `Set-MappedDriveState` (10139) disconnects every mapped drive that isn't in the profile. Drives mapped by an elevated process don't show up in the user's normal session.

**Privacy defaults.** `Update-PublicIP` runs at startup and `PublicIpLookupEnabled` defaults to on (135). The same switch also controls the DNS benchmark (7426), the release check (7643) and RDAP (15343), so turning off one turns off all four.

**Schedules (Likely).** `Test-ProfileScheduleDue` (9653) is true only during the exact minute, and only while NetForge is running. A PC that was asleep at that minute skips the change without a message.

**Wi-Fi.** The parsers read English `netsh wlan` text, and German Windows prints `Funktyp`, `Kanal` and `Authentifizierung` instead. With location services off, `netsh wlan show networks` prints a permission message instead of networks (Verified on Windows 11), and nothing in NetForge looks for it.

## Architecture Assessment

- **Size.** `NetForge.ps1` has 16,348 lines and 412 functions, up from 362 at v1.51.0. The module split is already on the blocked list. Until then, the best step is fewer copies of the same pattern.
- **One async runner.** The code sets up 30 `DispatcherTimer` objects by hand. Replace the job-and-poll copies with one helper that takes the work, a state hashtable kept in the timer's `Tag`, and the name of a completion function. That removes both timer bugs and gives tests one place to hook in.
- **One DNS catalog.** The providers exist twice, in `dns-providers.json` and in the embedded table (about 790 to 935). Every fix has to be made in both. Generate the embedded table from the JSON when packaging.
- **One apply transaction.** Address, DNS, route and proxy changes should share one path: snapshot, apply, verify, then keep or roll back.
- **One Wi-Fi provider.** Move SSID, band, radio and security reads to the native WLAN API and drop the text parsers.
- **Dead or unwired code.** Nothing in the app calls `Get-ConfigExportManifest`, `Get-ProfileImportPreview`, `Format-ImportPreviewReport`, `Test-NetworkListManagerMatch`, `Get-DynamicLocalizationKeyList`, `Resolve-CompactModeSetting`, `Select-RdapBootstrapEndpoint` or `Format-AppRoutingRuleRows`. The first four are features the changelog lists as shipped in v1.53.0.
- **Test gaps.** The Pester suite tests helpers and planners. It never runs a background job through to its result handler, which is how 19 broken handlers passed. Tests against loopback targets would cover them without touching the network configuration.
- **Text files.** `Read-StringResourceFile` (976) and `Get-ProfileImportRecords` (9796) read UTF-8 files without naming the encoding. Windows PowerShell 5.1 then assumes the ANSI code page, so Spanish accents turn into garbage.
- **Test tooling.** `tools/Test-NetForge.ps1:167` accepts any Pester from 5.0 up and now loads 6.x if it's installed. The suite hasn't been confirmed on 6.
- **Documentation drift.** The README says "Coming soon" under Screenshots, claims "40+" presets (the catalog has 36 plus DHCP) and still lists Mullvad and Alternate DNS.

**Coverage check.** Security, accessibility, localization, logging, testing, docs, distribution, offline use, migration and upgrades each have a finding above or a roadmap item. Plugins, mobile and multi-user or fleet management are left out on purpose (see Rejected Ideas).

## Rejected Ideas

- **Keyboard shortcuts**: product rule, and already recorded in the blocked list.
- **Switch and port discovery over LLDP or CDP** (NETworkManager #196, Octet): Octet needs the Npcap driver for it. Worth another look only if `pktmon` alone can capture those frames.
- **Full subnet scanner** (Network Profile Changer, r/PLC 1tvneel): users report crashed controllers and robots. The roadmap has a slow, ARP-only address finder instead.
- **DNS leak test** (DNS Hop #5): needs an outside service, and users misread the result.
- **Per-hostname DNS rules** (YogaDNS): needs a resident DNS proxy or driver.
- **Always-on firewall or change monitor** (simplewall, GlassWire): a different product.
- **Bundling dnsproxy**: shifts its security updates onto NetForge. Keep it user-supplied.
- **DoQ, ODoH or DNSCrypt inside the script**: no Windows PowerShell 5.1 support without new native dependencies.
- **Automatic RDAP lookups and a central address plan**: privacy cost for the first, server product for the second.
- **Cloud sync, fleet management and a mobile app**: no request found anywhere in this pass.
- **Plugin system**: premature with no outside contributors.
- **C# rewrite**: the defects found here are fixable in place.
- **Submitting to awesome-windows now**: its submission criteria ask for at least 100 stars.

## Sources

**Open source projects**
- https://github.com/octet-app/octet
- https://github.com/octet-app/octet/releases
- https://github.com/agateeno/net-hop
- https://github.com/rana-gmbh/NetFluss
- https://github.com/BornToBeRoot/NETworkManager
- https://github.com/KurtisLiggett/Simple-IP-Config
- https://github.com/DnsChanger/dnsChanger-desktop
- https://github.com/center2055/DNS-Hop
- https://github.com/oldj/SwitchHosts
- https://github.com/scottlerch/HostsFileEditor
- https://github.com/henrypp/simplewall
- https://github.com/rmzncakir/network-profile-changer
- https://github.com/helgeklein/Win-DNS-DoH-PoSh

**Issue reports**
- https://github.com/rana-gmbh/NetFluss/issues/69
- https://github.com/BornToBeRoot/NETworkManager/issues/157
- https://github.com/BornToBeRoot/NETworkManager/issues/196
- https://github.com/BornToBeRoot/NETworkManager/issues/2264
- https://github.com/BornToBeRoot/NETworkManager/issues/3053
- https://github.com/KurtisLiggett/Simple-IP-Config/issues/8
- https://github.com/KurtisLiggett/Simple-IP-Config/issues/60
- https://github.com/KurtisLiggett/Simple-IP-Config/issues/206
- https://github.com/KurtisLiggett/Simple-IP-Config/issues/213
- https://github.com/DnsChanger/dnsChanger-desktop/issues/74
- https://github.com/DnsChanger/dnsChanger-desktop/issues/75
- https://github.com/center2055/DNS-Hop/issues/5
- https://github.com/oldj/SwitchHosts/issues/622
- https://github.com/oldj/SwitchHosts/issues/656
- https://github.com/henrypp/simplewall/issues/1727
- https://github.com/microsoft/PowerToys/issues/43
- https://github.com/microsoft/PowerToys/issues/39856

**Commercial and freeware**
- https://www.netsetman.com/en/freeware
- https://www.netsetman.com/en/pro
- https://www.netsetman.com/en/version
- https://yogadns.com/
- https://www.glasswire.com/pricing/
- https://www.sordum.org/7952/dns-jumper-v2-3/
- https://www.pingplotter.com/products/

**Curated lists**
- https://github.com/awesome-foss/awesome-sysadmin
- https://github.com/0PandaDEV/awesome-windows
- https://github.com/Axorax/awesome-free-apps

**Community**
- https://old.reddit.com/r/PLC/comments/10q7a2e/
- https://old.reddit.com/r/PLC/comments/1tvneel/
- https://old.reddit.com/r/PLC/comments/1u4fnv1/
- https://old.reddit.com/r/sysadmin/comments/1rj102u/
- https://old.reddit.com/r/networking/comments/1xe6b03/
- https://superuser.com/questions/679134/add-a-static-ip-alias-to-a-dhcp-interface-on-windows-8-and-above

**Standards and research**
- https://www.rfc-editor.org/rfc/rfc5227
- https://www.rfc-editor.org/rfc/rfc8484
- https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html
- https://www.w3.org/WAI/WCAG22/Understanding/focus-visible.html
- https://arxiv.org/abs/1907.08089

**Platform documentation**
- https://learn.microsoft.com/en-us/dotnet/api/system.management.automation.scriptblock.getnewclosure
- https://mdgrs.hashnode.dev/scriptblock-and-sessionstate-in-powershell
- https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_character_encoding?view=powershell-5.1
- https://learn.microsoft.com/en-us/powershell/module/nettcpip/get-netipaddress?view=windowsserver2025-ps
- https://learn.microsoft.com/en-us/powershell/module/nettcpip/new-netipaddress?view=windowsserver2025-ps
- https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/netsh-interface
- https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/netsh-advfirewall
- https://learn.microsoft.com/en-us/windows-server/networking/dns/doh-client-support
- https://learn.microsoft.com/en-us/dotnet/api/system.net.httpwebrequest.protocolversion?view=netframework-4.8.1
- https://learn.microsoft.com/en-us/uwp/api/windows.web.http.httpclient?view=winrt-26100
- https://learn.microsoft.com/en-us/windows/win32/fileio/moving-and-replacing-files
- https://learn.microsoft.com/en-us/windows/win32/wininet/option-flags
- https://learn.microsoft.com/en-us/windows/win32/nativewifi/wi-fi-access-location-changes
- https://learn.microsoft.com/en-us/windows/win32/nativewifi/dot11-phy-type
- https://learn.microsoft.com/en-us/windows/win32/api/netlistmgr/nn-netlistmgr-inetwork
- https://learn.microsoft.com/en-us/dotnet/desktop/wpf/advanced/styling-for-focus-in-controls-and-focusvisualstyle
- https://learn.microsoft.com/en-us/troubleshoot/windows-client/networking/mapped-drives-not-available-from-elevated-command
- https://learn.microsoft.com/en-us/windows/security/application-security/application-control/administrator-protection/
- https://support.microsoft.com/en-us/windows/security/threat-malware-protection/smart-app-control-frequently-asked-questions
- https://techcommunity.microsoft.com/blog/networkingblog/dns-over-tls-available-to-windows-insiders/3565859
- https://www.johnlose.de/2018/08/wifi-diagnose-mit-windows-10-bordmitteln-wlan-support-verbindung/

**DNS providers and registries**
- https://rdap.db.ripe.net/ip/80.80.80.80
- https://rdap.db.ripe.net/ip/80.80.81.81
- https://rdap.arin.net/registry/ip/76.76.19.19
- https://alternate-dns.com/setup.html
- https://mullvad.net/en/help/dns-over-https-and-dns-over-tls
- https://blog.uncensoreddns.org/dns-servers/
- https://libredns.gr/
- https://freedns.zone/en/
- https://quad9.net/news/blog/doh-http-1-1-retirement/
- https://quad9.net/news/blog/quad9-service-deactivation-in-france/
- https://quad9.net/service/service-addresses-and-features/
- https://docs.controld.com/docs/free-dns
- https://cleanbrowsing.org/filters
- https://itdaily.com/blogs/network/cloudflare-opendns-belgium-dns/

**Dependencies, advisories and signing**
- https://github.com/AdguardTeam/dnsproxy/security/advisories
- https://github.com/AdguardTeam/dnsproxy/releases
- https://github.com/Shane32/QRCoder/releases
- https://github.com/Shane32/QRCoder/pull/728
- https://github.com/micjahn/ZXing.Net/releases
- https://github.com/pester/Pester/releases
- https://signpath.org/terms
- https://docs.signpath.io/artifact-configuration/reference

## Open Questions

- Does Windows 11 use a registered DoH or DoT server once `autoupgrade=yes` is set, or does it also need the per-interface `DohFlags` value? This decides how the encrypted DNS item is built. Answer it with a packet capture on a test machine.
- Would SignPath Foundation accept NetForge? Its terms exclude tools for "identifying unprotected network ports", and NetForge has a port scanner. This blocks signing, and the standard-user helper with it.
