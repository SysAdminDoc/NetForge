# ============================================================================
# CONFIGURATION
# ============================================================================
$script:AppName = "NetForge"
$script:AppVersion = "1.58.1"
function Get-SignedInUserSid {
    # The user who owns Explorer in this session. Empty when there is none (a scheduled task, for example).
    try {
        $sessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $explorer = Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe' AND SessionId=$sessionId" -ErrorAction Stop | Select-Object -First 1
        if ($null -eq $explorer) { return "" }
        $owner = Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid -ErrorAction Stop
        if ([int]$owner.ReturnValue -eq 0) { return [string]$owner.Sid }
        return ""
    } catch {
        return ""
    }
}

function Resolve-UserContext {
    param(
        [string]$ProcessSid,
        [string]$SignedInSid,
        $AdminApprovalModeType,
        [string]$SignedInAppData = ""
    )

    $found = -not [string]::IsNullOrWhiteSpace($SignedInSid)
    $separate = $found -and ($SignedInSid -ne $ProcessSid)
    # TypeOfAdminApprovalMode 2 is Administrator Protection: elevated work runs under a hidden admin account.
    $adminProtection = $separate -and ([string]$AdminApprovalModeType -eq "2")

    return [pscustomobject]@{
        ProcessSid = $ProcessSid
        SignedInSid = if ($found) { $SignedInSid } else { $ProcessSid }
        SignedInUserFound = $found
        SeparateAdminAccount = $separate
        AdminProtection = $adminProtection
        RegistryRoot = if ($separate) { "Registry::HKEY_USERS\$SignedInSid" } else { "HKCU:" }
        ConfigRoot = if ($adminProtection -and -not [string]::IsNullOrWhiteSpace($SignedInAppData)) { $SignedInAppData } else { "" }
    }
}

function Get-UserContext {
    $processSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $signedInSid = Get-SignedInUserSid
    $mode = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name TypeOfAdminApprovalMode -ErrorAction SilentlyContinue).TypeOfAdminApprovalMode
    $appData = ""
    if ($signedInSid -and $signedInSid -ne $processSid) {
        $appData = [string](Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$signedInSid\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" -Name AppData -ErrorAction SilentlyContinue).AppData
    }
    return Resolve-UserContext -ProcessSid $processSid -SignedInSid $signedInSid -AdminApprovalModeType $mode -SignedInAppData $appData
}

function Get-UserContextNotice {
    param($Context, [string]$ConfigPath)

    if ($null -eq $Context -or -not $Context.SeparateAdminAccount) { return "" }
    if ($Context.AdminProtection -and $Context.ConfigRoot) {
        return "Administrator Protection is on, so NetForge runs under a separate admin account. It's using your settings and profiles in $ConfigPath, and proxy and drive changes go to your account."
    }
    if ($Context.AdminProtection) {
        return "Administrator Protection is on, so NetForge runs under a separate admin account and couldn't find your settings folder. It's using $ConfigPath, so profiles you saved before won't show until you copy them there."
    }
    return "NetForge is running as a different account than the signed-in user. Its settings and profiles are that account's, but proxy and drive changes go to the signed-in user."
}

