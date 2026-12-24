# ============================================================================
# DNS PRESET FUNCTIONS
# ============================================================================
function Test-DnsCatalogIntegrity {
    param(
        [string]$CatalogPath,
        [string]$HashPath
    )

    if (-not (Test-Path -LiteralPath $CatalogPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog file was not found."; Hash = "" }
    }
    if (-not (Test-Path -LiteralPath $HashPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog hash file was not found."; Hash = "" }
    }

    $actualHash = Get-FileSha256 -Path $CatalogPath
    $hashText = Get-Content -Raw -LiteralPath $HashPath
    $expectedHash = ""
    if ($hashText -match '(?im)^\s*([a-f0-9]{64})\s+') {
        $expectedHash = $Matches[1].ToLowerInvariant()
    }

    if ([string]::IsNullOrWhiteSpace($expectedHash)) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog hash file does not contain a SHA256 hash."; Hash = $actualHash }
    }
    if ($actualHash -ne $expectedHash) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog hash mismatch."; Hash = $actualHash }
    }

    return [pscustomobject]@{ IsValid = $true; Message = "DNS catalog hash verified."; Hash = $actualHash }
}

function ConvertFrom-DnsProviderCatalog {
    param($Catalog)

    $errors = @()
    $presets = [ordered]@{}
    $retired = @{}

    if ($null -eq $Catalog) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog is empty."; Presets = $presets; Retired = $retired }
    }
    if ([int]$Catalog.SchemaVersion -ne 1) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog schema version is not supported."; Presets = $presets; Retired = $retired }
    }

    $providers = @($Catalog.Providers)
    if ($providers.Count -eq 0) {
        return [pscustomobject]@{ IsValid = $false; Message = "DNS catalog has no providers."; Presets = $presets; Retired = $retired }
    }

    foreach ($entry in @($Catalog.Retired | Where-Object { $_ })) {
        foreach ($address in @($entry.Addresses)) {
            $parsed = $null
            if (-not [System.Net.IPAddress]::TryParse([string]$address, [ref]$parsed)) {
                $errors += "Retired provider '$($entry.Name)' has invalid address '$address'."
                continue
            }
            $retired[$parsed.ToString()] = [pscustomobject]@{ Name = [string]$entry.Name; Reason = [string]$entry.Reason }
        }
    }

    $seenNames = @{}
    $allowedCapabilities = @('default', 'dhcp', 'ipv4', 'ipv6', 'doh', 'dot', 'doq', 'encrypted-only', 'public', 'security', 'privacy', 'family', 'ad-blocking')

    foreach ($provider in $providers) {
        $name = ([string]$provider.Name).Trim()
        $category = ([string]$provider.Category).Trim()
        $description = ([string]$provider.Description).Trim()
        $capabilities = @($provider.Capabilities | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ } | Select-Object -Unique)
        $ipv4 = @($provider.IPv4 | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
        $ipv6 = @($provider.IPv6 | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
        $doh = ([string]$provider.DoH).Trim()
        $dot = ([string]$provider.DoT).Trim()
        $doq = ([string]$provider.DoQ).Trim()
        $account = ([string]$provider.Account).Trim().ToLowerInvariant()

        if ([string]::IsNullOrWhiteSpace($name)) {
            $errors += "Provider name is required."
            continue
        }
        if ($account -and @('nextdns') -notcontains $account) {
            $errors += "Provider '$name' has unknown account type '$account'."
        }
        $nameKey = $name.ToLowerInvariant()
        if ($seenNames.ContainsKey($nameKey)) {
            $errors += "Provider '$name' is duplicated."
            continue
        }
        $seenNames[$nameKey] = $true

        if ([string]::IsNullOrWhiteSpace($category)) { $errors += "Provider '$name' is missing a category." }
        if ([string]::IsNullOrWhiteSpace($description)) { $errors += "Provider '$name' is missing a description." }
        if ($capabilities.Count -eq 0) { $errors += "Provider '$name' is missing capabilities." }

        foreach ($capability in $capabilities) {
            if ($allowedCapabilities -notcontains $capability) {
                $errors += "Provider '$name' has unknown capability '$capability'."
            }
        }

        $isDhcp = ($ipv4.Count -gt 0 -and $ipv4[0] -eq "DHCP")
        if ($isDhcp) {
            if ($capabilities -notcontains 'dhcp') { $errors += "Provider '$name' uses DHCP but lacks dhcp capability." }
        } else {
            if ($ipv4.Count -eq 0 -and $ipv6.Count -eq 0) { $errors += "Provider '$name' has no DNS servers." }
            foreach ($server in $ipv4) {
                if (-not (Test-ValidIPv4Address -IP $server)) { $errors += "Provider '$name' has invalid IPv4 server '$server'." }
            }
        }

        foreach ($server in $ipv6) {
            $parsed = $null
            if (-not [System.Net.IPAddress]::TryParse($server, [ref]$parsed) -or $parsed.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
                $errors += "Provider '$name' has invalid IPv6 server '$server'."
            }
        }

        foreach ($server in @($ipv4) + @($ipv6)) {
            $parsed = $null
            if ([System.Net.IPAddress]::TryParse([string]$server, [ref]$parsed) -and $retired.ContainsKey($parsed.ToString())) {
                $errors += "Provider '$name' uses retired address '$server'."
            }
        }

        if ($capabilities -contains 'encrypted-only' -and [string]::IsNullOrWhiteSpace($doh)) {
            $errors += "Provider '$name' is encrypted-only but has no DoH template."
        }
        if (-not [string]::IsNullOrWhiteSpace($doh) -and -not (Test-DohTemplate -Template $doh)) {
            $errors += "Provider '$name' has invalid DoH template."
        }
        if (-not [string]::IsNullOrWhiteSpace($dot) -and -not (Test-DotHost -HostName $dot)) {
            $errors += "Provider '$name' has invalid DoT host."
        }
        if (-not [string]::IsNullOrWhiteSpace($doq) -and $doq -notmatch '^quic://[^\s]+$') {
            $errors += "Provider '$name' has invalid DoQ upstream."
        }

        $entry = [ordered]@{
            Primary = if ($isDhcp) { "DHCP" } elseif ($ipv4.Count -ge 1) { $ipv4[0] } else { "" }
            Secondary = if ($isDhcp) { "DHCP" } elseif ($ipv4.Count -ge 2) { $ipv4[1] } else { "" }
            PrimaryV6 = if ($ipv6.Count -ge 1) { $ipv6[0] } else { "" }
            SecondaryV6 = if ($ipv6.Count -ge 2) { $ipv6[1] } else { "" }
            DoHTemplate = $doh
            DoTHost = $dot
            DoQUpstream = $doq
            Account = $account
            Note = ([string]$provider.Note).Trim()
            Description = $description
            Category = $category
            Capabilities = @($capabilities)
        }

        $presets[$name] = $entry
    }

    if ($errors.Count -gt 0) {
        return [pscustomobject]@{ IsValid = $false; Message = ($errors -join " "); Presets = $presets; Retired = $retired }
    }

    return [pscustomobject]@{ IsValid = $true; Message = "Loaded $($presets.Count) DNS providers."; Presets = $presets; Retired = $retired }
}

