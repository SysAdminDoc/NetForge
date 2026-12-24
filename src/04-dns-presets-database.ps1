# ============================================================================
# DNS PRESETS DATABASE
# ============================================================================
# Address -> who used to run it and why it was dropped. Filled from the Retired list in dns-providers.json.
$script:RetiredDnsServers = @{}
$script:DnsPresets = [ordered]@{
    "DHCP (Automatic)" = @{
        Primary = "DHCP"
        Secondary = "DHCP"
        Description = "Obtain DNS server address automatically"
        Category = "Default"
        Capabilities = @("dhcp", "default")
    }
    "Google Public DNS" = @{
        Primary = "8.8.8.8"
        Secondary = "8.8.4.4"
        PrimaryV6 = "2001:4860:4860::8888"
        SecondaryV6 = "2001:4860:4860::8844"
        DoHTemplate = "https://dns.google/dns-query"
        DoTHost = "dns.google:853"
        Description = "Fast, reliable DNS by Google"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "public")
    }
    "Cloudflare DNS" = @{
        Primary = "1.1.1.1"
        Secondary = "1.0.0.1"
        PrimaryV6 = "2606:4700:4700::1111"
        SecondaryV6 = "2606:4700:4700::1001"
        DoHTemplate = "https://cloudflare-dns.com/dns-query"
        DoTHost = "one.one.one.one:853"
        Note = "Stops answering in Belgium on January 9, 2027, after a Belgian court order."
        Description = "Privacy-focused, fastest DNS resolver"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "public")
    }
    "Cloudflare Malware Blocking" = @{
        Primary = "1.1.1.2"
        Secondary = "1.0.0.2"
        PrimaryV6 = "2606:4700:4700::1112"
        SecondaryV6 = "2606:4700:4700::1002"
        DoHTemplate = "https://security.cloudflare-dns.com/dns-query"
        DoTHost = "security.cloudflare-dns.com:853"
        Description = "Cloudflare with malware protection"
        Category = "Security"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "security")
    }
    "Cloudflare Family" = @{
        Primary = "1.1.1.3"
        Secondary = "1.0.0.3"
        PrimaryV6 = "2606:4700:4700::1113"
        SecondaryV6 = "2606:4700:4700::1003"
        DoHTemplate = "https://family.cloudflare-dns.com/dns-query"
        DoTHost = "family.cloudflare-dns.com:853"
        Description = "Cloudflare with malware + adult content blocking"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "family")
    }
    "Quad9 DNS" = @{
        Primary = "9.9.9.9"
        Secondary = "149.112.112.112"
        PrimaryV6 = "2620:fe::fe"
        SecondaryV6 = "2620:fe::9"
        DoHTemplate = "https://dns.quad9.net/dns-query"
        DoTHost = "dns.quad9.net:853"
        Note = "Not available in France since November 24, 2026. Quad9 refuses queries from French IP addresses after a court order there."
        Description = "Security-focused with threat blocking"
        Category = "Security"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "security")
    }
    "Quad9 Unsecured" = @{
        Primary = "9.9.9.10"
        Secondary = "149.112.112.10"
        PrimaryV6 = "2620:fe::10"
        SecondaryV6 = "2620:fe::fe:10"
        DoHTemplate = "https://dns10.quad9.net/dns-query"
        DoTHost = "dns10.quad9.net:853"
        Note = "Not available in France since November 24, 2026. Quad9 refuses queries from French IP addresses after a court order there."
        Description = "Quad9 without security filtering"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "public")
    }
    "OpenDNS Home" = @{
        Primary = "208.67.222.222"
        Secondary = "208.67.220.220"
        PrimaryV6 = "2620:119:35::35"
        SecondaryV6 = "2620:119:53::53"
        Note = "Not available in Belgium since December 17, 2026, after a Belgian court order."
        Description = "Cisco's reliable DNS service"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "public")
    }
    "OpenDNS FamilyShield" = @{
        Primary = "208.67.222.123"
        Secondary = "208.67.220.123"
        Note = "Not available in Belgium since December 17, 2026, after a Belgian court order."
        Description = "OpenDNS with adult content blocking"
        Category = "Family"
        Capabilities = @("ipv4", "family")
    }
    "AdGuard DNS" = @{
        Primary = "94.140.14.14"
        Secondary = "94.140.15.15"
        PrimaryV6 = "2a10:50c0::ad1:ff"
        SecondaryV6 = "2a10:50c0::ad2:ff"
        DoHTemplate = "https://dns.adguard-dns.com/dns-query"
        DoTHost = "dns.adguard-dns.com:853"
        DoQUpstream = "quic://dns.adguard-dns.com"
        Description = "Ad-blocking DNS service"
        Category = "Ad-Blocking"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "doq", "ad-blocking")
    }
    "AdGuard Family" = @{
        Primary = "94.140.14.15"
        Secondary = "94.140.15.16"
        PrimaryV6 = "2a10:50c0::bad1:ff"
        SecondaryV6 = "2a10:50c0::bad2:ff"
        DoHTemplate = "https://family.adguard-dns.com/dns-query"
        DoTHost = "family.adguard-dns.com:853"
        DoQUpstream = "quic://family.adguard-dns.com"
        Description = "AdGuard with family protection"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "doq", "family")
    }
    "AdGuard Non-Filtering" = @{
        Primary = "94.140.14.140"
        Secondary = "94.140.14.141"
        PrimaryV6 = "2a10:50c0::1:ff"
        SecondaryV6 = "2a10:50c0::2:ff"
        DoHTemplate = "https://unfiltered.adguard-dns.com/dns-query"
        DoTHost = "unfiltered.adguard-dns.com:853"
        DoQUpstream = "quic://unfiltered.adguard-dns.com"
        Description = "AdGuard without filtering"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "doq", "public")
    }
    "CleanBrowsing Security" = @{
        Primary = "185.228.168.9"
        Secondary = "185.228.169.9"
        PrimaryV6 = "2a0d:2a00:1::2"
        SecondaryV6 = "2a0d:2a00:2::2"
        DoHTemplate = "https://doh.cleanbrowsing.org/doh/security-filter/"
        DoTHost = "security-filter-dns.cleanbrowsing.org:853"
        Description = "Blocks phishing and malware"
        Category = "Security"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "security")
    }
    "CleanBrowsing Adult" = @{
        Primary = "185.228.168.10"
        Secondary = "185.228.169.11"
        PrimaryV6 = "2a0d:2a00:1::1"
        SecondaryV6 = "2a0d:2a00:2::1"
        DoHTemplate = "https://doh.cleanbrowsing.org/doh/adult-filter/"
        DoTHost = "adult-filter-dns.cleanbrowsing.org:853"
        Description = "Blocks adult content"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "family")
    }
    "CleanBrowsing Family" = @{
        Primary = "185.228.168.168"
        Secondary = "185.228.169.168"
        PrimaryV6 = "2a0d:2a00:1::"
        SecondaryV6 = "2a0d:2a00:2::"
        DoHTemplate = "https://doh.cleanbrowsing.org/doh/family-filter/"
        DoTHost = "family-filter-dns.cleanbrowsing.org:853"
        Description = "Strictest family filter"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "family")
    }
    "Comodo Secure DNS" = @{
        Primary = "8.26.56.26"
        Secondary = "8.20.247.20"
        Description = "Security-focused DNS"
        Category = "Security"
        Capabilities = @("ipv4", "security")
    }
    "UltraDNS Public" = @{
        Primary = "64.6.64.6"
        Secondary = "64.6.65.6"
        PrimaryV6 = "2620:74:1b::1:1"
        SecondaryV6 = "2620:74:1c::2:2"
        Description = "Unfiltered DNS from DigiCert UltraDNS, formerly Neustar and Verisign Public DNS"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "public")
    }
    "UltraDNS Threat Protection" = @{
        Primary = "156.154.70.2"
        Secondary = "156.154.71.2"
        PrimaryV6 = "2610:a1:1018::2"
        SecondaryV6 = "2610:a1:1019::2"
        Description = "UltraDNS Public with malware and phishing blocking, formerly Neustar"
        Category = "Security"
        Capabilities = @("ipv4", "ipv6", "security")
    }
    "UltraDNS Family Secure" = @{
        Primary = "156.154.70.3"
        Secondary = "156.154.71.3"
        PrimaryV6 = "2610:a1:1018::3"
        SecondaryV6 = "2610:a1:1019::3"
        Description = "UltraDNS Public with threat and adult content blocking, formerly Neustar"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "family")
    }
    "DNS.Watch" = @{
        Primary = "84.200.69.80"
        Secondary = "84.200.70.40"
        PrimaryV6 = "2001:1608:10:25::1c04:b12f"
        SecondaryV6 = "2001:1608:10:25::9249:d69b"
        Description = "No logging, no censorship"
        Category = "Privacy"
        Capabilities = @("ipv4", "ipv6", "privacy")
    }
    "UncensoredDNS" = @{
        Primary = "9"
        PrimaryV6 = "2"
        DoHTemplate = "https://anycast.uncensoreddns.org/dns-query"
        DoTHost = "anycast.uncensoreddns.org:853"
        Description = "Danish uncensored DNS"
        Category = "Privacy"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "encrypted-only", "privacy")
    }
    "Yandex DNS Basic" = @{
        Primary = "77.88.8.8"
        Secondary = "77.88.8.1"
        PrimaryV6 = "2a02:6b8::feed:0ff"
        SecondaryV6 = "2a02:6b8:0:1::feed:0ff"
        Description = "Fast Russian DNS"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "public")
    }
    "Yandex DNS Safe" = @{
        Primary = "77.88.8.88"
        Secondary = "77.88.8.2"
        PrimaryV6 = "2a02:6b8::feed:bad"
        SecondaryV6 = "2a02:6b8:0:1::feed:bad"
        Description = "Yandex with threat protection"
        Category = "Security"
        Capabilities = @("ipv4", "ipv6", "security")
    }
    "Yandex DNS Family" = @{
        Primary = "77.88.8.7"
        Secondary = "77.88.8.3"
        PrimaryV6 = "2a02:6b8::feed:a11"
        SecondaryV6 = "2a02:6b8:0:1::feed:a11"
        Description = "Yandex family filter"
        Category = "Family"
        Capabilities = @("ipv4", "ipv6", "family")
    }
    "NextDNS" = @{
        Primary = "45.90.28.0"
        Secondary = "45.90.30.0"
        Account = "nextdns"
        Note = "Enter your NextDNS configuration ID under Account-specific endpoints. Plain IPv4 only uses your settings once you link your IP in NextDNS. DoH, DoT and IPv6 carry the ID."
        Description = "Customizable cloud DNS that uses your own NextDNS configuration ID"
        Category = "Privacy"
        Capabilities = @("ipv4", "privacy")
    }
    "Control D" = @{
        Primary = "76.76.2.0"
        Secondary = "76.76.10.0"
        PrimaryV6 = "2606:1a40::"
        SecondaryV6 = "2606:1a40:1::"
        DoHTemplate = "https://freedns.controld.com/p0"
        DoTHost = "p0.freedns.controld.com:853"
        DoQUpstream = "quic://p0.freedns.controld.com"
        Description = "Customizable DNS service"
        Category = "Privacy"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "doq", "privacy")
    }
    "LibreDNS" = @{
        Primary = "1"
        PrimaryV6 = "2"
        DoHTemplate = "https://doh.libredns.gr/dns-query"
        DoTHost = "dot.libredns.gr:853"
        Description = "OpenNIC DNS, no logging"
        Category = "Privacy"
        Capabilities = @("ipv4", "ipv6", "doh", "dot", "encrypted-only", "privacy")
    }
    "Hurricane Electric" = @{
        Primary = "7"
        PrimaryV6 = "2"
        Description = "IPv6-focused DNS"
        Category = "Public"
        Capabilities = @("ipv4", "ipv6", "public")
    }
    "Level3 DNS" = @{
        Primary = "4.2.2.1"
        Secondary = "4.2.2.2"
        Description = "Legacy enterprise DNS"
        Category = "Public"
        Capabilities = @("ipv4", "public")
    }
    "SafeDNS" = @{
        Primary = "195.46.39.39"
        Secondary = "195.46.39.40"
        Description = "Cloud-based filtering DNS"
        Category = "Security"
        Capabilities = @("ipv4", "security")
    }
    "Dyn DNS" = @{
        Primary = "216.146.35.35"
        Secondary = "216.146.36.36"
        Description = "Oracle Dyn DNS service"
        Category = "Public"
        Capabilities = @("ipv4", "public")
    }
}