$script:UserContext = Get-UserContext
$script:ConfigPath = if ($script:UserContext.ConfigRoot) { Join-Path $script:UserContext.ConfigRoot "NetForge" } else { Join-Path $env:APPDATA "NetForge" }
$script:DefaultProfilesPath = Join-Path $script:ConfigPath "Profiles"
$script:ProfilesPath = $script:DefaultProfilesPath
$script:LogsPath = Join-Path $script:ConfigPath "Logs"
$script:SettingsFile = Join-Path $script:ConfigPath "settings.json"
$script:ScriptRoot = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { (Get-Location).Path }
$script:ScriptFilePath = if ($PSCommandPath) { $PSCommandPath } else { [string]$MyInvocation.MyCommand.Path }
$script:LibraryPath = Join-Path $script:ScriptRoot "lib"
# SHA256 of each bundled library; lib\dependencies.json lists the same values.
$script:BundledLibraryHashes = @{
    "QRCoder.dll" = "ebe6fe6faa6a639751eb4bf732cc1c2c625b84afe7dff30677225c45088a4ffe"
    "zxing.dll" = "643a5a3db0ae02998b507beb82dbc362a2d5593b429963db17eb78089aabb95a"
}
$script:DnsCatalogPath = Join-Path $script:ScriptRoot "dns-providers.json"
$script:DnsCatalogHashPath = "$script:DnsCatalogPath.sha256"
$script:DnsCatalogStatus = "Embedded DNS preset defaults"
$script:StringsPath = Join-Path $script:ScriptRoot "strings"
$script:DefaultLocale = "en-US"
$script:UiLocale = $script:DefaultLocale
$script:UiTheme = "GitHub Dark"
$script:CompactModeEnabled = $false
$script:StringResources = @{}
$script:DefaultStringResources = @{}
$script:LocalizationStatus = "Embedded English UI text"
$script:LocalizationMissingKeys = @()
$script:ProfileSchemaVersion = 3
$script:ProfileQrPayloadPrefix = "NETFORGE-PROFILE-V1:"
$script:ProfileQrMaxPayloadLength = 2950
$script:ProfileStoreLoadWarning = ""
$script:ContinuousPingRunning = $false
$script:ContinuousPingTimer = $null
$script:MtrRunning = $false
$script:MtrProbeRunning = $false
$script:MtrTimer = $null
$script:MtrPowerShell = $null
$script:MtrOutput = ""
$script:MtrOutputRun = 0
$script:MtrHistory = @{}
$script:MtrTarget = ""
$script:MtrCycle = 0
$script:PortScanRunning = $false
$script:FreeAddressScanRunning = $false
$script:FreeAddressSuggestion = ""
$script:FreeAddressScanDelayMs = 50
# Script text every worker started by Start-CommandWork, Start-FirewallWork or the DNS apply preview runs first.
# Tests put stand-in commands here, since a worker runspace never sees the app's own functions.
$script:WorkerPrelude = ""
$script:DnsApplyPreviewRunning = $false
$script:GatewayNeighborPing = $null
# With no range typed, the scan stops once this many addresses stay silent; each silent one costs about 3 seconds.
$script:FreeAddressStopAfterSilent = 5
$script:ReachabilityWizardRunning = $false
$script:PacketCaptureRunning = $false
$script:PacketCaptureEtlPath = ""
$script:PacketCapturePcapPath = ""
$script:PacketCaptureKeepCount = 5
$script:CachedPublicIP = $null
$script:PublicIpLookupEnabled = $true
$script:DnsBenchmarkEnabled = $true
$script:ReleaseCheckEnabled = $true
$script:RdapLookupEnabled = $true
$script:ExternalSpeedTestEnabled = $true
$script:SpeedTestEndpoint = "https://speed.cloudflare.com/__down?bytes=1048576"
$script:DiscordWebhookEnabled = $false
$script:DiscordWebhookUrl = ""
$script:DiscordWebhookLastStatus = "Discord webhook notifications are disabled."
$script:SettingsSchemaVersion = 1
$script:ProtectedSettingNames = @("DiscordWebhookUrl")
$script:PendingProtectedSettingMigrations = [ordered]@{}
$script:SecretSettingLoadWarning = ""
$script:SettingsLoadWarning = ""
$script:SpeedTestRunning = $false
$script:WifiScanRunning = $false
$script:WifiNetworks = @()
$script:WifiInterfaceName = $null
$script:WifiLocationDenied = $false
$script:DiagOutputRun = 0
$script:DiagOutputFooter = ""
$script:DohUdpFallbackChoice = $null
$script:CachedWlanInterfaceState = $null
$script:CachedWlanInterfaceStateTimestamp = [datetime]::MinValue
$script:WlanInterfaceCacheTtlSec = 60
$script:ConnectionStatusRefreshRunning = $false
$script:ConnectionStatusRefreshPending = $false
$script:MacRestartRunning = $false
$script:WorkToFinish = @()
$script:ShowAdvancedAdapters = $false
$script:EncryptedDnsHealthRunning = $false
$script:EncryptedDnsHealthRun = 0
$script:EncryptedDnsHealthJob = $null
$script:EncryptedDnsHealthTimer = $null
$script:DoqProxyProcess = $null
$script:DoqProxyStderrPath = $null
$script:LastAutoAppliedProfile = ""
$script:LastAutoApplySignature = ""
$script:LastAutoApplyAttemptKey = ""
$script:AutoApplyLastAttempt = @{}
$script:AutoApplyCooldownSec = 30
$script:AutoApplyDeferredTrigger = ""
$script:NativeTypeUnavailable = $false
# A run at or before this time is done or was missed while NetForge was closed.
$script:LastScheduledRunTime = Get-Date
$script:LastNetworkSnapshot = $null
$script:LastNetworkSnapshotPath = ""
$script:SnapshotsPath = Join-Path $script:ConfigPath "snapshots"
$script:SnapshotKeepCount = 10
$script:PendingRevertPath = Join-Path $script:ConfigPath "pending-revert.json"
$script:TimedRevertTaskName = "NetForge Timed Revert"
$script:TimedRevertSeconds = 60
$script:TimedRevertEnabled = $false
$script:TimedRevertTimer = $null
$script:TimedRevertDeadline = [datetime]::MinValue
$script:NetworkChangeRunning = $false
$script:NetworkApplyNotes = @()
$script:LastProfileLoadWarnings = @()
$script:ShownProfileLoadWarnings = ""
$script:AutoProfileTimer = $null
$script:ScheduleProfileTimer = $null
$script:NetworkChangeTimer = $null
$script:NetworkChangeSubscribed = $false
$script:AdapterListSignature = ""
$script:AdapterListLoading = $false
$script:AdapterListChecksLeft = 0
$script:CachedAdapterList = $null
$script:CachedAdapterListTimestamp = [datetime]::MinValue
$script:TrayIcon = $null
$script:TrayContextMenu = $null
$script:AppRoutingRuleGroup = "NetForge App Routing"
$script:AppRoutingPolicySettingName = "AppRoutingPolicies"
$script:RdpProcess = $null
$script:RdpRestoreSnapshot = $null
$script:RdpMonitorTimer = $null
$script:RdpLaunchTarget = ""
$script:ThemeSelectorInitializing = $false
$script:CompactModeInitializing = $false
$script:CompactOriginalMetrics = @{}
$script:AccessibilityNames = @{
    lstAdapters = "Network adapter list"
    cmbUiTheme = "Theme selector"
    chkCompactMode = "Compact mode"
    btnRefresh = "Refresh adapters"
    chkAdvancedAdapters = "Show advanced adapters"
    btnEnableAdapter = "Enable selected adapter"
    btnDisableAdapter = "Disable selected adapter"
    txtMacOverride = "MAC address override"
    btnGenerateMac = "Generate random MAC address"
    btnApplyMac = "Apply MAC address override"
    btnRevertMac = "Revert MAC address override"
    txtInterfaceMetric = "Interface metric value"
    btnApplyMetric = "Apply interface metric"
    btnAutoMetric = "Restore automatic interface metric"
    btnIPv4FirstMetric = "Prefer IPv4 binding priority"
    btnIPv6FirstMetric = "Prefer IPv6 binding priority"
    rbDHCP = "Use DHCP IP configuration"
    rbStatic = "Use static IP configuration"
    txtIPAddress = "Static IP address"
    txtSubnet = "Subnet mask"
    txtGateway = "Default gateway"
    txtPrefix = "CIDR prefix length"
    chkConfigureIPv6Address = "Configure static IPv6 address"
    txtIPv6Address = "Static IPv6 address"
    txtIPv6Prefix = "IPv6 prefix length"
    txtIPv6Gateway = "IPv6 default gateway"
    btnApplyIP = "Apply IP configuration"
    rbDnsDHCP = "Use automatic DNS"
    rbDnsPreset = "Use DNS preset"
    rbDnsCustom = "Use custom DNS"
    txtDnsSearch = "Search DNS presets"
    cmbDnsCategory = "DNS category"
    lstDnsPresets = "DNS preset list"
    chkIPv6Dns = "Also configure IPv6 DNS"
    txtDnsPrimary = "Primary DNS server"
    txtDnsSecondary = "Secondary DNS server"
    btnApplyDns = "Apply DNS configuration"
    btnRegisterDoh = "Register DNS over HTTPS"
    btnRegisterDot = "Register DNS over TLS"
    btnTestEncryptedDns = "Test encrypted DNS health"
    txtNextDnsConfigId = "NextDNS configuration ID"
    btnApplyNextDnsEndpoints = "Apply NextDNS endpoints"
    btnValidateDoqProxy = "Validate DoQ proxy"
    btnStartDoqProxy = "Start DoQ proxy"
    btnStopDoqProxy = "Stop DoQ proxy"
    btnApplyDoqLocalDns = "Apply local DoQ DNS"
    btnWifiRefresh = "Scan WiFi networks"
    lstWifiNetworks = "WiFi network list"
    txtWifiSpectrumOutput = "WiFi spectrum channel utilization"
    btnWifiConnect = "Connect WiFi network"
    btnWifiDisconnect = "Disconnect WiFi"
    btnWifiLocationSettings = "Open Windows location settings"
    lstProfiles = "Saved profile list"
    btnNewProfile = "Create new profile"
    btnDeleteProfile = "Delete selected profile"
    btnExportProfileQr = "Export selected profile QR code"
    btnImportProfileQr = "Import profile QR code"
    btnChooseProfileStore = "Choose profile storage folder"
    btnUseOneDriveProfileStore = "Use OneDrive profile storage"
    btnRevertProfileStore = "Use local profile storage"
    btnProfileStoreHealth = "Check profile storage health"
    txtProfileName = "Profile name"
    txtProfileDesc = "Profile description"
    chkProfileAutoApply = "Enable profile auto-apply"
    txtProfileMatchSsid = "Profile match SSID"
    txtProfileGatewayMac = "Profile gateway MAC"
    txtProfileMatchNetworkId = "Profile match network ID"
    txtProfilePriority = "Profile auto-apply priority"
    chkProfileMatchAll = "Require every filled match field"
    btnCaptureProfileMatch = "Capture current network match"
    chkProfileSchedule = "Enable scheduled profile apply"
    txtProfileScheduleTime = "Scheduled profile time"
    txtProfileScheduleDays = "Scheduled profile days"
    chkProfileNetworkCategory = "Set Windows network category"
    cmbProfileNetworkCategory = "Profile network category"
    chkProfileProxy = "Set system proxy"
    chkProfileProxyEnabled = "Enable system proxy"
    txtProfileProxyServer = "Profile proxy server"
    txtProfileProxyBypass = "Profile proxy bypass list"
    chkProfilePrinter = "Set default printer"
    txtProfilePrinterName = "Profile default printer name"
    chkProfileMappedDrives = "Map network drives"
    txtProfileMappedDrives = "Profile mapped drive definitions"
    chkProfileDisconnectOtherDrives = "Disconnect mapped drives that aren't in this profile"
    txtExtraAddresses = "Extra IPv4 addresses, one per line"
    txtProfileExtraAddresses = "Profile extra IPv4 addresses, one per line"
    txtFreeAddressRange = "Address range to check for a free address"
    btnFindFreeAddress = "Find a free address"
    btnUseFreeAddress = "Use the suggested free address"
    txtFreeAddressResult = "Free address check results"
    btnSaveProfile = "Save profile"
    btnProfileDiff = "Preview profile differences"
    btnApplyProfile = "Apply selected profile"
    btnFlushDns = "Flush DNS cache"
    btnReleaseIP = "Release IP address"
    btnRenewIP = "Renew IP address"
    btnRestoreNetworkState = "Restore last network state"
    cmbNetworkSnapshots = "Saved network state to restore"
    chkTimedRevert = "Undo the change after 60 seconds unless kept"
    btnKeepChanges = "Keep network changes"
    btnRevertNow = "Undo network changes now"
    chkDiagnosticsPrivacyMode = "Redact diagnostics export"
    btnExportDiagnostics = "Export diagnostics"
    btnCheckRelease = "Check latest GitHub release"
    btnRefreshAutoApply = "Refresh auto-apply inspector"
    cmbLocaleSelector = "UI language selector"
    btnSaveLocale = "Save locale setting"
    btnDnsBenchmark = "Run DNS resolver benchmark"
    btnRdapLookup = "RDAP IP ownership lookup"
    txtDnsBenchmarkOutput = "DNS benchmark results"
    btnRefreshCapabilities = "Scan host capabilities"
    txtCapabilityMatrix = "Host capability scan results"
    txtAutoApplyInspector = "Auto-apply match status"
    txtReleaseCheckOutput = "Release check results"
    txtRdpTarget = "Remote Desktop host or RDP file"
    txtRdpProfileName = "Remote Desktop profile name"
    txtRdpAdapterName = "Remote Desktop adapter name or interface index"
    btnLaunchRdpProfile = "Launch Remote Desktop with profile"
    btnRevertRdpProfile = "Revert Remote Desktop profile"
    txtRdpStatus = "Remote Desktop profile launch status"
    txtAppRoutingProgram = "Application executable path for interface guard"
    btnBrowseAppRoutingProgram = "Browse for application executable"
    btnBrowseDoqProxy = "Browse for dnsproxy.exe"
    cmbAppRoutingInterface = "Allowed app routing interface"
    btnApplyAppRouting = "Apply app interface guard"
    btnRemoveAppRouting = "Remove selected app interface guard"
    btnRefreshAppRouting = "Refresh app interface guards"
    lstAppRoutingRules = "NetForge app interface guard list"
    chkPublicIpLookup = "Enable public IP lookup"
    chkDnsBenchmarkLookup = "Enable DNS benchmark queries"
    chkReleaseCheckLookup = "Enable the release check"
    chkRdapLookup = "Enable RDAP lookups"
    btnShowPublicIP = "Show public IP"
    chkExternalSpeedTest = "Allow external speed test downloads"
    cmbSpeedTestEndpoint = "Speed test endpoint"
    btnSaveEndpointPolicy = "Save endpoint policy"
    chkDiscordWebhook = "Enable Discord profile webhook"
    txtDiscordWebhookUrl = "Discord profile webhook URL"
    btnSaveDiscordWebhook = "Save Discord profile webhook"
    txtDiagPingTarget = "Diagnostics ping target"
    btnDiagPing = "Run diagnostics ping test"
    btnContinuousPing = "Start continuous ping"
    txtLatencyHistogramSeconds = "Latency histogram duration in seconds"
    btnLatencyHistogram = "Run latency histogram"
    txtPingLog = "Ping and latency output"
    btnResetWinsock = "Reset Winsock"
    btnResetTCP = "Reset TCP IP stack"
    btnNetworkReset = "Full network reset"
    btnRestoreFirewallBackup = "Restore firewall backup"
    btnConfirmImport = "Import the profiles in the preview"
    btnCancelImport = "Cancel the profile import"
    txtPingTarget = "Network diagnostic target"
    btnPing = "Run ping"
    btnTraceroute = "Run traceroute"
    btnMtrTrace = "Start MTR trace"
    btnPortScan = "Run port scan"
    btnReachabilityWizard = "Run reachability wizard"
    btnPacketCapture = "Start packet capture"
    txtPacketCaptureKeep = "Number of packet captures to keep"
    btnOpenCaptureFolder = "Open the packet capture folder"
    btnCableDiagnostics = "Run cable diagnostics"
    btnNslookup = "Run NSLookup"
    txtRouteDestination = "Static route destination prefix"
    txtRouteNextHop = "Static route next hop"
    txtRouteMetric = "Static route metric"
    btnAddStaticRoute = "Add static route"
    btnRemoveStaticRoute = "Remove selected static route"
    btnRefreshStaticRoutes = "Refresh static routes"
    lstStaticRoutes = "Manual static route list"
    txtHostsGroupName = "Hosts group name"
    txtHostsAddress = "Hosts entry address"
    txtHostsNames = "Hosts entry hostnames"
    btnHostsAddEntry = "Add hosts entry"
    btnHostsToggleGroup = "Toggle hosts group"
    btnHostsRemoveGroup = "Remove hosts group"
    btnHostsRefresh = "Refresh hosts groups"
    btnHostsApply = "Apply hosts groups"
    lstHostsGroups = "Hosts group list"
}
$script:AccessibilityTabOrder = @(
    "lstAdapters", "cmbUiTheme", "chkCompactMode", "btnRefresh", "btnShowPublicIP", "chkAdvancedAdapters", "btnEnableAdapter", "btnDisableAdapter",
    "txtInterfaceMetric", "chkMetricIPv4", "chkMetricIPv6", "btnApplyMetric", "btnAutoMetric", "btnIPv4FirstMetric", "btnIPv6FirstMetric",
    "rbDHCP", "rbStatic", "txtIPAddress", "txtSubnet", "txtGateway", "txtPrefix", "txtExtraAddresses", "txtFreeAddressRange", "btnFindFreeAddress", "btnUseFreeAddress", "txtFreeAddressResult", "chkConfigureIPv6Address", "txtIPv6Address", "txtIPv6Prefix", "txtIPv6Gateway", "chkTimedRevert", "btnApplyIP",
    "rbDnsDHCP", "rbDnsPreset", "rbDnsCustom", "txtDnsSearch", "cmbDnsCategory", "lstDnsPresets", "btnApplyDns", "btnDnsBenchmark",
    "lstProfiles", "btnNewProfile", "btnDeleteProfile", "btnExportProfileQr", "btnImportProfileQr", "btnChooseProfileStore", "btnUseOneDriveProfileStore", "btnRevertProfileStore", "btnProfileStoreHealth",
    "txtProfileName", "chkProfileAutoApply", "txtProfileMatchSsid", "txtProfileGatewayMac", "btnCaptureProfileMatch", "txtProfileMatchNetworkId", "txtProfilePriority", "chkProfileMatchAll",
    "chkProfileSchedule", "txtProfileScheduleTime", "txtProfileScheduleDays", "chkProfileNetworkCategory", "cmbProfileNetworkCategory", "chkProfileProxy", "chkProfilePrinter", "chkProfileMappedDrives", "chkProfileDisconnectOtherDrives",
    "btnSaveProfile", "btnProfileDiff", "btnApplyProfile", "btnRefreshAutoApply",
    "btnFlushDns", "cmbNetworkSnapshots", "btnRestoreNetworkState", "chkDiagnosticsPrivacyMode", "btnExportDiagnostics", "btnCheckRelease", "cmbLocaleSelector", "btnSaveLocale", "btnRefreshCapabilities", "txtRdpTarget", "txtRdpProfileName", "txtRdpAdapterName", "btnLaunchRdpProfile", "btnRevertRdpProfile",
    "txtAppRoutingProgram", "btnBrowseAppRoutingProgram", "cmbAppRoutingInterface", "btnApplyAppRouting", "btnRemoveAppRouting", "btnRefreshAppRouting", "lstAppRoutingRules",
    "txtPingTarget", "btnPing", "btnTraceroute", "btnMtrTrace", "btnPortScan", "btnReachabilityWizard", "btnPacketCapture", "btnCableDiagnostics", "btnNslookup", "btnRdapLookup", "txtPacketCaptureKeep", "btnOpenCaptureFolder",
    "txtRouteDestination", "txtRouteNextHop", "txtRouteMetric", "btnAddStaticRoute", "btnRemoveStaticRoute", "btnRefreshStaticRoutes", "lstStaticRoutes",
    "txtHostsGroupName", "txtHostsAddress", "txtHostsNames", "btnHostsAddEntry", "btnHostsToggleGroup", "btnHostsRemoveGroup", "btnHostsRefresh", "btnHostsApply", "lstHostsGroups",
    "chkPublicIpLookup", "chkDnsBenchmarkLookup", "chkReleaseCheckLookup", "chkRdapLookup", "chkExternalSpeedTest", "cmbSpeedTestEndpoint", "btnSaveEndpointPolicy", "chkDiscordWebhook", "txtDiscordWebhookUrl", "btnSaveDiscordWebhook",
    "txtDiagPingTarget", "btnDiagPing", "btnContinuousPing", "txtLatencyHistogramSeconds", "btnLatencyHistogram"
)