function Test-DnsProviderEntry {
    param([pscustomobject]$Provider)

    $issues = @()
    $name = ([string]$Provider.Name).Trim()

    if ([string]::IsNullOrWhiteSpace($name)) {
        return @("Provider entry is missing a name.")
    }

    $ipv4 = @($Provider.IPv4 | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    $ipv6 = @($Provider.IPv6 | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    $doh = ([string]$Provider.DoH).Trim()
    $dot = ([string]$Provider.DoT).Trim()
    $doq = ([string]$Provider.DoQ).Trim()
    $capabilities = @($Provider.Capabilities | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ })

    if ($capabilities -contains 'doh' -and [string]::IsNullOrWhiteSpace($doh)) {
        $issues += "$name claims doh capability but has no DoH template."
    }
    if (-not [string]::IsNullOrWhiteSpace($doh) -and $capabilities -notcontains 'doh') {
        $issues += "$name has DoH template but missing doh capability."
    }
    if ($capabilities -contains 'dot' -and [string]::IsNullOrWhiteSpace($dot)) {
        $issues += "$name claims dot capability but has no DoT host."
    }
    if (-not [string]::IsNullOrWhiteSpace($dot) -and $capabilities -notcontains 'dot') {
        $issues += "$name has DoT host but missing dot capability."
    }
    if ($capabilities -contains 'doq' -and [string]::IsNullOrWhiteSpace($doq)) {
        $issues += "$name claims doq capability but has no DoQ upstream."
    }
    if (-not [string]::IsNullOrWhiteSpace($doq) -and $capabilities -notcontains 'doq') {
        $issues += "$name has DoQ upstream but missing doq capability."
    }
    if ($capabilities -contains 'ipv6' -and $ipv6.Count -eq 0) {
        $issues += "$name claims ipv6 capability but has no IPv6 servers."
    }
    if ($ipv6.Count -gt 0 -and $capabilities -notcontains 'ipv6') {
        $issues += "$name has IPv6 servers but missing ipv6 capability."
    }

    return $issues
}

function Test-VendoredDependencyManifest {
    param(
        [pscustomobject]$Manifest,
        [string]$LibDirectory,
        [string]$LicenseDirectory
    )

    $issues = @()
    $entries = @()

    if ($null -eq $Manifest -or $null -eq $Manifest.Dependencies) {
        return [pscustomobject]@{ Issues = @("Dependency manifest is empty or missing Dependencies array."); Entries = @() }
    }
    if ([int]$Manifest.SchemaVersion -ne 1) {
        return [pscustomobject]@{ Issues = @("Unsupported manifest schema version."); Entries = @() }
    }

    foreach ($dep in $Manifest.Dependencies) {
        $name = [string]$dep.Name
        $fileName = [string]$dep.FileName
        $expectedVersion = [string]$dep.Version
        $licenseFile = [string]$dep.LicenseFile

        $dllPath = Join-Path $LibDirectory $fileName
        $licensePath = Join-Path $LicenseDirectory $licenseFile

        $actualVersion = $null
        $dllExists = Test-Path -LiteralPath $dllPath -PathType Leaf
        $licenseExists = (-not [string]::IsNullOrWhiteSpace($licenseFile)) -and (Test-Path -LiteralPath $licensePath -PathType Leaf)

        if (-not $dllExists) {
            $issues += "$($name): DLL '$fileName' not found in lib directory."
        } else {
            try {
                $assembly = [System.Reflection.Assembly]::LoadFile((Resolve-Path -LiteralPath $dllPath).Path)
                $actualVersion = $assembly.GetName().Version.ToString()
            } catch {
                $issues += "$($name): Failed to read DLL version from '$fileName'."
            }

            if ($actualVersion -and $actualVersion -ne $expectedVersion) {
                $issues += "$($name): DLL version drift ($actualVersion != manifest $expectedVersion)."
            }
        }

        if (-not $licenseExists) {
            $issues += "$($name): License file '$licenseFile' not found."
        }

        $entries += [pscustomobject]@{
            Name = $name
            FileName = $fileName
            ExpectedVersion = $expectedVersion
            ActualVersion = $actualVersion
            License = [string]$dep.License
            SourceUrl = [string]$dep.SourceUrl
            DllExists = $dllExists
            LicenseExists = $licenseExists
            VersionMatch = ($actualVersion -eq $expectedVersion)
        }
    }

    $libFiles = @(Get-ChildItem -LiteralPath $LibDirectory -Filter '*.dll' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    $manifestFiles = @($Manifest.Dependencies | ForEach-Object { [string]$_.FileName })
    foreach ($libFile in $libFiles) {
        if ($manifestFiles -notcontains $libFile) {
            $issues += "Unknown DLL '$libFile' not listed in dependency manifest."
        }
    }

    return [pscustomobject]@{ Issues = $issues; Entries = $entries }
}

function Format-DnsCatalogFreshnessReport {
    param(
        [int]$TotalProviders,
        [string[]]$Issues,
        [string]$CatalogHash
    )

    $lines = @()
    $lines += "DNS provider catalog freshness report"
    $lines += "Providers: $TotalProviders"
    $lines += "Hash: $CatalogHash"
    $lines += ""

    if ($Issues.Count -eq 0) {
        $lines += "No capability/endpoint mismatches found."
    } else {
        $lines += "Issues ($($Issues.Count)):"
        foreach ($issue in $Issues) {
            $lines += "  - $issue"
        }
    }

    return ($lines -join "`n")
}

function Import-DnsPresetCatalog {
    param(
        [string]$CatalogPath = $script:DnsCatalogPath,
        [string]$HashPath = $script:DnsCatalogHashPath
    )

    $integrity = Test-DnsCatalogIntegrity -CatalogPath $CatalogPath -HashPath $HashPath
    if (-not $integrity.IsValid) {
        $script:DnsCatalogStatus = "$($integrity.Message) Using embedded DNS preset defaults."
        Write-OperationLog -Action "DNS catalog" -Result "Fallback" -Detail $script:DnsCatalogStatus
        return $false
    }

    try {
        $catalog = Get-Content -Raw -LiteralPath $CatalogPath -Encoding UTF8 | ConvertFrom-Json
        $conversion = ConvertFrom-DnsProviderCatalog -Catalog $catalog
        if (-not $conversion.IsValid) {
            $script:DnsCatalogStatus = "$($conversion.Message) Using embedded DNS preset defaults."
            Write-OperationLog -Action "DNS catalog" -Result "Fallback" -Detail $script:DnsCatalogStatus
            return $false
        }

        $script:DnsPresets = $conversion.Presets
        $script:RetiredDnsServers = $conversion.Retired
        $script:DnsCatalogStatus = "$($conversion.Message) Catalog hash $($integrity.Hash.Substring(0, 12))."
        Write-OperationLog -Action "DNS catalog" -Result "Loaded" -Detail $script:DnsCatalogStatus
        return $true
    } catch {
        $script:DnsCatalogStatus = "DNS catalog load failed: $($_.Exception.Message). Using embedded DNS preset defaults."
        Write-OperationLog -Action "DNS catalog" -Result "Fallback" -Detail $script:DnsCatalogStatus
        return $false
    }
}

function Initialize-DnsPresetCatalog {
    [void](Import-DnsPresetCatalog -CatalogPath $script:DnsCatalogPath -HashPath $script:DnsCatalogHashPath)
}

function Refresh-DnsPresets {
    param([string]$Filter = "", [string]$Category = "All Categories")

    $script:lstDnsPresets.Items.Clear()

    foreach ($preset in $script:DnsPresets.GetEnumerator()) {
        $name = $preset.Key
        $data = $preset.Value

        # Apply filters
        if ($Filter -and $name -notlike "*$Filter*" -and $data.Description -notlike "*$Filter*") { continue }
        if ($Category -ne "All Categories" -and $data.Category -ne $Category) { continue }

        $item = New-Object System.Windows.Controls.StackPanel
        $item.Orientation = "Vertical"
        $item.Tag = @{ Name = $name; Data = $data }

        $headerPanel = New-Object System.Windows.Controls.StackPanel
        $headerPanel.Orientation = "Horizontal"

        $nameText = New-Object System.Windows.Controls.TextBlock
        $nameText.Text = $name
        $nameText.FontSize = 13
        $nameText.FontWeight = "Medium"
        $nameText.Foreground = $window.Resources["TextPrimaryBrush"]

        $categoryThemeKey = switch ($data.Category) {
            "Public"      { "AccentBlue" }
            "Security"    { "AccentRed" }
            "Privacy"     { "AccentBlue" }
            "Family"      { "AccentGreen" }
            "Ad-Blocking" { "AccentOrange" }
            default       { "TextMuted" }
        }
        $headerPanel.Children.Add($nameText) | Out-Null
        $headerPanel.Children.Add((Get-WifiBadgeElement -Text $data.Category -ThemeKey $categoryThemeKey)) | Out-Null

        $descText = New-Object System.Windows.Controls.TextBlock
        $capabilityText = if ($data.Capabilities -and $data.Capabilities.Count -gt 0) { " [$($data.Capabilities -join ', ')]" } else { "" }
        $descText.Text = "$($data.Description)$capabilityText"
        $descText.FontSize = 11
        $descText.Foreground = $window.Resources["TextSecondaryBrush"]
        $descText.Margin = "0,4,0,0"

        $dnsText = New-Object System.Windows.Controls.TextBlock
        if ($data.Primary -eq "DHCP") {
            $dnsText.Text = "Automatic"
        } else {
            $secondary = if ($data.Secondary) { ", $($data.Secondary)" } else { "" }
            $dnsText.Text = "$($data.Primary)$secondary"
        }
        $dnsText.FontSize = 11
        $dnsText.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
        $dnsText.Foreground = $window.Resources["AccentBlueBrush"]
        $dnsText.Margin = "0,4,0,0"

        $item.Children.Add($headerPanel) | Out-Null
        $item.Children.Add($descText) | Out-Null
        $item.Children.Add($dnsText) | Out-Null

        $script:lstDnsPresets.Items.Add($item) | Out-Null
    }

    if ($script:lstDnsPresets.Items.Count -eq 0) {
        $emptyItem = New-Object System.Windows.Controls.TextBlock
        $emptyItem.Text = "No DNS presets match the current filter."
        $emptyItem.FontSize = 12
        $emptyItem.Foreground = $window.Resources["TextMutedBrush"]
        $emptyItem.Margin = "8,12"
        $emptyItem.TextWrapping = "Wrap"
        $script:lstDnsPresets.Items.Add($emptyItem) | Out-Null
    }

    if ($script:TrayIcon) {
        Update-TrayMenu
    }
    if ($script:CompactModeEnabled) {
        Apply-CompactMode -Enabled $true
    }
}

function Update-SelectedDnsDisplay {
    $selected = $script:lstDnsPresets.SelectedItem
    if ($null -eq $selected) {
        $script:pnlSelectedDns.Visibility = "Collapsed"
        Show-DohConfiguration
        Show-DotConfiguration
        return
    }

    $presetData = $selected.Tag
    $script:pnlSelectedDns.Visibility = "Visible"
    $script:txtSelectedDnsName.Text = $presetData.Name
    $script:txtSelectedDnsDesc.Text = $presetData.Data.Description
    # Regional outages and account steps from the catalog's optional Note field.
    $note = ([string]$presetData.Data.Note).Trim()
    $script:txtSelectedDnsNote.Text = $note
    $script:txtSelectedDnsNote.Visibility = if ($note) { "Visible" } else { "Collapsed" }

    if ($presetData.Data.Primary -eq "DHCP") {
        $script:txtSelectedDnsPrimary.Text = "Automatic"
        $script:txtSelectedDnsSecondary.Text = "Automatic"
    } else {
        $script:txtSelectedDnsPrimary.Text = $presetData.Data.Primary
        $script:txtSelectedDnsSecondary.Text = if ($presetData.Data.Secondary) { $presetData.Data.Secondary } else { "Not set" }
    }

    if (@($presetData.Data.Capabilities) -contains "encrypted-only") {
        if ($null -eq $script:DohUdpFallbackChoice) { $script:DohUdpFallbackChoice = [bool]$script:chkDohUdpFallback.IsChecked }
        $script:chkDohUdpFallback.IsChecked = $false
    } elseif ($null -ne $script:DohUdpFallbackChoice) {
        $script:chkDohUdpFallback.IsChecked = $script:DohUdpFallbackChoice
        $script:DohUdpFallbackChoice = $null
    }

    # Auto-fill custom fields
    if ($presetData.Data.Primary -ne "DHCP") {
        $script:txtDnsPrimary.Text = $presetData.Data.Primary
        $script:txtDnsSecondary.Text = if ($presetData.Data.Secondary) { $presetData.Data.Secondary } else { "" }
    }

    Show-DohConfiguration
    Show-DotConfiguration
}

function Test-DohTemplate {
    param([string]$Template)

    if ([string]::IsNullOrWhiteSpace($Template)) { return $false }

    $uri = $null
    if (-not [System.Uri]::TryCreate($Template, [System.UriKind]::Absolute, [ref]$uri)) { return $false }
    return ($uri.Scheme -eq "https")
}

function ConvertTo-DotHostValue {
    param([string]$HostName)

    if ([string]::IsNullOrWhiteSpace($HostName)) { return "" }

    $value = $HostName.Trim()
    $hostPart = ""
    $hostOutput = ""
    $portText = ""

    if ($value -match '^\[(?<host>[0-9A-Fa-f:]+)\](?::(?<port>\d+))?$') {
        $hostPart = $Matches.host
        $hostOutput = "[$hostPart]"
        $portText = $Matches.port
    } elseif ($value -match '^(?<host>[^:\s]+)(?::(?<port>\d+))?$') {
        $hostPart = $Matches.host
        $hostOutput = $hostPart
        $portText = $Matches.port
    } else {
        return ""
    }

    $ipAddress = $null
    $isIpAddress = [System.Net.IPAddress]::TryParse($hostPart, [ref]$ipAddress)
    $isDnsName = $hostPart -match '^(?=.{1,253}$)([A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)*[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$'
    if (-not $isIpAddress -and -not $isDnsName) { return "" }

    if ([string]::IsNullOrWhiteSpace($portText)) {
        $portText = "853"
    }

    $port = 0
    if (-not [int]::TryParse($portText, [ref]$port)) { return "" }
    if ($port -lt 1 -or $port -gt 65535) { return "" }

    return "$hostOutput`:$port"
}

function Test-DotHost {
    param([string]$HostName)

    return (-not [string]::IsNullOrWhiteSpace((ConvertTo-DotHostValue -HostName $HostName)))
}

function New-DnsQueryMessage {
    param([string]$QueryName = "example.com")

    $bytes = New-Object 'System.Collections.Generic.List[byte]'

    function Add-UInt16BytePair {
        param([int]$Value)
        $bytes.Add([byte](($Value -shr 8) -band 0xff))
        $bytes.Add([byte]($Value -band 0xff))
    }

    Add-UInt16BytePair 0x4e46
    Add-UInt16BytePair 0x0100
    Add-UInt16BytePair 1
    Add-UInt16BytePair 0
    Add-UInt16BytePair 0
    Add-UInt16BytePair 0

    foreach ($label in $QueryName.Trim(".").Split(".")) {
        if ([string]::IsNullOrWhiteSpace($label) -or $label.Length -gt 63) {
            throw "Invalid DNS query label '$label'."
        }

        $labelBytes = [System.Text.Encoding]::ASCII.GetBytes($label)
        $bytes.Add([byte]$labelBytes.Length)
        foreach ($labelByte in $labelBytes) {
            $bytes.Add($labelByte)
        }
    }

    $bytes.Add([byte]0)
    Add-UInt16BytePair 1
    Add-UInt16BytePair 1

    return $bytes.ToArray()
}

function Invoke-DnsUdpProbe {
    param(
        [string]$Server,
        [int]$Port = 53,
        [int]$TimeoutMs = 900,
        [string]$QueryName = "example.com"
    )

    if (-not (Test-ValidIP -IP $Server)) {
        return [pscustomobject]@{
            Server = $Server
            Port = $Port
            Success = $false
            LatencyMs = $null
            Message = "Not an IP address"
        }
    }
    if ($Port -lt 1 -or $Port -gt 65535) {
        return [pscustomobject]@{
            Server = $Server
            Port = $Port
            Success = $false
            LatencyMs = $null
            Message = "Invalid port"
        }
    }

    $client = $null
    try {
        $ipAddress = [System.Net.IPAddress]::Parse($Server)
        $client = New-Object System.Net.Sockets.UdpClient($ipAddress.AddressFamily)
        $client.Client.SendTimeout = $TimeoutMs
        $client.Client.ReceiveTimeout = $TimeoutMs

        $endpoint = New-Object System.Net.IPEndPoint($ipAddress, $Port)
        $query = New-DnsQueryMessage -QueryName $QueryName
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        $client.Connect($endpoint)
        [void]$client.Send($query, $query.Length)

        $anyAddress = if ($ipAddress.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
            [System.Net.IPAddress]::IPv6Any
        } else {
            [System.Net.IPAddress]::Any
        }
        $remoteEndpoint = New-Object System.Net.IPEndPoint($anyAddress, 0)
        $response = $client.Receive([ref]$remoteEndpoint)
        $stopwatch.Stop()

        if ($response.Length -lt 12) {
            throw "short DNS response ($($response.Length) bytes)"
        }

        return [pscustomobject]@{
            Server = $Server
            Port = $Port
            Success = $true
            LatencyMs = [int][Math]::Max(1, [Math]::Round($stopwatch.Elapsed.TotalMilliseconds))
            Message = "UDP response $($response.Length) bytes"
        }
    } catch {
        return [pscustomobject]@{
            Server = $Server
            Port = $Port
            Success = $false
            LatencyMs = $null
            Message = $_.Exception.Message
        }
    } finally {
        if ($client) { $client.Close() }
    }
}

function Get-AdapterDnsServerSummary {
    param($Adapter)

    if ($null -eq $Adapter) { return @() }

    try {
        $rows = @(Get-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue)
        return @(
            $rows |
                ForEach-Object { $_.ServerAddresses } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                Select-Object -Unique
        )
    } catch {
        return @()
    }
}

function Get-DnsResolverLatencyRows {
    param(
        [string[]]$Servers,
        [int]$TimeoutMs = 900
    )

    $rows = @()
    foreach ($server in @($Servers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)) {
        $probe = Invoke-DnsUdpProbe -Server $server -Port 53 -TimeoutMs $TimeoutMs
        $rows += [pscustomobject]@{
            Resolver = $server
            Protocol = "UDP/53"
            Success = [bool]$probe.Success
            LatencyMs = $probe.LatencyMs
            Message = $probe.Message
        }
    }
    return $rows
}

function Format-DnsLatencyRows {
    param([object[]]$Rows)

    if ($null -eq $Rows -or $Rows.Count -eq 0) {
        return @("Resolver latency (UDP/53): no static resolver target.")
    }

    $lines = @("Resolver latency (UDP/53):")
    foreach ($row in $Rows) {
        $state = if ($row.Success) { "OK" } else { "FAIL" }
        $latency = if ($null -ne $row.LatencyMs) { "$($row.LatencyMs) ms" } else { "--" }
        $lines += "  $($row.Resolver) | $state | $latency | $($row.Message)"
    }
    return $lines
}

function Get-DnsConfigLeakResult {
    param(
        [string[]]$AdapterServers,
        [string[]]$TargetServers,
        [string]$LocalProxyAddress = ""
    )

    $configured = @($AdapterServers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $targetList = @($TargetServers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if (-not [string]::IsNullOrWhiteSpace($LocalProxyAddress)) {
        $targetList += $LocalProxyAddress
    }
    $targets = @($targetList | Select-Object -Unique)

    if ($configured.Count -eq 0) {
        return [pscustomobject]@{
            Success = $null
            Message = "Adapter DNS is automatic or unavailable."
        }
    }
    if ($targets.Count -eq 0) {
        return [pscustomobject]@{
            Success = $false
            Message = "No selected resolver target to compare with current adapter DNS: $($configured -join ', ')"
        }
    }

    $unexpected = @($configured | Where-Object { $targets -notcontains $_ })
    if ($unexpected.Count -gt 0) {
        return [pscustomobject]@{
            Success = $false
            Message = "Adapter currently uses non-target resolver(s): $($unexpected -join ', ')"
        }
    }

    return [pscustomobject]@{
        Success = $true
        Message = "Adapter DNS matches the selected/local resolver target."
    }
}

function Format-DnsHealthResultLines {
    param([object[]]$Results)

    if ($null -eq $Results -or $Results.Count -eq 0) {
        return @("No DNS health results returned.")
    }

    $lines = @()
    $currentSection = ""
    foreach ($result in @($Results | Sort-Object Sort, Section, Name)) {
        if ($result.Section -ne $currentSection) {
            if ($lines.Count -gt 0) { $lines += "" }
            $lines += "$($result.Section):"
            $currentSection = $result.Section
        }

        $state = if ($null -eq $result.Success) {
            "INFO"
        } elseif ($result.Success) {
            "OK"
        } else {
            "FAIL"
        }
        $latency = if ($null -ne $result.LatencyMs) { " [$($result.LatencyMs) ms]" } else { "" }
        $lines += "  $state $($result.Name): $($result.Message)$latency"
    }

    return $lines
}

function Update-DnsHealthOutput {
    param(
        [string[]]$Lines,
        [string]$Header = "Encrypted DNS health",
        [int]$Run = -1
    )

    $body = if ($Lines.Count -gt 0) { $Lines -join "`n" } else { "No DNS health output." }
    if ($script:txtEncryptedDnsHealthStatus) {
        $script:txtEncryptedDnsHealthStatus.Text = $body
    }
    # A test passes the number it started with, and leaves the box alone if something newer is in it.
    if ($Run -lt 0 -or $Run -eq $script:DiagOutputRun) {
        Set-DiagOutput "$Header`n$('=' * $Header.Length)`n$body"
    }
    Write-OperationLog -Action $Header -Result "Updated" -Detail (($Lines | Select-Object -First 6) -join " | ")
}

function Get-DnsApplyPreviewPlan {
    # The quick part of the DNS apply preview. The resolver latency check runs in a worker.
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    $adapterDns = Get-AdapterDnsServerSummary -Adapter $Adapter
    $adapterText = if ($adapterDns.Count -gt 0) { $adapterDns -join ", " } else { "Automatic or unavailable" }
    $lines = @("Configured adapter DNS: $adapterText")

    if ($Target.UseAutomatic) {
        $lines += "Target DNS: Automatic from DHCP"
        $lines += "Resolver latency (UDP/53): no static resolver target."
        return [pscustomobject]@{ Lines = $lines; Servers = @() }
    }

    $targetServers = @($Target.Servers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $lines += "Target resolver(s): $($targetServers -join ', ')"
    $leftoverIPv6 = @(Get-LeftoverIPv6DnsList -Adapter $Adapter -Servers $targetServers)
    if ($leftoverIPv6.Count -gt 0) {
        $lines += "These IPv6 DNS servers will be removed: $($leftoverIPv6 -join ', ')"
    }

    $leak = Get-DnsConfigLeakResult -AdapterServers $adapterDns -TargetServers $targetServers
    $leakState = if ($null -eq $leak.Success) { "INFO" } elseif ($leak.Success) { "OK" } else { "WARN" }
    $lines += "Config leak guard: $leakState - $($leak.Message)"
    return [pscustomobject]@{ Lines = $lines; Servers = $targetServers }
}

function Add-DnsApplyLatencyLines {
    param([string[]]$Lines, $LatencyRows)

    $rows = @($LatencyRows | Where-Object { $null -ne $_ })
    $result = @($Lines)
    $result += Format-DnsLatencyRows -Rows $rows
    $reachable = @($rows | Where-Object { $_.Success }).Count
    $result += "UDP fallback state: $reachable of $($rows.Count) target resolver(s) answered UDP/53."
    return $result
}

function Get-SelectedDnsPresetData {
    $selected = $script:lstDnsPresets.SelectedItem
    if (-not $selected) { return $null }
    $resolved = Resolve-AccountDnsPreset -PresetData $selected.Tag.Data -AccountId (Get-NextDnsConfigIdText)
    if ($null -eq $resolved) { return $selected.Tag.Data }
    return $resolved
}

function Get-DohConfigurationTarget {
    $servers = @()
    $template = $script:txtDohTemplate.Text.Trim()
    $source = "Custom DNS"

    if ($script:rbDnsPreset.IsChecked) {
        $selected = $script:lstDnsPresets.SelectedItem
        if ($selected) {
            $preset = Get-SelectedDnsPresetData
            $source = $selected.Tag.Name
            if ($preset.Primary -and $preset.Primary -ne "DHCP") { $servers += $preset.Primary }
            if ($preset.Secondary -and $preset.Secondary -ne "DHCP") { $servers += $preset.Secondary }
            if ($script:chkIPv6Dns.IsChecked) {
                if ($preset.PrimaryV6) { $servers += $preset.PrimaryV6 }
                if ($preset.SecondaryV6) { $servers += $preset.SecondaryV6 }
            }
            if ([string]::IsNullOrWhiteSpace($template) -and $preset.DoHTemplate) {
                $template = $preset.DoHTemplate
            }
        }
    } elseif ($script:rbDnsCustom.IsChecked) {
        $primary = $script:txtDnsPrimary.Text.Trim()
        $secondary = $script:txtDnsSecondary.Text.Trim()
        if (Test-ValidIP $primary) { $servers += $primary }
        if (Test-ValidIP $secondary) { $servers += $secondary }
    }

    $servers = @($servers | Where-Object { $_ } | Select-Object -Unique)
    return [pscustomobject]@{
        Source = $source
        Servers = $servers
        Template = $template
    }
}

function Get-DotConfigurationTarget {
    $baseTarget = Get-DohConfigurationTarget
    $dotHost = if ($script:txtDotHost) { $script:txtDotHost.Text.Trim() } else { "" }

    if ($script:rbDnsPreset.IsChecked) {
        $selected = $script:lstDnsPresets.SelectedItem
        if ($selected) {
            $preset = Get-SelectedDnsPresetData
            if ([string]::IsNullOrWhiteSpace($dotHost) -and $preset.DoTHost) {
                $dotHost = $preset.DoTHost
            }
        }
    }

    return [pscustomobject]@{
        Source = $baseTarget.Source
        Servers = $baseTarget.Servers
        RawDoTHost = $dotHost
        DoTHost = ConvertTo-DotHostValue -HostName $dotHost
    }
}

function Show-DohConfiguration {
    if (-not $script:txtDohServers -or -not $script:txtDohTemplate) { return }

    $target = Get-DohConfigurationTarget
    if ($script:rbDnsPreset.IsChecked) {
        $selected = $script:lstDnsPresets.SelectedItem
        if ($selected) {
            if ((Get-SelectedDnsPresetData).DoHTemplate) {
                $script:txtDohTemplate.Text = (Get-SelectedDnsPresetData).DoHTemplate
            } else {
                $script:txtDohTemplate.Text = ""
            }
            $target = Get-DohConfigurationTarget
        }
    }

    if ($target.Servers.Count -gt 0) {
        $script:txtDohServers.Text = "$($target.Source): $($target.Servers -join ', ')"
    } else {
        $script:txtDohServers.Text = "Select a DNS preset or enter custom DNS servers."
    }
}

function Show-DotConfiguration {
    if (-not $script:txtDotHost -or -not $script:txtDotStatus) { return }

    $target = Get-DotConfigurationTarget
    if ($script:rbDnsPreset.IsChecked) {
        $selected = $script:lstDnsPresets.SelectedItem
        if ($selected) {
            if ((Get-SelectedDnsPresetData).DoTHost) {
                $script:txtDotHost.Text = (Get-SelectedDnsPresetData).DoTHost
            } else {
                $script:txtDotHost.Text = ""
            }
            $target = Get-DotConfigurationTarget
        }
    }

    if ($target.Servers.Count -eq 0) {
        $script:txtDotStatus.Text = "Select a DNS preset or enter custom DNS servers."
    } elseif ([string]::IsNullOrWhiteSpace($target.DoTHost)) {
        $script:txtDotStatus.Text = "Enter a DoT host such as dns.google:853."
    } else {
        $script:txtDotStatus.Text = "Ready: $($target.DoTHost)"
    }
}

function Get-EncryptedDnsPolicy {
    # "Configure encrypted name resolution" (DnsClient.admx): DoHPolicy 1 prohibits encryption,
    # DohPolicySetting/DotPolicySetting 1 blocks that protocol.
    $values = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -ErrorAction SilentlyContinue
    $policy = [ordered]@{ DoHPolicy = $null; DohPolicySetting = $null; DotPolicySetting = $null }
    foreach ($name in @($policy.Keys)) {
        if ($values -and $null -ne $values.$name) { $policy[$name] = [int]$values.$name }
    }
    return [pscustomobject]$policy
}

function Get-DotGlobalEnabled {
    # The DoT switch that `netsh dns add global dot=yes` sets. Read the value instead of netsh's localized text.
    $values = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters" -ErrorAction SilentlyContinue
    if ($values -and $null -ne $values.EnableDot) { return ([int]$values.EnableDot -ne 0) }

    # No value means the resolver default, which is on wherever `show global` lists a DoT line.
    $lines = @(netsh dns show global 2>$null | Where-Object { $_ -match '\S\s*:\s*\S' })
    return ($LASTEXITCODE -eq 0 -and $lines.Count -ge 2)
}

function Get-EncryptedDnsInterfaceFlags {
    param(
        [string]$InterfaceGuid,
        [ValidateSet("DoH", "DoT")][string]$Protocol = "DoH",
        [string[]]$Servers = @()
    )

    $flags = @{}
    if ([string]::IsNullOrWhiteSpace($InterfaceGuid)) { return $flags }

    $guid = "{" + $InterfaceGuid.Trim().Trim("{}") + "}"
    $base = "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$guid"
    $prefix = if ($Protocol -eq "DoT") { "Dot" } else { "Doh" }
    $flagName = "${prefix}Flags"

    foreach ($server in @($Servers | Where-Object { $_ })) {
        $family = if ($server -match ':') { "${prefix}6" } else { $prefix }
        foreach ($settings in @("${prefix}InterfaceSettings", "${prefix}ProfileSettings")) {
            $item = Get-ItemProperty -LiteralPath "$base\$settings\$family\$server" -ErrorAction SilentlyContinue
            if ($item -and $null -ne $item.$flagName) {
                $flags[$server.Trim().ToLowerInvariant()] = [long]$item.$flagName
                break
            }
        }
    }
    return $flags
}

function Get-EncryptedDnsEntries {
    param(
        [ValidateSet("DoH", "DoT")][string]$Protocol = "DoH",
        [string[]]$Servers = @(),
        [string]$Expected = ""
    )

    if ($Protocol -eq "DoH") {
        if (-not (Get-Command -Name Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) { return @() }
        return @(foreach ($server in @($Servers | Where-Object { $_ })) {
            Get-DnsClientDohServerAddress -ServerAddress $server -ErrorAction SilentlyContinue | Select-Object -First 1
        })
    }

    $expectedHost = ([string]$Expected -replace ':\d+$', '').Trim()
    return @(foreach ($server in @($Servers | Where-Object { $_ })) {
        $item = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters\DohWellKnownServers\$server" -ErrorAction SilentlyContinue
        $dotHost = if ($item -and $item.DotHost) { [string]$item.DotHost } else { "" }
        if (-not $dotHost -and $expectedHost) {
            # The host name is data, not localized text, so finding it in the output is safe in any display language.
            $text = netsh dns show encryption "server=$server" 2>$null | Out-String
            if ($LASTEXITCODE -eq 0 -and $text.IndexOf($expectedHost, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $dotHost = $expectedHost
            }
        }
        if ($dotHost) { [pscustomobject]@{ ServerAddress = $server; DotHost = $dotHost; AutoUpgrade = $null } }
    })
}

function Get-EncryptedDnsServerState {
    param(
        [ValidateSet("DoH", "DoT")][string]$Protocol = "DoH",
        [string[]]$Servers = @(),
        [string]$Expected = "",
        [object[]]$Entries = @(),
        [string[]]$AdapterServers = @(),
        [hashtable]$InterfaceFlags = @{},
        $Policy = $null,
        [bool]$GlobalDot = $true
    )

    $blocked = $false
    if ($Policy) {
        $settingName = if ($Protocol -eq "DoT") { "DotPolicySetting" } else { "DohPolicySetting" }
        $blocked = ([string]$Policy.DoHPolicy -eq "1") -or ([string]$Policy.$settingName -eq "1")
    }

    $normalize = { param($value) ([string]$value).Trim().ToLowerInvariant() }
    $hostOnly = { param($value) (([string]$value).Trim() -replace ':\d+$', '').ToLowerInvariant() }
    $adapterSet = @($AdapterServers | Where-Object { $_ } | ForEach-Object { & $normalize $_ })

    return @(foreach ($server in @($Servers | Where-Object { $_ })) {
        $key = & $normalize $server
        $entry = @($Entries | Where-Object { $_ -and (& $normalize $_.ServerAddress) -eq $key }) | Select-Object -First 1

        $registered = $false
        if ($entry) {
            if ($Protocol -eq "DoT") {
                $actual = & $hostOnly $entry.DotHost
                $registered = [bool]$actual -and ([string]::IsNullOrWhiteSpace($Expected) -or $actual -eq (& $hostOnly $Expected))
            } else {
                $actual = & $normalize $entry.DohTemplate
                $registered = [bool]$actual -and ([string]::IsNullOrWhiteSpace($Expected) -or $actual -eq (& $normalize $Expected))
            }
        }

        $state = "NotRegistered"
        if ($blocked) {
            $state = "BlockedByPolicy"
        } elseif ($registered) {
            $state = "Registered"
            if ($adapterSet -contains $key -and ($Protocol -eq "DoH" -or $GlobalDot)) {
                # DohFlags/DotFlags bits 0x1 (auto template) and 0x2 (explicit template) turn encryption on for
                # this adapter. Without a per-adapter value, the server's own auto-upgrade setting decides.
                $inUse = if ($InterfaceFlags.ContainsKey($key)) {
                    (([long]$InterfaceFlags[$key]) -band 0x3) -ne 0
                } else {
                    $entry.AutoUpgrade -eq $true
                }
                if ($inUse) { $state = "InUse" }
            }
        }

        [pscustomobject]@{ Server = $server; Protocol = $Protocol; Registered = $registered; State = $state }
    })
}

function Format-EncryptedDnsServerState {
    param([object[]]$Rows = @())

    $labels = @{
        NotRegistered = Get-UiString -Key "dnsState.notRegistered" -DefaultValue "Not registered"
        Registered = Get-UiString -Key "dnsState.registered" -DefaultValue "Registered"
        InUse = Get-UiString -Key "dnsState.inUse" -DefaultValue "In use"
        BlockedByPolicy = Get-UiString -Key "dnsState.blockedByPolicy" -DefaultValue "Blocked by policy"
    }
    return (@($Rows | Where-Object { $_ } | ForEach-Object { "$($_.Server) ($($labels[$_.State]))" }) -join ", ")
}

function Read-EncryptedDnsServerState {
    param(
        [ValidateSet("DoH", "DoT")][string]$Protocol = "DoH",
        [string[]]$Servers = @(),
        [string]$Expected = "",
        $Adapter = (Get-SelectedAdapter)
    )

    $guid = if ($Adapter) { [string]$Adapter.InterfaceGuid } else { "" }
    return Get-EncryptedDnsServerState -Protocol $Protocol -Servers $Servers -Expected $Expected `
        -Entries (Get-EncryptedDnsEntries -Protocol $Protocol -Servers $Servers -Expected $Expected) `
        -AdapterServers @(Get-AdapterDnsServerSummary -Adapter $Adapter) `
        -InterfaceFlags (Get-EncryptedDnsInterfaceFlags -InterfaceGuid $guid -Protocol $Protocol -Servers $Servers) `
        -Policy (Get-EncryptedDnsPolicy) `
        -GlobalDot $(if ($Protocol -eq "DoT") { Get-DotGlobalEnabled } else { $true })
}

function Register-DohEncryption {
    $target = Get-DohConfigurationTarget
    if ($target.Servers.Count -eq 0) {
        Show-MessageBox -Message "Select a DNS preset or enter valid custom DNS servers before registering DoH." -Title "No DNS Servers" -Icon Warning
        return
    }

    if (-not (Test-DohTemplate -Template $target.Template)) {
        Show-MessageBox -Message "Enter a valid HTTPS DoH template URL." -Title "Invalid DoH Template" -Icon Error
        return
    }

    $autoUpgrade = if ($script:chkDohAutoUpgrade.IsChecked) { "yes" } else { "no" }
    $udpFallback = if ($script:chkDohUdpFallback.IsChecked) { "yes" } else { "no" }
    $failures = @()

    Update-Status "Registering DoH encryption for $($target.Servers.Count) DNS server(s)..."
    $adapter = Get-SelectedAdapter

    foreach ($server in $target.Servers) {
        foreach ($verb in @("add", "set")) {
            $output = netsh dns $verb encryption "server=$server" "dohtemplate=$($target.Template)" "autoupgrade=$autoUpgrade" "udpfallback=$udpFallback" 2>&1 | Out-String
            # Success is what Windows now holds for the server, never netsh's localized message text.
            $row = @(Read-EncryptedDnsServerState -Protocol DoH -Servers @($server) -Expected $target.Template -Adapter $adapter)[0]
            if ($row.Registered) { break }
        }
        if (-not $row.Registered) { $failures += "$server`: $($output.Trim())" }
    }

    $rows = @(Read-EncryptedDnsServerState -Protocol DoH -Servers $target.Servers -Expected $target.Template -Adapter $adapter)
    $script:txtDohStatus.Text = Format-EncryptedDnsServerState -Rows $rows
    if ($failures.Count -gt 0) {
        $message = $failures -join "`n"
        Update-Status "DoH registration failed for $($failures.Count) server(s)" -Type Error
        Show-MessageBox -Message $message -Title "DoH Registration Failed" -Icon Error
    } else {
        Update-Status "DoH encryption registered for $($target.Servers.Count) DNS server(s)" -Type Success
    }
}

function Register-DotEncryption {
    $target = Get-DotConfigurationTarget
    if ($target.Servers.Count -eq 0) {
        Show-MessageBox -Message "Select a DNS preset or enter valid custom DNS servers before registering DoT." -Title "No DNS Servers" -Icon Warning
        return
    }

    if (-not (Test-DotHost -HostName $target.RawDoTHost)) {
        Show-MessageBox -Message "Enter a valid DoT hostname with optional port, such as dns.google:853." -Title "Invalid DoT Host" -Icon Error
        return
    }

    $autoUpgrade = if ($script:chkDohAutoUpgrade.IsChecked) { "yes" } else { "no" }
    $udpFallback = if ($script:chkDohUdpFallback.IsChecked) { "yes" } else { "no" }
    $failures = @()

    Update-Status "Registering DoT encryption for $($target.Servers.Count) DNS server(s)..."
    $adapter = Get-SelectedAdapter

    # Windows ignores DoT definitions until DoT is switched on globally.
    if (-not (Get-DotGlobalEnabled)) {
        $null = netsh dns add global dot=yes 2>&1
    }

    foreach ($server in $target.Servers) {
        foreach ($verb in @("add", "set")) {
            $output = netsh dns $verb encryption "server=$server" "dothost=$($target.DoTHost)" "autoupgrade=$autoUpgrade" "udpfallback=$udpFallback" 2>&1 | Out-String
            $row = @(Read-EncryptedDnsServerState -Protocol DoT -Servers @($server) -Expected $target.DoTHost -Adapter $adapter)[0]
            if ($row.Registered) { break }
        }
        if (-not $row.Registered) { $failures += "$server`: $($output.Trim())" }
    }

    $rows = @(Read-EncryptedDnsServerState -Protocol DoT -Servers $target.Servers -Expected $target.DoTHost -Adapter $adapter)
    $status = Format-EncryptedDnsServerState -Rows $rows
    if (-not (Get-DotGlobalEnabled)) {
        $dotOff = Get-UiString -Key "message.dotGlobalOff" -DefaultValue "DNS over TLS is still off in Windows, so these servers won't be encrypted yet."
        $status = "$status $dotOff"
    }
    $script:txtDotStatus.Text = $status
    if ($failures.Count -gt 0) {
        $message = $failures -join "`n"
        Update-Status "DoT registration failed for $($failures.Count) server(s)" -Type Error
        Show-MessageBox -Message $message -Title "DoT Registration Failed" -Icon Error
    } else {
        Update-Status "DoT encryption registered for $($target.Servers.Count) DNS server(s)" -Type Success
    }
}

function Invoke-EncryptedDnsHealthTest {
    if ($script:EncryptedDnsHealthRunning) { return }

    $adapter = Get-SelectedAdapter
    $dohTarget = Get-DohConfigurationTarget
    $dotTarget = Get-DotConfigurationTarget
    $applyTarget = Get-DNSApplyTarget
    $dohTemplate = if (Test-DohTemplate -Template $dohTarget.Template) { $dohTarget.Template } else { "" }
    $dotHost = if (Test-DotHost -HostName $dotTarget.RawDoTHost) { $dotTarget.DoTHost } else { "" }
    $targetServers = @()
    $targetMode = "No DNS target selected"

    if ($applyTarget.IsValid -and -not $applyTarget.UseAutomatic) {
        $targetServers = @($applyTarget.Servers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
        $targetMode = $applyTarget.StatusMessage
    } elseif ($applyTarget.IsValid -and $applyTarget.UseAutomatic) {
        $targetMode = $applyTarget.StatusMessage
    } elseif ($dohTarget.Servers.Count -gt 0) {
        $targetServers = @($dohTarget.Servers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
        $targetMode = "$($dohTarget.Source) encrypted DNS metadata"
    }

    $adapterDns = Get-AdapterDnsServerSummary -Adapter $adapter
    $doqConfig = Get-DoqProxyConfiguration
    $doqListenAddress = if (Test-ValidIP -IP $doqConfig.ListenAddress) { $doqConfig.ListenAddress } else { "" }
    $doqListenPort = if ($doqConfig.ListenPort -ge 1 -and $doqConfig.ListenPort -le 65535) { $doqConfig.ListenPort } else { 0 }
    $doqHealthState = Format-DoqProxyHealthState -Process $script:DoqProxyProcess -StderrPath $script:DoqProxyStderrPath
    $doqProcessRunning = ($doqHealthState.State -eq "Running")
    $doqProcessId = if ($doqProcessRunning -and $script:DoqProxyProcess) { $script:DoqProxyProcess.Id } else { $null }
    $localProxyCompareAddress = if ($doqListenPort -eq 53) { $doqListenAddress } else { "" }
    $leakResult = Get-DnsConfigLeakResult -AdapterServers $adapterDns -TargetServers $targetServers -LocalProxyAddress $localProxyCompareAddress

    if ([string]::IsNullOrWhiteSpace($dohTemplate) -and [string]::IsNullOrWhiteSpace($dotHost) -and $targetServers.Count -eq 0 -and $adapterDns.Count -eq 0 -and [string]::IsNullOrWhiteSpace($doqListenAddress)) {
        Show-MessageBox -Message "Select a DNS preset, enter custom DNS servers, select an adapter, or configure the local DoQ proxy before testing DNS health." -Title "No DNS Health Target" -Icon Warning
        return
    }

    $script:EncryptedDnsHealthRunning = $true
    $script:btnTestEncryptedDns.IsEnabled = $false
    $script:txtEncryptedDnsHealthStatus.Text = "Testing DNS health..."
    Set-DiagOutput "Testing DNS health..."
    $script:EncryptedDnsHealthRun = $script:DiagOutputRun
    Update-Status "Testing encrypted DNS health..."

    $healthContext = [pscustomobject]@{
        AdapterName = if ($adapter) { $adapter.Name } else { "" }
        AdapterDnsServers = @($adapterDns)
        TargetMode = $targetMode
        TargetServers = @($targetServers)
        LeakSuccess = $leakResult.Success
        LeakMessage = $leakResult.Message
        UdpFallbackAllowed = [bool]$script:chkDohUdpFallback.IsChecked
        DohTemplate = $dohTemplate
        DotHost = $dotHost
        DoqListenAddress = $doqListenAddress
        DoqListenPort = $doqListenPort
        DoqProcessRunning = [bool]$doqProcessRunning
        DoqProcessId = $doqProcessId
        DoqProcessState = $doqHealthState.State
        DoqProcessStateMessage = $doqHealthState.Message
        DoqLastError = $doqHealthState.LastError
    }

    $healthScript = {
        param($Context)

        function New-HealthResult {
            param(
                [int]$Sort,
                [string]$Section,
                [string]$Name,
                [object]$Success,
                [string]$Message,
                [object]$LatencyMs = $null
            )

            return [pscustomobject]@{
                Sort = $Sort
                Section = $Section
                Name = $Name
                Success = $Success
                Message = $Message
                LatencyMs = $LatencyMs
            }
        }

        function ConvertTo-DnsQueryMessage {
            $bytes = New-Object 'System.Collections.Generic.List[byte]'

            function Add-UInt16BytePair {
                param([int]$Value)
                $bytes.Add([byte](($Value -shr 8) -band 0xff))
                $bytes.Add([byte]($Value -band 0xff))
            }

            Add-UInt16BytePair 0x4e46
            Add-UInt16BytePair 0x0100
            Add-UInt16BytePair 1
            Add-UInt16BytePair 0
            Add-UInt16BytePair 0
            Add-UInt16BytePair 0

            foreach ($label in "example.com".Split(".")) {
                $labelBytes = [System.Text.Encoding]::ASCII.GetBytes($label)
                $bytes.Add([byte]$labelBytes.Length)
                foreach ($labelByte in $labelBytes) {
                    $bytes.Add($labelByte)
                }
            }

            $bytes.Add([byte]0)
            Add-UInt16BytePair 1
            Add-UInt16BytePair 1

            return $bytes.ToArray()
        }

        function Invoke-UdpDnsProbe {
            param(
                [string]$Server,
                [int]$Port = 53,
                [int]$TimeoutMs = 1200
            )

            $client = $null
            try {
                $ipAddress = [System.Net.IPAddress]::Parse($Server)
                $client = New-Object System.Net.Sockets.UdpClient($ipAddress.AddressFamily)
                $client.Client.SendTimeout = $TimeoutMs
                $client.Client.ReceiveTimeout = $TimeoutMs

                $endpoint = New-Object System.Net.IPEndPoint($ipAddress, $Port)
                $query = ConvertTo-DnsQueryMessage
                $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                $client.Connect($endpoint)
                [void]$client.Send($query, $query.Length)

                $anyAddress = if ($ipAddress.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
                    [System.Net.IPAddress]::IPv6Any
                } else {
                    [System.Net.IPAddress]::Any
                }
                $remoteEndpoint = New-Object System.Net.IPEndPoint($anyAddress, 0)
                $response = $client.Receive([ref]$remoteEndpoint)
                $stopwatch.Stop()

                if ($response.Length -lt 12) {
                    throw "short DNS response ($($response.Length) bytes)"
                }

                return [pscustomobject]@{
                    Success = $true
                    LatencyMs = [int][Math]::Max(1, [Math]::Round($stopwatch.Elapsed.TotalMilliseconds))
                    Message = "UDP response $($response.Length) bytes"
                }
            } catch {
                return [pscustomobject]@{
                    Success = $false
                    LatencyMs = $null
                    Message = $_.Exception.Message
                }
            } finally {
                if ($client) { $client.Close() }
            }
        }

        function ConvertTo-DnsBase64Url {
            param([byte[]]$Bytes)
            return [Convert]::ToBase64String($Bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
        }

        function Wait-WinRtOperation {
            param($Operation, [type[]]$ResultTypes, [int]$TimeoutMs)

            $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
                $_.Name -eq "AsTask" -and $_.GetGenericArguments().Count -eq 2 -and $_.GetParameters().Count -eq 1
            } | Select-Object -First 1
            $task = $asTask.MakeGenericMethod($ResultTypes).Invoke($null, @($Operation))
            if (-not $task.Wait($TimeoutMs)) {
                # PowerShell can't call Cancel() on this object. Disposing the client ends the request.
                throw "no answer within $([int]($TimeoutMs / 1000)) seconds"
            }
            return $task.Result
        }
        function Invoke-DohHealthProbe {
            param([string]$Template)

            $client = $null
            try {
                # HttpWebRequest only speaks HTTP/1.1, which several DoH services have dropped.
                Add-Type -AssemblyName System.Runtime.WindowsRuntime
                [void][Windows.Web.Http.HttpClient, Windows.Web, ContentType = WindowsRuntime]
                [void][Windows.Web.Http.Filters.HttpBaseProtocolFilter, Windows.Web, ContentType = WindowsRuntime]

                $filter = New-Object Windows.Web.Http.Filters.HttpBaseProtocolFilter
                $filter.AllowUI = $false
                $filter.CacheControl.ReadBehavior = "NoCache"
                $client = New-Object Windows.Web.Http.HttpClient($filter)

                $query = ConvertTo-DnsBase64Url -Bytes (ConvertTo-DnsQueryMessage)
                $separator = if ($Template.Contains("?")) { "&" } else { "?" }
                $request = New-Object Windows.Web.Http.HttpRequestMessage([Windows.Web.Http.HttpMethod]::Get, [uri]"$Template${separator}dns=$query")
                $request.Headers.Accept.ParseAdd("application/dns-message")

                $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                $response = Wait-WinRtOperation -Operation $client.SendRequestAsync($request) -ResultTypes ([Windows.Web.Http.HttpResponseMessage], [Windows.Web.Http.HttpProgress]) -TimeoutMs 7000
                $buffer = Wait-WinRtOperation -Operation $response.Content.ReadAsBufferAsync() -ResultTypes ([Windows.Storage.Streams.IBuffer, Windows.Storage.Streams, ContentType = WindowsRuntime], [uint64]) -TimeoutMs 7000
                $stopwatch.Stop()
                $toArray = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions].GetMethod("ToArray", [type[]]@([Windows.Storage.Streams.IBuffer]))
                $body = [byte[]]$toArray.Invoke($null, @($buffer))

                $httpVersion = switch ([string]$response.Version) { "Http20" { "HTTP/2" } "Http30" { "HTTP/3" } "Http11" { "HTTP/1.1" } default { [string]$response.Version } }
                if ([int]$response.StatusCode -ne 200) { throw "$httpVersion status $([int]$response.StatusCode)" }
                if ($body.Length -lt 12) { throw "short DNS response ($($body.Length) bytes)" }
                if (($body[3] -band 0x0F) -ne 0) { throw "DNS error code $($body[3] -band 0x0F)" }

                return [pscustomobject]@{
                    Protocol = "DoH"
                    Success = $true
                    Message = "$httpVersion 200, DNS response $($body.Length) bytes"
                    LatencyMs = [int][Math]::Max(1, [Math]::Round($stopwatch.Elapsed.TotalMilliseconds))
                }
            } catch {
                return [pscustomobject]@{
                    Protocol = "DoH"
                    Success = $false
                    Message = ([string]($_.Exception.GetBaseException().Message -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)).Trim()
                    LatencyMs = $null
                }
            } finally {
                if ($client) { $client.Dispose() }
            }
        }

        function Get-DotHostEndpoint {
            param([string]$HostValue)

            if ($HostValue -match '^\[(?<host>[^\]]+)\]:(?<port>\d+)$') {
                return [pscustomobject]@{ Host = $Matches.host; Port = [int]$Matches.port }
            }
            if ($HostValue -match '^(?<host>.+):(?<port>\d+)$') {
                return [pscustomobject]@{ Host = $Matches.host; Port = [int]$Matches.port }
            }
            throw "Invalid DoT host."
        }

        function Get-StreamByteBlock {
            param(
                [System.IO.Stream]$Stream,
                [int]$Count
            )

            $buffer = New-Object byte[] $Count
            $offset = 0
            while ($offset -lt $Count) {
                $read = $Stream.Read($buffer, $offset, $Count - $offset)
                if ($read -le 0) { throw "connection closed before DNS response" }
                $offset += $read
            }
            return $buffer
        }

        function Invoke-DotHealthProbe {
            param([string]$HostValue)

            $client = $null
            $sslStream = $null

            try {
                $endpoint = Get-DotHostEndpoint -HostValue $HostValue
                $client = New-Object System.Net.Sockets.TcpClient
                $connect = $client.BeginConnect($endpoint.Host, $endpoint.Port, $null, $null)
                if (-not $connect.AsyncWaitHandle.WaitOne(7000)) {
                    $client.Close()
                    throw "TCP connect timed out"
                }
                $client.EndConnect($connect)
                $client.ReceiveTimeout = 7000
                $client.SendTimeout = 7000

                $callback = [System.Net.Security.RemoteCertificateValidationCallback]{
                    param($certSender, $serverCertificate, $certificateChain, $policyErrors)
                    [void]$certSender
                    [void]$serverCertificate
                    [void]$certificateChain
                    return ($policyErrors -eq [System.Net.Security.SslPolicyErrors]::None)
                }
                $sslStream = New-Object System.Net.Security.SslStream($client.GetStream(), $false, $callback)
                $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                $sslStream.AuthenticateAsClient($endpoint.Host)

                $query = ConvertTo-DnsQueryMessage
                $prefix = [byte[]]@(
                    [byte](($query.Length -shr 8) -band 0xff),
                    [byte]($query.Length -band 0xff)
                )
                $sslStream.Write($prefix, 0, $prefix.Length)
                $sslStream.Write($query, 0, $query.Length)
                $sslStream.Flush()

                $lengthBytes = Get-StreamByteBlock -Stream $sslStream -Count 2
                $responseLength = ([int]$lengthBytes[0] -shl 8) -bor [int]$lengthBytes[1]
                if ($responseLength -lt 12) {
                    throw "short DNS response ($responseLength bytes)"
                }
                [void](Get-StreamByteBlock -Stream $sslStream -Count $responseLength)
                $stopwatch.Stop()

                return [pscustomobject]@{
                    Protocol = "DoT"
                    Success = $true
                    Message = "TLS handshake and DNS response $responseLength bytes"
                    LatencyMs = [int][Math]::Max(1, [Math]::Round($stopwatch.Elapsed.TotalMilliseconds))
                }
            } catch {
                return [pscustomobject]@{
                    Protocol = "DoT"
                    Success = $false
                    Message = $_.Exception.Message
                    LatencyMs = $null
                }
            } finally {
                if ($sslStream) { $sslStream.Dispose() }
                if ($client) { $client.Close() }
            }
        }

        $results = @()

        $adapterName = if ([string]::IsNullOrWhiteSpace($Context.AdapterName)) { "No adapter selected" } else { $Context.AdapterName }
        $adapterDnsText = if ($Context.AdapterDnsServers.Count -gt 0) { $Context.AdapterDnsServers -join ", " } else { "Automatic or unavailable" }
        $results += New-HealthResult -Sort 10 -Section "Configured adapter DNS" -Name $adapterName -Success $null -Message $adapterDnsText

        $targetText = if ($Context.TargetServers.Count -gt 0) { $Context.TargetServers -join ", " } else { "No static resolver target" }
        $results += New-HealthResult -Sort 20 -Section "Selected target" -Name $Context.TargetMode -Success $null -Message $targetText
        $results += New-HealthResult -Sort 30 -Section "Config leak guard" -Name "Adapter vs target" -Success $Context.LeakSuccess -Message $Context.LeakMessage

        if (-not [string]::IsNullOrWhiteSpace($Context.DohTemplate)) {
            $probe = Invoke-DohHealthProbe -Template $Context.DohTemplate
            $results += New-HealthResult -Sort 40 -Section "Encrypted endpoint probe" -Name "DoH" -Success $probe.Success -Message $probe.Message -LatencyMs $probe.LatencyMs
        } else {
            $results += New-HealthResult -Sort 40 -Section "Encrypted endpoint probe" -Name "DoH" -Success $null -Message "No DoH template selected."
        }
        if (-not [string]::IsNullOrWhiteSpace($Context.DotHost)) {
            $probe = Invoke-DotHealthProbe -HostValue $Context.DotHost
            $results += New-HealthResult -Sort 41 -Section "Encrypted endpoint probe" -Name "DoT" -Success $probe.Success -Message $probe.Message -LatencyMs $probe.LatencyMs
        } else {
            $results += New-HealthResult -Sort 41 -Section "Encrypted endpoint probe" -Name "DoT" -Success $null -Message "No DoT host selected."
        }

        $fallbackPolicy = if ($Context.UdpFallbackAllowed) { "Allowed by current DoH/DoT registration option." } else { "Disabled by current DoH/DoT registration option." }
        $results += New-HealthResult -Sort 50 -Section "UDP fallback state" -Name "Registration policy" -Success $null -Message $fallbackPolicy

        if ($Context.TargetServers.Count -eq 0) {
            $results += New-HealthResult -Sort 60 -Section "Resolver latency" -Name "UDP/53" -Success $null -Message "No static resolver target to probe."
        } else {
            $index = 0
            foreach ($server in $Context.TargetServers) {
                $probe = Invoke-UdpDnsProbe -Server $server -Port 53 -TimeoutMs 1200
                $results += New-HealthResult -Sort (60 + $index) -Section "Resolver latency" -Name "$server UDP/53" -Success $probe.Success -Message $probe.Message -LatencyMs $probe.LatencyMs
                $index++
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($Context.DoqListenAddress) -and $Context.DoqListenPort -gt 0) {
            $proxyProbe = Invoke-UdpDnsProbe -Server $Context.DoqListenAddress -Port $Context.DoqListenPort -TimeoutMs 1200
            $stateLabel = "$($Context.DoqProcessState): $($Context.DoqProcessStateMessage)"
            $errorSuffix = if ($Context.DoqLastError) { " Last error: $($Context.DoqLastError)" } else { "" }
            $results += New-HealthResult -Sort 80 -Section "Local proxy listener" -Name "$($Context.DoqListenAddress):$($Context.DoqListenPort)" -Success $proxyProbe.Success -Message "$stateLabel$errorSuffix; $($proxyProbe.Message)" -LatencyMs $proxyProbe.LatencyMs
        } else {
            $results += New-HealthResult -Sort 80 -Section "Local proxy listener" -Name "DoQ proxy" -Success $null -Message "No valid listen address and port configured."
        }

        return $results
    }

    $script:EncryptedDnsHealthJob = Start-Job -ScriptBlock $healthScript -ArgumentList $healthContext

    $script:EncryptedDnsHealthTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:EncryptedDnsHealthTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:EncryptedDnsHealthTimer.Add_Tick({
        if ($script:EncryptedDnsHealthJob.State -notin @("Completed", "Failed", "Stopped")) { return }

        $script:EncryptedDnsHealthTimer.Stop()

        try {
            $results = @(Receive-Job $script:EncryptedDnsHealthJob -ErrorAction Stop)
            $lines = Format-DnsHealthResultLines -Results $results

            if ($lines.Count -eq 0) {
                Update-DnsHealthOutput -Lines @("No health results returned.") -Run $script:EncryptedDnsHealthRun
                Update-Status "Encrypted DNS health test returned no results" -Type Warning
            } else {
                Update-DnsHealthOutput -Lines $lines -Run $script:EncryptedDnsHealthRun
                $failed = @($results | Where-Object { $null -ne $_.Success -and -not $_.Success })
                if ($failed.Count -eq 0) {
                    Update-Status "Encrypted DNS health test passed" -Type Success
                } else {
                    Update-Status "Encrypted DNS health test found $($failed.Count) failure(s)" -Type Warning
                }
            }
        } catch {
            Update-DnsHealthOutput -Lines @("Health test failed: $($_.Exception.Message)") -Run $script:EncryptedDnsHealthRun
            Update-Status "Encrypted DNS health test failed" -Type Error
        } finally {
            Remove-Job $script:EncryptedDnsHealthJob -Force -ErrorAction SilentlyContinue
            $script:EncryptedDnsHealthJob = $null
            $script:EncryptedDnsHealthTimer = $null
            $script:EncryptedDnsHealthRunning = $false
            $script:btnTestEncryptedDns.IsEnabled = $true
        }
    })
    $script:EncryptedDnsHealthTimer.Start()
}

function Test-NextDnsConfigId {
    param([string]$ConfigId)

    if ([string]::IsNullOrWhiteSpace($ConfigId)) { return $false }
    $value = $ConfigId.Trim()
    return ($value -match '^[A-Za-z0-9](?:[A-Za-z0-9-]{4,62}[A-Za-z0-9])$')
}

# NextDNS setup pages build every endpoint from the configuration ID; the IPv6 pair carries the six-digit
# hex ID in its last two groups (abc123 -> 2a07:a8c0::ab:c123 and 2a07:a8c1::ab:c123).
function Get-NextDnsEndpoints {
    param([string]$ConfigId)

    $id = ([string]$ConfigId).Trim().ToLowerInvariant()
    if (-not (Test-NextDnsConfigId -ConfigId $id)) { return $null }

    $ipv6 = @()
    if ($id -match '^[0-9a-f]{6}$') {
        $suffix = "$($id.Substring(0, 2)):$($id.Substring(2))"
        $ipv6 = @("2a07:a8c0::$suffix", "2a07:a8c1::$suffix")
    }

    return [pscustomobject]@{
        ConfigId = $id
        DoHTemplate = "https://dns.nextdns.io/$id"
        DoTHost = "$id.dns.nextdns.io:853"
        DoQUpstream = "quic://$id.dns.nextdns.io:853"
        IPv6 = $ipv6
    }
}

function Get-NextDnsConfigIdText {
    if (-not $script:txtNextDnsConfigId) { return "" }
    return ([string]$script:txtNextDnsConfigId.Text).Trim().ToLowerInvariant()
}

# A preset tied to an account (NextDNS) ships no per-user addresses; they come from the user's own ID.
# Returns the preset with those filled in, the preset unchanged when it needs no account, or $null when the
# ID is missing or invalid.
function Resolve-AccountDnsPreset {
    param(
        $PresetData,
        [string]$AccountId
    )

    if ($null -eq $PresetData -or [string]::IsNullOrWhiteSpace([string]$PresetData.Account)) { return $PresetData }
    if ([string]$PresetData.Account -ne 'nextdns') { return $null }

    $endpoints = Get-NextDnsEndpoints -ConfigId $AccountId
    if ($null -eq $endpoints) { return $null }

    $resolved = [ordered]@{}
    if ($PresetData -is [System.Collections.IDictionary]) {
        foreach ($key in @($PresetData.Keys)) { $resolved[$key] = $PresetData[$key] }
    } else {
        foreach ($property in $PresetData.PSObject.Properties) { $resolved[$property.Name] = $property.Value }
    }
    $resolved.PrimaryV6 = if ($endpoints.IPv6.Count -ge 1) { $endpoints.IPv6[0] } else { "" }
    $resolved.SecondaryV6 = if ($endpoints.IPv6.Count -ge 2) { $endpoints.IPv6[1] } else { "" }
    $resolved.DoHTemplate = $endpoints.DoHTemplate
    $resolved.DoTHost = $endpoints.DoTHost
    $resolved.DoQUpstream = $endpoints.DoQUpstream
    return $resolved
}

function Invoke-ApplyNextDnsEndpoint {
    $configId = $script:txtNextDnsConfigId.Text.Trim().ToLowerInvariant()

    if (-not (Test-NextDnsConfigId -ConfigId $configId)) {
        Show-MessageBox -Message "Enter a valid NextDNS configuration ID before applying account-specific endpoints." -Title "Invalid NextDNS ID" -Icon Error
        $script:txtNextDnsEndpointStatus.Text = "Invalid NextDNS configuration ID."
        Update-Status "Invalid NextDNS configuration ID" -Type Error
        return
    }

    $endpoints = Get-NextDnsEndpoints -ConfigId $configId
    $script:txtDohTemplate.Text = $endpoints.DoHTemplate
    $script:txtDotHost.Text = $endpoints.DoTHost
    $script:txtDoqUpstream.Text = $endpoints.DoQUpstream
    $script:txtNextDnsEndpointStatus.Text = "Applied NextDNS endpoints: DoH, DoT, and DoQ upstream."
    $script:txtEncryptedDnsHealthStatus.Text = "NextDNS endpoints ready for health testing."
    $script:txtDoqProxyStatus.Text = "NextDNS DoQ upstream applied. Validate dnsproxy before starting."

    Update-Status "NextDNS encrypted endpoints applied" -Type Success
}

function Resolve-DoqProxyPath {
    # NetForge runs this file as administrator, so it never looks one up on PATH or in the current folder.
    $pathText = $script:txtDoqProxyPath.Text.Trim().Trim('"')
    if ($pathText -notmatch '^([A-Za-z]:\\|\\\\).+\.exe$') { return $null }
    if (-not (Test-Path -LiteralPath $pathText -PathType Leaf)) { return $null }
    return (Resolve-Path -LiteralPath $pathText).ProviderPath
}

function Get-DoqProxyConfiguration {
    $port = 0
    [void][int]::TryParse($script:txtDoqListenPort.Text.Trim(), [ref]$port)

    return [pscustomobject]@{
        ProxyPathText = $script:txtDoqProxyPath.Text.Trim()
        ProxyPath = Resolve-DoqProxyPath
        Upstream = $script:txtDoqUpstream.Text.Trim()
        ListenAddress = $script:txtDoqListenAddress.Text.Trim()
        ListenPort = $port
        Bootstrap = $script:txtDoqBootstrap.Text.Trim()
    }
}

function Test-DoqProxyConfiguration {
    param([pscustomobject]$Config)

    $errors = @()

    if ([string]::IsNullOrWhiteSpace($Config.ProxyPath)) {
        $errors += "Enter the full path to an existing dnsproxy.exe, for example C:\Tools\dnsproxy.exe."
    }
    if ($Config.Upstream -notmatch '^quic://[^\s]+$') {
        $errors += "DoQ upstream must start with quic://."
    }
    if (-not (Test-ValidIP -IP $Config.ListenAddress)) {
        $errors += "Listen address must be a valid local IP address."
    }
    if ($Config.ListenPort -lt 1 -or $Config.ListenPort -gt 65535) {
        $errors += "Listen port must be between 1 and 65535."
    }
    if ($Config.Bootstrap -and $Config.Bootstrap -notmatch '^[^\s:]+(?::\d{1,5})?$') {
        $errors += "Bootstrap DNS must be a host or host:port value."
    }

    return $errors
}

function Get-DoqProxyTrustReport {
    param(
        [string]$ProxyPath,
        [switch]$WithoutRunning
    )

    $report = [pscustomobject]@{
        FullPath = $ProxyPath
        Version = $null
        SHA256 = $null
        Authenticode = $null
        Signer = $null
        ModifiedTime = $null
        Problems = @()
    }

    if ([string]::IsNullOrWhiteSpace($ProxyPath) -or -not (Test-Path -LiteralPath $ProxyPath -PathType Leaf)) {
        return $report
    }

    try {
        $item = Get-Item -LiteralPath $ProxyPath -ErrorAction Stop
        $report.ModifiedTime = $item.LastWriteTime.ToString('o')
        $report.Version = [string]$item.VersionInfo.FileVersion
    } catch {
        $report.Problems += "Couldn't read the file details: $($_.Exception.Message)"
    }

    try {
        if (Get-Command 'Get-FileHash' -ErrorAction SilentlyContinue) {
            $hash = Get-FileHash -LiteralPath $ProxyPath -Algorithm SHA256 -ErrorAction Stop
            $report.SHA256 = $hash.Hash
        }
    } catch {
        $report.Problems += "Couldn't compute the SHA256: $($_.Exception.Message)"
    }

    try {
        if (Get-Command 'Get-AuthenticodeSignature' -ErrorAction SilentlyContinue) {
            $sig = Get-AuthenticodeSignature -LiteralPath $ProxyPath -ErrorAction Stop
            $report.Authenticode = $sig.Status.ToString()
            if ($sig.SignerCertificate) { $report.Signer = $sig.SignerCertificate.Subject }
        }
    } catch {
        $report.Problems += "Couldn't check the signature: $($_.Exception.Message)"
    }

    if ($WithoutRunning) { return $report }

    $report.Version = $null
    try {
        $versionOutput = & $ProxyPath --version 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($versionOutput.Trim())) {
            $report.Version = $versionOutput.Trim()
        }
    } catch {
        $report.Problems += "Couldn't run it with --version: $($_.Exception.Message)"
    }

    return $report
}

function Format-DoqProxyTrustLines {
    param([pscustomobject]$Report)

    $lines = @()
    if ($Report.FullPath) { $lines += "Path: $($Report.FullPath)" }
    if ($Report.Version) { $lines += "Version: $($Report.Version)" }
    if ($Report.SHA256) { $lines += "SHA256: $($Report.SHA256)" }
    if ($Report.Authenticode) { $lines += "Authenticode: $($Report.Authenticode)" }
    if ($Report.Signer) { $lines += "Signed by: $($Report.Signer)" }
    if ($Report.ModifiedTime) { $lines += "Modified: $($Report.ModifiedTime)" }
    foreach ($problem in @($Report.Problems | Where-Object { $_ })) { $lines += $problem }
    if ($lines.Count -eq 0) { $lines += "No binary trust information available." }
    return $lines
}

function Get-DoqProxyVersionWarning {
    param([string]$VersionText)

    if ($VersionText -notmatch '(\d+)\.(\d+)\.(\d+)') { return "" }
    if ([version]"$($Matches[1]).$($Matches[2]).$($Matches[3])" -ge [version]"0.83.1") { return "" }
    return "This dnsproxy is older than 0.83.1, and those versions have published security advisories. Get a newer one from https://github.com/AdguardTeam/dnsproxy/releases"
}

function Confirm-DoqProxyFile {
    param([string]$ProxyPath)

    # The first click on a new or changed file only shows what it is. The next one runs it.
    $report = Get-DoqProxyTrustReport -ProxyPath $ProxyPath -WithoutRunning
    if ([string]::IsNullOrWhiteSpace($report.SHA256)) { throw "NetForge couldn't read $ProxyPath to check it." }
    if ([string](Get-AppSettings)["DoqProxyReviewedSha256"] -eq $report.SHA256) { return $true }

    $lines = @("NetForge hasn't run this file before. Check the details, then click again to run it.") + (Format-DoqProxyTrustLines -Report $report)
    if ([string]::IsNullOrWhiteSpace($report.Version)) { $lines += "Version: not stated in the file, so it shows after the next click." }
    if (-not $report.Signer) { $lines += "Signed by: nobody" }
    $script:txtDoqProxyStatus.Text = $lines -join "`n"
    Save-AppSetting -Name "DoqProxyReviewedSha256" -Value $report.SHA256
    Update-Status "Check the dnsproxy details before it runs" -Type Warning
    return $false
}

function Select-DoqProxyFile {
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = "Executable Files (*.exe)|*.exe"
    $dialog.Title = "Select dnsproxy.exe"
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:txtDoqProxyPath.Text = $dialog.FileName
    }
}

function Get-DoqProxyLogPaths {
    param(
        [string]$LogsDirectory,
        [datetime]$Timestamp = (Get-Date)
    )

    $stamp = $Timestamp.ToString('yyyyMMdd-HHmmss')
    return [pscustomobject]@{
        StdoutPath = Join-Path $LogsDirectory "doqproxy-stdout-$stamp.log"
        StderrPath = Join-Path $LogsDirectory "doqproxy-stderr-$stamp.log"
    }
}

function Format-DoqProxyHealthState {
    param(
        [pscustomobject]$Process,
        [string]$StderrPath = $null
    )

    if ($null -eq $Process) {
        return [pscustomobject]@{
            State = "Stopped"
            Message = "No NetForge-managed DoQ proxy session."
            LastError = $null
        }
    }

    $lastError = $null
    if (-not [string]::IsNullOrWhiteSpace($StderrPath) -and (Test-Path -LiteralPath $StderrPath -PathType Leaf)) {
        try {
            $stderrLines = @(Get-Content -LiteralPath $StderrPath -Tail 3 -ErrorAction Stop | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($stderrLines.Count -gt 0) {
                $lastError = ($stderrLines -join " ").Substring(0, [Math]::Min(($stderrLines -join " ").Length, 300))
            }
        } catch {
            $lastError = "Couldn't read the proxy's error log: $($_.Exception.Message)"
        }
    }

    if ($Process.HasExited) {
        $exitCode = try { $Process.ExitCode } catch { $null }
        $exitText = if ($null -ne $exitCode) { "exit code $exitCode" } else { "exit code unknown" }
        return [pscustomobject]@{
            State = "Exited"
            Message = "DoQ proxy exited ($exitText). PID was $($Process.Id)."
            LastError = $lastError
        }
    }

    $responding = try { -not $Process.HasExited } catch { $false }
    if (-not $responding) {
        return [pscustomobject]@{
            State = "Stale"
            Message = "DoQ proxy process state is indeterminate. PID $($Process.Id)."
            LastError = $lastError
        }
    }

    return [pscustomobject]@{
        State = "Running"
        Message = "DoQ proxy running. PID $($Process.Id)."
        LastError = $lastError
    }
}

function Invoke-ValidateDoqProxy {
    $config = Get-DoqProxyConfiguration
    $errors = Test-DoqProxyConfiguration -Config $config

    if ($errors.Count -gt 0) {
        $script:txtDoqProxyStatus.Text = $errors -join "`n"
        Update-Status "DoQ proxy configuration needs attention" -Type Warning
        return $false
    }

    try {
        if (-not (Confirm-DoqProxyFile -ProxyPath $config.ProxyPath)) { return $false }
        $trustReport = Get-DoqProxyTrustReport -ProxyPath $config.ProxyPath
        $trustLines = Format-DoqProxyTrustLines -Report $trustReport

        if ($null -eq $trustReport.Version) {
            $script:txtDoqProxyStatus.Text = "dnsproxy found but --version failed.`n" + ($trustLines -join "`n")
            Update-Status "DoQ proxy validation: version check failed" -Type Warning
            return $false
        }

        Write-OperationLog -Action "DoQ proxy validated" -Result "Info" -Detail ($trustLines -join " | ")
        $versionWarning = Get-DoqProxyVersionWarning -VersionText $trustReport.Version
        if ($versionWarning) {
            $script:txtDoqProxyStatus.Text = "$versionWarning`n" + ($trustLines -join "`n")
            Update-Status "This dnsproxy version has known security problems" -Type Warning
            return $true
        }

        $script:txtDoqProxyStatus.Text = "Ready.`n" + ($trustLines -join "`n")
        Update-Status "DoQ proxy configuration validated" -Type Success
        return $true
    } catch {
        $script:txtDoqProxyStatus.Text = "dnsproxy validation failed: $($_.Exception.Message)"
        Update-Status "DoQ proxy validation failed" -Type Error
        return $false
    }
}

function Invoke-StartDoqProxy {
    if ($script:DoqProxyProcess -and -not $script:DoqProxyProcess.HasExited) {
        $script:txtDoqProxyStatus.Text = "DoQ proxy already running. PID $($script:DoqProxyProcess.Id)."
        Update-Status "DoQ proxy already running" -Type Warning
        return
    }

    $config = Get-DoqProxyConfiguration
    $errors = Test-DoqProxyConfiguration -Config $config
    if ($errors.Count -gt 0) {
        $script:txtDoqProxyStatus.Text = $errors -join "`n"
        Update-Status "DoQ proxy configuration needs attention" -Type Warning
        return
    }

    $arguments = @(
        "-l", $config.ListenAddress,
        "-p", $config.ListenPort.ToString(),
        "-u", $config.Upstream
    )
    if (-not [string]::IsNullOrWhiteSpace($config.Bootstrap)) {
        $arguments += @("-b", $config.Bootstrap)
    }

    try {
        if (-not (Confirm-DoqProxyFile -ProxyPath $config.ProxyPath)) { return }
        $trustReport = Get-DoqProxyTrustReport -ProxyPath $config.ProxyPath

        if (-not (Test-Path -LiteralPath $script:LogsPath)) {
            New-Item -Path $script:LogsPath -ItemType Directory -Force | Out-Null
        }

        $logPaths = Get-DoqProxyLogPaths -LogsDirectory $script:LogsPath
        $script:DoqProxyStderrPath = $logPaths.StderrPath

        $startParams = @{
            FilePath = $config.ProxyPath
            ArgumentList = $arguments
            WindowStyle = 'Hidden'
            PassThru = $true
            RedirectStandardOutput = $logPaths.StdoutPath
            RedirectStandardError = $logPaths.StderrPath
        }
        $script:DoqProxyProcess = Start-Process @startParams
        Start-Sleep -Milliseconds 600

        if ($script:DoqProxyProcess.HasExited) {
            $exitCode = $script:DoqProxyProcess.ExitCode
            $stderrSnippet = ""
            if (Test-Path -LiteralPath $logPaths.StderrPath) {
                $stderrSnippet = (Get-Content -LiteralPath $logPaths.StderrPath -Raw -ErrorAction SilentlyContinue)
                if ($stderrSnippet) { $stderrSnippet = " stderr: $($stderrSnippet.Trim().Substring(0, [Math]::Min($stderrSnippet.Trim().Length, 200)))" }
            }
            $script:DoqProxyProcess = $null
            throw "dnsproxy exited immediately with code $exitCode.$stderrSnippet"
        }

        Write-OperationLog -Action "DoQ proxy started" -Result "Info" -Detail "PID $($script:DoqProxyProcess.Id) path=$($config.ProxyPath) SHA256=$($trustReport.SHA256) stdout=$($logPaths.StdoutPath)"

        $script:txtDoqProxyStatus.Text = "DoQ proxy running on $($config.ListenAddress):$($config.ListenPort). PID $($script:DoqProxyProcess.Id).`nLogs: $($logPaths.StdoutPath)"
        $versionWarning = Get-DoqProxyVersionWarning -VersionText $trustReport.Version
        if ($versionWarning) {
            $script:txtDoqProxyStatus.Text += "`n$versionWarning"
            Update-Status "DoQ proxy started, but this dnsproxy version has known security problems" -Type Warning
        } else {
            Update-Status "DoQ proxy started" -Type Success
        }
    } catch {
        $script:txtDoqProxyStatus.Text = "Failed to start DoQ proxy: $($_.Exception.Message)"
        Update-Status "DoQ proxy start failed" -Type Error
    }
}

function Invoke-StopDoqProxy {
    if (-not $script:DoqProxyProcess -or $script:DoqProxyProcess.HasExited) {
        $script:txtDoqProxyStatus.Text = "No NetForge-managed DoQ proxy is running."
        Update-Status "No DoQ proxy process to stop" -Type Warning
        return
    }

    try {
        Stop-Process -Id $script:DoqProxyProcess.Id -Force -ErrorAction Stop
        $script:txtDoqProxyStatus.Text = "DoQ proxy stopped."
        Update-Status "DoQ proxy stopped" -Type Success
    } catch {
        $script:txtDoqProxyStatus.Text = "Failed to stop DoQ proxy: $($_.Exception.Message)"
        Update-Status "DoQ proxy stop failed" -Type Error
    } finally {
        $script:DoqProxyProcess = $null
    }
}

function Invoke-ApplyDoqLocalResolver {
    $adapter = Get-SelectedAdapter
    $config = Get-DoqProxyConfiguration

    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    if (-not (Test-ValidIP -IP $config.ListenAddress)) {
        Show-MessageBox -Message "Enter a valid local proxy listen address before applying local DNS." -Title "Invalid Listen Address" -Icon Error
        return
    }

    if ($config.ListenPort -ne 53) {
        Show-MessageBox -Message "Windows DNS client settings cannot include a custom DNS port. Use listen port 53 before applying local DNS." -Title "Port 53 Required" -Icon Warning
        return
    }

    try {
        Invoke-AdapterDNSTarget -Adapter $adapter -Target ([pscustomobject]@{ UseAutomatic = $false; Servers = @($config.ListenAddress) })
        $script:txtDoqProxyStatus.Text = "Adapter '$($adapter.Name)' now uses local DoQ proxy DNS at $($config.ListenAddress)."
        Update-Status "Local DoQ proxy DNS applied to $($adapter.Name)" -Type Success
        Update-AdapterDetails
    } catch {
        $script:txtDoqProxyStatus.Text = "Failed to apply local DNS: $($_.Exception.Message)"
        Update-Status "Local DoQ proxy DNS apply failed" -Type Error
    }
}