function ConvertFrom-StringResourceDocument {
    param(
        $ResourceDocument,
        [string]$Path = ""
    )

    $messages = New-Object System.Collections.Generic.List[string]
    $strings = [ordered]@{}

    if ($null -eq $ResourceDocument) {
        $messages.Add("Resource document is empty.")
    } elseif ($null -eq $ResourceDocument.strings) {
        $messages.Add("Resource document must contain a strings object.")
    } else {
        foreach ($property in $ResourceDocument.strings.PSObject.Properties) {
            $key = [string]$property.Name
            $value = $property.Value

            if ([string]::IsNullOrWhiteSpace($key)) {
                $messages.Add("Resource key cannot be blank.")
                continue
            }
            if ($null -eq $value) {
                $messages.Add("Resource key '$key' cannot be null.")
                continue
            }

            $strings[$key] = [string]$value
        }
    }

    return [pscustomobject]@{
        IsValid = ($messages.Count -eq 0)
        Strings = $strings
        Message = ($messages -join " ")
        Path = $Path
    }
}

function Read-StringResourceFile {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{
            IsValid = $false
            Strings = [ordered]@{}
            Message = "Resource file was not found: $Path"
            Path = $Path
        }
    }

    try {
        $resourceDocument = Get-Content -Raw -LiteralPath $Path -Encoding UTF8 | ConvertFrom-Json
        return ConvertFrom-StringResourceDocument -ResourceDocument $resourceDocument -Path $Path
    } catch {
        return [pscustomobject]@{
            IsValid = $false
            Strings = [ordered]@{}
            Message = $_.Exception.Message
            Path = $Path
        }
    }
}