function Get-UiThemeCatalog {
    return [ordered]@{
        "GitHub Dark" = [ordered]@{
            BgPrimary = "#0d1117"
            BgSecondary = "#161b22"
            BgTertiary = "#21262d"
            BgStatus = "#0f1318"
            BorderColor = "#30363d"
            AccentBlue = "#58a6ff"
            AccentGreen = "#3fb950"
            AccentOrange = "#d29922"
            AccentRed = "#f9766f"
            AccentPurple = "#a371f7"
            TextPrimary = "#f0f6fc"
            TextSecondary = "#8b949e"
            TextMuted = "#888f98"
            ButtonHover = "#30363d"
            ButtonPressed = "#282e36"
            SuccessButton = "#217f33"
            SuccessButtonHover = "#1b682a"
            DangerButtonBg = "#21262d"
            DangerButtonHover = "#26f85149"
            DangerButtonPressed = "#40f85149"
            ListItemHover = "#1f2428"
            ListItemSelected = "#261f6feb"
        }
        "Catppuccin Mocha" = [ordered]@{
            BgPrimary = "#1e1e2e"
            BgSecondary = "#181825"
            BgTertiary = "#313244"
            BgStatus = "#11111b"
            BorderColor = "#45475a"
            AccentBlue = "#89b4fa"
            AccentGreen = "#a6e3a1"
            AccentOrange = "#fab387"
            AccentRed = "#f38ba8"
            AccentPurple = "#cba6f7"
            TextPrimary = "#cdd6f4"
            TextSecondary = "#bac2de"
            TextMuted = "#9a9cac"
            ButtonHover = "#45475a"
            ButtonPressed = "#313244"
            SuccessButton = "#336643"
            SuccessButtonHover = "#2a5437"
            DangerButtonBg = "#313244"
            DangerButtonHover = "#26f38ba8"
            DangerButtonPressed = "#40f38ba8"
            ListItemHover = "#313244"
            ListItemSelected = "#2689b4fa"
        }
        "Nord" = [ordered]@{
            BgPrimary = "#2e3440"
            BgSecondary = "#3b4252"
            BgTertiary = "#434c5e"
            BgStatus = "#242933"
            BorderColor = "#4c566a"
            AccentBlue = "#93c6d4"
            AccentGreen = "#adc599"
            AccentOrange = "#ebcb8b"
            AccentRed = "#e3b9bd"
            AccentPurple = "#b48ead"
            TextPrimary = "#eceff4"
            TextSecondary = "#d8dee9"
            TextMuted = "#b7beca"
            ButtonHover = "#4c566a"
            ButtonPressed = "#3b4252"
            SuccessButton = "#4e7354"
            SuccessButtonHover = "#405e45"
            DangerButtonBg = "#3b4252"
            DangerButtonHover = "#26bf616a"
            DangerButtonPressed = "#40bf616a"
            ListItemHover = "#3b4252"
            ListItemSelected = "#2688c0d0"
        }
    }
}