function ConvertTo-SettingsBoolean {
    param(
        $Value,
        [bool]$DefaultValue = $false
    )

    if ($null -eq $Value) { return $DefaultValue }
    if ($Value -is [bool]) { return [bool]$Value }

    $text = ([string]$Value).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return $DefaultValue }
    if ($text -match '^(1|true|yes|on|enabled)$') { return $true }
    if ($text -match '^(0|false|no|off|disabled)$') { return $false }

    return $DefaultValue
}

function Test-HttpsEndpointUri {
    param([string]$Uri)

    if ([string]::IsNullOrWhiteSpace($Uri)) { return $false }

    $parsedUri = $null
    if (-not [System.Uri]::TryCreate($Uri.Trim(), [System.UriKind]::Absolute, [ref]$parsedUri)) {
        return $false
    }

    return ($parsedUri.Scheme -eq [System.Uri]::UriSchemeHttps)
}

function Get-PublicIpEndpointList {
    return @(
        "https://api.ipify.org",
        "https://icanhazip.com"
    )
}

function Get-SpeedTestEndpointCatalog {
    return @(
        [pscustomobject]@{ Name = "Cloudflare 1 MB (HTTPS)"; Url = "https://speed.cloudflare.com/__down?bytes=1048576" },
        [pscustomobject]@{ Name = "OVH 1 MB (HTTPS)"; Url = "https://proof.ovh.net/files/1Mb.dat" }
    )
}

function Resolve-SpeedTestEndpoint {
    param([string]$Endpoint)

    $catalog = @(Get-SpeedTestEndpointCatalog)
    $fallback = $catalog[0]
    if ([string]::IsNullOrWhiteSpace($Endpoint)) { return $fallback }

    foreach ($entry in $catalog) {
        if ($entry.Url -eq $Endpoint -or $entry.Name -eq $Endpoint) {
            if (Test-HttpsEndpointUri -Uri $entry.Url) { return $entry }
        }
    }

    return $fallback
}

function Get-LocalizedMessageTable {
    # Status and dialog text is written in English in the code. en-US.json keeps those
    # templates under text.* keys and a locale file translates them, so the display layer
    # can swap a finished English message for the locale's wording.
    param([hashtable]$Strings, [hashtable]$DefaultStrings)

    $exact = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    $patterns = New-Object System.Collections.ArrayList
    foreach ($key in @($DefaultStrings.Keys)) {
        if (-not ([string]$key).StartsWith('text.')) { continue }
        $english = [string]$DefaultStrings[$key]
        $translated = [string]$Strings[$key]
        if ([string]::IsNullOrEmpty($english) -or [string]::IsNullOrEmpty($translated) -or $translated -ceq $english) { continue }

        if ($english -notmatch '\{\d+\}') {
            $exact[$english.Replace('{{', '{').Replace('}}', '}')] = $translated.Replace('{{', '{').Replace('}}', '}')
            continue
        }

        # One lazy capture per placeholder, anchored at both ends.
        $builder = New-Object System.Text.StringBuilder
        [void]$builder.Append('^')
        $captured = @{}
        $literalLength = 0
        $position = 0
        foreach ($token in [regex]::Matches($english, '\{\{|\}\}|\{(\d+)\}')) {
            $literal = $english.Substring($position, $token.Index - $position)
            [void]$builder.Append([regex]::Escape($literal))
            $literalLength += $literal.Length
            if ($token.Value -eq '{{') {
                [void]$builder.Append('\{'); $literalLength++
            } elseif ($token.Value -eq '}}') {
                [void]$builder.Append('\}'); $literalLength++
            } else {
                $groupName = 'p' + $token.Groups[1].Value
                if ($captured.ContainsKey($groupName)) {
                    [void]$builder.Append('\k<' + $groupName + '>')
                } else {
                    [void]$builder.Append('(?<' + $groupName + '>.*?)')
                    $captured[$groupName] = $true
                }
            }
            $position = $token.Index + $token.Length
        }
        $rest = $english.Substring($position)
        [void]$builder.Append([regex]::Escape($rest))
        $literalLength += $rest.Length
        [void]$builder.Append('$')

        [void]$patterns.Add([pscustomobject]@{
            Regex = New-Object System.Text.RegularExpressions.Regex($builder.ToString(), [System.Text.RegularExpressions.RegexOptions]::Singleline)
            Translation = $translated
            LiteralLength = $literalLength
        })
    }

    # The template with the most fixed text wins, so "{0} failed; restore failed" beats "{0} failed".
    $ordered = @($patterns.ToArray() | Sort-Object -Property LiteralLength -Descending)
    return [pscustomobject]@{ Exact = $exact; Patterns = $ordered }
}