function Get-HighContrastTheme {
    $hex = { param($color) "#{0:x2}{1:x2}{2:x2}" -f $color.R, $color.G, $color.B }
    $window = & $hex ([System.Windows.SystemColors]::WindowColor)
    $text = & $hex ([System.Windows.SystemColors]::WindowTextColor)
    $highlight = & $hex ([System.Windows.SystemColors]::HighlightColor)
    $hot = & $hex ([System.Windows.SystemColors]::HotTrackColor)
    $tint = "#40" + $highlight.TrimStart("#")

    return [ordered]@{
        BgPrimary = $window
        BgSecondary = $window
        BgTertiary = $window
        BgStatus = $window
        BorderColor = $text
        AccentBlue = $hot
        AccentGreen = $text
        AccentOrange = $highlight
        AccentRed = $text
        AccentPurple = $text
        TextPrimary = $text
        TextSecondary = $text
        TextMuted = $text
        ButtonHover = $tint
        ButtonPressed = $tint
        SuccessButton = $window
        SuccessButtonHover = $tint
        DangerButtonBg = $window
        DangerButtonHover = $tint
        DangerButtonPressed = $tint
        ListItemHover = $tint
        ListItemSelected = $tint
    }
}

function Get-UiThemeNames {
    return @((Get-UiThemeCatalog).Keys)
}