function ConvertTo-LocalizedMessage {
    param([string]$Text, $Table = $script:LocalizedMessageTable)

    if ($null -eq $Table -or [string]::IsNullOrEmpty($Text)) { return $Text }

    $exactText = $null
    if ($Table.Exact.TryGetValue($Text, [ref]$exactText)) { return $exactText }

    foreach ($pattern in $Table.Patterns) {
        $found = $pattern.Regex.Match($Text)
        if (-not $found.Success) { continue }
        $evaluator = [System.Text.RegularExpressions.MatchEvaluator]{
            param($token)
            if ($token.Value -eq '{{') { return '{' }
            if ($token.Value -eq '}}') { return '}' }
            $group = $found.Groups['p' + $token.Groups[1].Value]
            if ($group.Success) { return $group.Value }
            return $token.Value
        }
        return [regex]::Replace($pattern.Translation, '\{\{|\}\}|\{(\d+)\}', $evaluator)
    }

    return $Text
}

function Initialize-StringResources {
    param([string]$Locale = $script:UiLocale)

    $script:StringResources = @{}
    $script:DefaultStringResources = @{}
    $script:LocalizationMissingKeys = @()
    $script:LocalizedMessageTable = $null

    $defaultPath = Join-Path $script:StringsPath "$($script:DefaultLocale).json"
    $defaultResult = Read-StringResourceFile -Path $defaultPath
    if (-not $defaultResult.IsValid) {
        $script:LocalizationStatus = "Using embedded English UI text. $($defaultResult.Message)"
        return $defaultResult
    }

    foreach ($key in $defaultResult.Strings.Keys) {
        $script:StringResources[$key] = $defaultResult.Strings[$key]
        $script:DefaultStringResources[$key] = $defaultResult.Strings[$key]
    }

    $requestedLocale = if ([string]::IsNullOrWhiteSpace($Locale)) { $script:DefaultLocale } else { $Locale.Trim() }
    if ($requestedLocale -notmatch '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$') {
        $script:LocalizationStatus = "Invalid locale '$requestedLocale'; using $($script:DefaultLocale)."
        return $defaultResult
    }

    if ($requestedLocale -ne $script:DefaultLocale) {
        $localePath = Join-Path $script:StringsPath "$requestedLocale.json"
        $localeResult = Read-StringResourceFile -Path $localePath
        if ($localeResult.IsValid) {
            foreach ($key in $localeResult.Strings.Keys) {
                $script:StringResources[$key] = $localeResult.Strings[$key]
            }
            $script:LocalizedMessageTable = Get-LocalizedMessageTable -Strings $script:StringResources -DefaultStrings $script:DefaultStringResources

            $missingKeys = @($defaultResult.Strings.Keys | Where-Object { -not $localeResult.Strings.Contains($_) })
            $script:LocalizationMissingKeys = $missingKeys
            if ($missingKeys.Count -gt 0) {
                $script:LocalizationStatus = "Loaded $requestedLocale with $($missingKeys.Count) fallback string(s)."
            } else {
                $script:LocalizationStatus = "Loaded $requestedLocale UI strings."
            }
        } else {
            $script:LocalizationStatus = "Could not load $requestedLocale; using $($script:DefaultLocale). $($localeResult.Message)"
        }
    } else {
        $script:LocalizationStatus = "Loaded $($script:DefaultLocale) UI strings."
    }

    return [pscustomobject]@{
        IsValid = $true
        Strings = $script:StringResources
        Message = $script:LocalizationStatus
        Path = $defaultPath
    }
}

function Get-UiString {
    param(
        [string]$Key,
        [string]$DefaultValue = ""
    )

    if (-not [string]::IsNullOrWhiteSpace($Key) -and $null -ne $script:StringResources -and $script:StringResources.ContainsKey($Key)) {
        return [string]$script:StringResources[$Key]
    }

    return $DefaultValue
}

function Invoke-XamlLocalization {
    param([xml]$XamlDocument)

    if ($null -eq $XamlDocument -or $script:DefaultStringResources.Count -eq 0) { return }

    $textToKey = @{}
    foreach ($key in $script:DefaultStringResources.Keys) {
        # text.* entries translate status and dialog messages, never XAML labels.
        if (([string]$key).StartsWith('text.')) { continue }
        $defaultText = [string]$script:DefaultStringResources[$key]
        if ([string]::IsNullOrEmpty($defaultText)) { continue }
        if (-not $textToKey.ContainsKey($defaultText)) {
            $textToKey[$defaultText] = $key
        }
    }

    $attributes = @("Title", "Header", "Content", "Text")
    $nodes = $XamlDocument.SelectNodes("//*[@Title or @Header or @Content or @Text]")
    foreach ($node in $nodes) {
        foreach ($attributeName in $attributes) {
            if (-not $node.HasAttribute($attributeName)) { continue }

            $currentValue = $node.GetAttribute($attributeName)
            if (-not $textToKey.ContainsKey($currentValue)) { continue }

            $key = $textToKey[$currentValue]
            $node.SetAttribute($attributeName, (Get-UiString -Key $key -DefaultValue $currentValue))
        }
    }
}

function Apply-Localization {
    if ($script:txtFooterStatus) {
        $footerFormat = Get-UiString -Key "footer.adminStatusFormat" -DefaultValue "NetForge v{0} | Running as Administrator"
        $script:txtFooterStatus.Text = $footerFormat -f $script:AppVersion
    }
}