function Resolve-UiThemeName {
    param([string]$Name)

    $themes = Get-UiThemeCatalog
    $candidate = ([string]$Name).Trim()
    if ([string]::IsNullOrWhiteSpace($candidate)) {
        return "GitHub Dark"
    }

    foreach ($themeName in $themes.Keys) {
        if ($themeName -ieq $candidate) {
            return $themeName
        }
    }

    return "GitHub Dark"
}

function Test-ProtectedAppSettingName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    foreach ($settingName in @($script:ProtectedSettingNames)) {
        if ($settingName -ieq $Name) { return $true }
    }

    return $false
}

function Get-ProtectedAppSettingName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw "Setting name is required."
    }

    return ("{0}Protected" -f $Name)
}

function Read-TextFile {
    param([string]$Path)

    # Shared, because a sync client or editor may have the file open for writing.
    $content = New-Object System.IO.MemoryStream
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]"ReadWrite, Delete")
    try { $stream.CopyTo($content) } finally { $stream.Dispose() }

    # A file from another program can be UTF-8 or saved in this PC's own code page.
    try {
        $content.Position = 0
        return (New-Object System.IO.StreamReader($content, (New-Object System.Text.UTF8Encoding($false, $true)), $true)).ReadToEnd()
    } catch [System.Text.DecoderFallbackException] {
        return [System.Text.Encoding]::Default.GetString($content.ToArray())
    }
}

function Initialize-ProtectedDataApi {
    try {
        Add-Type -AssemblyName System.Security -ErrorAction Stop
    } catch {
        [void]$_.Exception
    }
}

function Protect-AppSettingSecret {
    param([AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrEmpty($Value)) { return "" }

    Initialize-ProtectedDataApi
    try {
        $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($Value)
        $protectedBytes = [System.Security.Cryptography.ProtectedData]::Protect(
            $plainBytes,
            $null,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        return [Convert]::ToBase64String($protectedBytes)
    } catch {
        throw "Could not protect setting secret with current-user DPAPI. $($_.Exception.Message)"
    }
}

function Unprotect-AppSettingSecret {
    param([AllowEmptyString()][string]$ProtectedValue)

    if ([string]::IsNullOrWhiteSpace($ProtectedValue)) { return "" }

    Initialize-ProtectedDataApi
    try {
        $protectedBytes = [Convert]::FromBase64String($ProtectedValue)
        $plainBytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $protectedBytes,
            $null,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        return [System.Text.Encoding]::UTF8.GetString($plainBytes)
    } catch {
        throw "Could not decrypt protected setting secret. $($_.Exception.Message)"
    }
}

function Get-AppSettingSecretValue {
    param(
        $Settings,
        [string]$Name
    )

    $result = [ordered]@{
        HasValue = $false
        Value = ""
        IsProtected = $false
        NeedsMigration = $false
        Error = ""
    }

    if ($null -eq $Settings -or [string]::IsNullOrWhiteSpace($Name)) {
        return [pscustomobject]$result
    }

    $protectedName = Get-ProtectedAppSettingName -Name $Name
    $protectedProperty = $Settings.PSObject.Properties[$protectedName]
    $plainProperty = $Settings.PSObject.Properties[$Name]

    if ($protectedProperty -and -not [string]::IsNullOrWhiteSpace([string]$protectedProperty.Value)) {
        $result.IsProtected = $true
        try {
            $plainValue = Unprotect-AppSettingSecret -ProtectedValue ([string]$protectedProperty.Value)
            if (-not [string]::IsNullOrWhiteSpace($plainValue)) {
                $result.HasValue = $true
                $result.Value = $plainValue.Trim()
            }
            return [pscustomobject]$result
        } catch {
            $result.Error = $_.Exception.Message
            if (-not $plainProperty -or [string]::IsNullOrWhiteSpace([string]$plainProperty.Value)) {
                return [pscustomobject]$result
            }
        }
    }

    if ($plainProperty -and -not [string]::IsNullOrWhiteSpace([string]$plainProperty.Value)) {
        $result.HasValue = $true
        $result.Value = ([string]$plainProperty.Value).Trim()
        $result.NeedsMigration = $true
    }

    return [pscustomobject]$result
}

function Resolve-EndpointLookupSwitches {
    param($Settings)

    # PublicIpLookupEnabled used to cover every outside lookup, so a file written before the separate
    # switches existed and that turned it off keeps all of them off.
    $offPattern = '^(0|false|no|off|disabled)$'
    $legacy = $true
    if ($null -ne $Settings -and $null -ne $Settings.PublicIpLookupEnabled) {
        $legacy = -not (([string]$Settings.PublicIpLookupEnabled).Trim() -match $offPattern)
    }

    $switches = [ordered]@{ PublicIpLookupEnabled = $legacy }
    foreach ($switchName in @('DnsBenchmarkEnabled', 'ReleaseCheckEnabled', 'RdapLookupEnabled')) {
        $rawValue = if ($null -ne $Settings) { $Settings.$switchName } else { $null }
        $switches[$switchName] = if ($null -ne $rawValue) { -not (([string]$rawValue).Trim() -match $offPattern) } else { $legacy }
    }
    return $switches
}

if (Test-Path -LiteralPath $script:SettingsFile) {
    try {
        $settings = Read-TextFile -Path $script:SettingsFile | ConvertFrom-Json
        if ($settings.ProfileStorePath) {
            $candidatePath = [Environment]::ExpandEnvironmentVariables(([string]$settings.ProfileStorePath).Trim())
            if ([System.IO.Path]::IsPathRooted($candidatePath)) {
                $fullPath = [System.IO.Path]::GetFullPath($candidatePath)
                $systemDir = [System.IO.Path]::GetFullPath($env:WinDir)
                $programDir = [System.IO.Path]::GetFullPath($env:ProgramFiles)
                if ($fullPath.StartsWith($systemDir, [System.StringComparison]::OrdinalIgnoreCase) -or
                    $fullPath.StartsWith($programDir, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $script:ProfileStoreLoadWarning = "ProfileStorePath cannot target a system directory; using local profile storage."
                } else {
                    $script:ProfilesPath = $fullPath
                }
            } else {
                $script:ProfileStoreLoadWarning = "ProfileStorePath is not rooted; using local profile storage."
            }
        }
        if ($settings.UiLocale) {
            $candidateLocale = ([string]$settings.UiLocale).Trim()
            if ($candidateLocale -match '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$') {
                $script:UiLocale = $candidateLocale
            } else {
                $script:LocalizationStatus = "Invalid UiLocale in settings.json; using en-US."
            }
        }
        if ($settings.UiTheme) {
            $script:UiTheme = Resolve-UiThemeName -Name ([string]$settings.UiTheme)
        }
        if ($null -ne $settings.CompactMode) {
            $script:CompactModeEnabled = ([string]$settings.CompactMode).Trim() -match '^(1|true|yes|on|enabled)$'
        }
        if ($null -ne $settings.TimedRevert) {
            $script:TimedRevertEnabled = ([string]$settings.TimedRevert).Trim() -match '^(1|true|yes|on|enabled)$'
        }
        $lookupSwitches = Resolve-EndpointLookupSwitches -Settings $settings
        $script:PublicIpLookupEnabled = [bool]$lookupSwitches.PublicIpLookupEnabled
        $script:DnsBenchmarkEnabled = [bool]$lookupSwitches.DnsBenchmarkEnabled
        $script:ReleaseCheckEnabled = [bool]$lookupSwitches.ReleaseCheckEnabled
        $script:RdapLookupEnabled = [bool]$lookupSwitches.RdapLookupEnabled
        if ($null -ne $settings.ExternalSpeedTestEnabled) {
            $script:ExternalSpeedTestEnabled = -not (([string]$settings.ExternalSpeedTestEnabled).Trim() -match '^(0|false|no|off|disabled)$')
        }
        if ($settings.SpeedTestEndpoint) {
            $script:SpeedTestEndpoint = [string]$settings.SpeedTestEndpoint
        }
        if (([string]$settings.PacketCaptureKeepCount) -match '^([1-9]\d?|100)$') {
            $script:PacketCaptureKeepCount = [int]$settings.PacketCaptureKeepCount
        }
        if ($null -ne $settings.DiscordWebhookEnabled) {
            $script:DiscordWebhookEnabled = -not (([string]$settings.DiscordWebhookEnabled).Trim() -match '^(0|false|no|off|disabled)$')
        }
        $discordWebhookSecret = Get-AppSettingSecretValue -Settings $settings -Name "DiscordWebhookUrl"
        if ($discordWebhookSecret.HasValue) {
            $script:DiscordWebhookUrl = [string]$discordWebhookSecret.Value
        }
        if ($discordWebhookSecret.NeedsMigration -and -not [string]::IsNullOrWhiteSpace($script:DiscordWebhookUrl)) {
            $script:PendingProtectedSettingMigrations["DiscordWebhookUrl"] = $script:DiscordWebhookUrl
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$discordWebhookSecret.Error)) {
            $script:SecretSettingLoadWarning = [string]$discordWebhookSecret.Error
        }
    } catch {
        $script:ProfileStoreLoadWarning = "Could not read settings.json; using local profile storage. $($_.Exception.Message)"
        $script:SettingsLoadWarning = "Settings file could not be read and was reset to defaults. $($_.Exception.Message)"
    }
}

# Create directories
if (-not (Test-Path $script:ConfigPath)) { New-Item -Path $script:ConfigPath -ItemType Directory -Force | Out-Null }
try {
    if (-not (Test-Path $script:ProfilesPath)) {
        New-Item -Path $script:ProfilesPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }
} catch {
    $script:ProfileStoreLoadWarning = "Saved profile store was unavailable; using local profile storage. $($_.Exception.Message)"
    $script:ProfilesPath = $script:DefaultProfilesPath
    if (-not (Test-Path $script:ProfilesPath)) {
        New-Item -Path $script:ProfilesPath -ItemType Directory -Force | Out-Null
    }
}
if (-not (Test-Path $script:LogsPath)) { New-Item -Path $script:LogsPath -ItemType Directory -Force | Out-Null }

