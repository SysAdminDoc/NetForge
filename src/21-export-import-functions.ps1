# ============================================================================
# EXPORT/IMPORT FUNCTIONS
# ============================================================================
function New-DiagnosticsRedactionReport {
    param([bool]$PrivacyMode = $true)

    return [ordered]@{
        PrivacyMode = [bool]$PrivacyMode
        Categories = [ordered]@{
            WebhookUrls = 0
            ProxyServers = 0
            MappedDrivePaths = 0
            SSIDs = 0
            GatewayMacs = 0
            NetworkIds = 0
            LocalPaths = 0
            AdapterNames = 0
            HostNames = 0
            ProfileNames = 0
        }
        Files = @()
    }
}

function Add-DiagnosticsRedactionCount {
    param(
        [System.Collections.IDictionary]$Report,
        [string]$Category,
        [int]$Count
    )

    if ($null -eq $Report -or [string]::IsNullOrWhiteSpace($Category) -or $Count -le 0) { return }
    if (-not $Report.Categories.Contains($Category)) {
        $Report.Categories[$Category] = 0
    }
    $Report.Categories[$Category] = [int]$Report.Categories[$Category] + $Count
}

function Add-DiagnosticsRedactionFile {
    param(
        [System.Collections.IDictionary]$Report,
        [string]$Path,
        [string]$Kind,
        [bool]$Redacted
    )

    if ($null -eq $Report) { return }
    $Report.Files = @($Report.Files) + [pscustomobject]@{
        Path = [string]$Path
        Kind = [string]$Kind
        Redacted = [bool]$Redacted
    }
}

function Add-DiagnosticsValue {
    param(
        [System.Collections.Generic.List[string]]$List,
        [AllowEmptyString()][string]$Value
    )

    $text = ([string]$Value).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return }
    if (-not $List.Contains($text)) {
        [void]$List.Add($text)
    }
}

function Get-DiagnosticsProxyTokens {
    param([string]$ProxyServer)

    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($part in (([string]$ProxyServer) -split '[;,\s]')) {
        $text = $part.Trim()
        if ([string]::IsNullOrWhiteSpace($text) -or $text -eq "<local>") { continue }
        Add-DiagnosticsValue -List $tokens -Value $text
        Add-DiagnosticsValue -List $tokens -Value $text.TrimStart("*", ".")

        $withoutScheme = $text -replace '^[A-Za-z]+=', '' -replace '^[A-Za-z][A-Za-z0-9+\-.]*://', ''
        $proxyHost = ($withoutScheme -split '/')[0]
        if ($proxyHost -match '^\[(.+?)\](?::\d+)?$') {
            Add-DiagnosticsValue -List $tokens -Value $Matches[1]
        } elseif ($proxyHost -match '^([^:]+)(?::\d+)?$') {
            Add-DiagnosticsValue -List $tokens -Value $Matches[1]
        }
    }

    return @($tokens)
}

function Test-IPAddressText {
    # An address on its own, or with a port or prefix length.
    param([string]$Text)

    $address = $null
    $bare = $Text -replace '/\d+$' -replace '^\[(.+)\](?::\d+)?$', '$1' -replace '^([\d.]+):\d+$', '$1'
    return $bare -match '[.:].*[.:]' -and [System.Net.IPAddress]::TryParse($bare, [ref]$address)
}

function Get-DiagnosticsLogNameRules {
    # Logs can name hosts, networks and profiles that are saved nowhere, so these go by the words around them.
    return @(
        [pscustomobject]@{ Category = "HostNames"; Replacement = "[redacted-host]"; Pattern = '(?<=\b(?:Target|Host)=)(?![A-Z]:\\)[^;\t\r\n]+' }
        [pscustomobject]@{ Category = "HostNames"; Replacement = "[redacted-host]"; Pattern = '(?m)(?<=\b(?:Pinging|ping test to|ping running to|traceroute to|trace running to|histogram to|histogram complete for|DNS lookup for|NSLookup for|RDAP lookup for|open on) )\S+?(?=\.{3}|\s|$)' }
        [pscustomobject]@{ Category = "HostNames"; Replacement = "[redacted-host]"; Pattern = '(?m)(?<=\b(?:Hosts group|hostname) '')[^\t\r\n]+(?='')|(?<=\bstaged for group ).+$' }
        [pscustomobject]@{ Category = "SSIDs"; Replacement = "[redacted-ssid]"; Pattern = '(?m)(?<=\bSignature=\d*\|).+(?=\|[^|\n]*\|[^|\n]*$)' }
        [pscustomobject]@{ Category = "SSIDs"; Replacement = "[redacted-ssid]"; Pattern = '(?<=\b(?:network|request sent for) '')[^\t\r\n]+(?='')' }
        [pscustomobject]@{ Category = "SSIDs"; Replacement = "[redacted-ssid]"; Pattern = '(?<=\bProfile )(?!["''=])\S.*?(?= is added on interface)' }
        [pscustomobject]@{ Category = "ProfileNames"; Replacement = "[redacted-profile]"; Pattern = '(?m)(?<=\bAvailable profiles: )(?!none\.\s*$).+(?=\.\s*$)' }
        [pscustomobject]@{ Category = "ProfileNames"; Replacement = "[redacted-profile]"; Pattern = '(?<=\b(?:Profile|Applying|Skipped)=)[^;\t\r\n]+' }
        [pscustomobject]@{ Category = "ProfileNames"; Replacement = "[redacted-profile]"; Pattern = '(?<=\bprofile '')[^\t\r\n]+(?='')' }
        [pscustomobject]@{ Category = "ProfileNames"; Replacement = "[redacted-profile]"; Pattern = '(?<=\bprofile ")[^"\t\r\n]+(?=")' }
    )
}

function Get-DiagnosticsRedactionValues {
    param(
        [string[]]$LogText = @(),
        [object[]]$Profiles = @(),
        [object[]]$Adapter = @(),
        $Snapshot = $null,
        [string]$ConfigPath = "",
        [string]$ProfilesPath = "",
        [string]$LogsPath = "",
        [string]$DestinationPath = ""
    )

    $lists = @{}
    foreach ($name in "ProxyServers", "SharePaths", "HostNames", "SSIDs", "GatewayMacs", "NetworkIds", "LocalPaths", "AdapterNames", "ProfileNames") {
        $lists[$name] = New-Object System.Collections.Generic.List[string]
    }

    $proxyTexts = @()
    $drives = @()
    foreach ($profile in @($Profiles | Where-Object { $_ })) {
        $proxyTexts += Get-ProfileProperty -ProfileData $profile -Name "ProxyServer" -DefaultValue ""
        $proxyTexts += Get-ProfileProperty -ProfileData $profile -Name "ProxyBypass" -DefaultValue ""
        $drives += @(Get-ProfileProperty -ProfileData $profile -Name "MappedDrives" -DefaultValue @())
        Add-DiagnosticsValue -List $lists.ProfileNames -Value ([string](Get-ProfileProperty -ProfileData $profile -Name "Name" -DefaultValue ""))
        Add-DiagnosticsValue -List $lists.SSIDs -Value ([string](Get-ProfileProperty -ProfileData $profile -Name "MatchSSID" -DefaultValue ""))
        Add-DiagnosticsValue -List $lists.GatewayMacs -Value ([string](Get-ProfileProperty -ProfileData $profile -Name "MatchGatewayMac" -DefaultValue ""))
        Add-DiagnosticsValue -List $lists.NetworkIds -Value ([string](Get-ProfileProperty -ProfileData $profile -Name "MatchNetworkId" -DefaultValue ""))
    }
    if ($Snapshot -and $Snapshot.Environment) {
        $proxyTexts += $Snapshot.Environment.Proxy.Server
        $proxyTexts += $Snapshot.Environment.Proxy.Bypass
        $drives += @($Snapshot.Environment.MappedDrives)
    }

    foreach ($proxyText in $proxyTexts) {
        foreach ($token in @(Get-DiagnosticsProxyTokens -ProxyServer ([string]$proxyText))) {
            Add-DiagnosticsValue -List $lists.ProxyServers -Value $token
        }
    }
    foreach ($drive in @($drives | Where-Object { $_ })) {
        $remotePath = [string](Get-ProfileProperty -ProfileData $drive -Name "RemotePath" -DefaultValue "")
        Add-DiagnosticsValue -List $lists.SharePaths -Value $remotePath
        Add-DiagnosticsValue -List $lists.HostNames -Value ($remotePath.TrimStart("\") -split "\\")[0]
    }
    foreach ($item in @($Adapter | Where-Object { $_ })) {
        foreach ($propertyName in "Name", "InterfaceAlias", "InterfaceDescription") {
            Add-DiagnosticsValue -List $lists.AdapterNames -Value ([string](Get-ProfileProperty -ProfileData $item -Name $propertyName -DefaultValue ""))
        }
        Add-DiagnosticsValue -List $lists.GatewayMacs -Value ([string](Get-ProfileProperty -ProfileData $item -Name "MacAddress" -DefaultValue ""))
    }
    foreach ($path in $ConfigPath, $ProfilesPath, $LogsPath, $DestinationPath) {
        Add-DiagnosticsValue -List $lists.LocalPaths -Value $path
    }

    # A name found once in the logs is then replaced everywhere, error messages included.
    foreach ($rule in Get-DiagnosticsLogNameRules) {
        foreach ($text in @($LogText | Where-Object { $_ })) {
            foreach ($match in [regex]::Matches($text, $rule.Pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                if ($rule.Category -eq "HostNames" -and (Test-IPAddressText -Text $match.Value)) { continue }
                Add-DiagnosticsValue -List $lists[$rule.Category] -Value $match.Value
                if ($rule.Category -eq "ProfileNames") {
                    # Several profiles are logged as one list.
                    foreach ($name in $match.Value -split ', ') { Add-DiagnosticsValue -List $lists.ProfileNames -Value $name }
                }
            }
        }
    }

    # Longest first, so a value that contains another one is replaced whole.
    $sorted = [ordered]@{}
    foreach ($name in $lists.Keys) {
        $sorted[$name] = @($lists[$name] | Sort-Object Length -Descending)
    }
    $sorted.Rules = @(Get-DiagnosticsRedactionRules -Values ([pscustomobject]$sorted))
    return [pscustomobject]$sorted
}

function Get-DiagnosticsRedactionRules {
    param($Values)

    # Up to the next field or quote. Names can hold spaces, and an apostrophe before a letter.
    $pathEnd = '(?:(?! \w+=)(?:[^\t\r\n;:"''|<>]|''(?=\p{L})))+'
    $rules = New-Object System.Collections.Generic.List[object]
    $addRule = {
        param($Category, $Pattern, $Replacement)
        $rules.Add([pscustomobject]@{ Category = $Category; Pattern = $Pattern; Replacement = $Replacement })
    }
    $addValues = {
        param($Category, $Known, $Replacement, $MinimumLength = 1)
        foreach ($value in @($Known | Where-Object { $_ -and $_.Length -ge $MinimumLength })) {
            & $addRule $Category "(?<![\p{L}\p{N}])$([regex]::Escape($value))(?![\p{L}\p{N}])" $Replacement
        }
    }

    & $addRule "WebhookUrls" 'https://(?:discord(?:app)?\.com)/api/webhooks/\d+/[A-Za-z0-9._-]+' 'https://discord.com/api/webhooks/[redacted]'
    & $addValues "ProxyServers" $Values.ProxyServers '[redacted-proxy]'
    & $addValues "MappedDrivePaths" $Values.SharePaths '\\[redacted-host]\[redacted-share]'
    & $addRule "MappedDrivePaths" "\\\\(?!\[redacted-host\]\\\[redacted-share\](?!\\))[^\\\s`"']+\\$pathEnd" '\\[redacted-host]\[redacted-share]'
    & $addValues "HostNames" $Values.HostNames '[redacted-host]' 2
    foreach ($rule in Get-DiagnosticsLogNameRules) { & $addRule $rule.Category $rule.Pattern $rule.Replacement }
    & $addValues "SSIDs" $Values.SSIDs '[redacted-ssid]'
    & $addValues "GatewayMacs" $Values.GatewayMacs '[redacted-mac]'
    & $addValues "NetworkIds" $Values.NetworkIds '[redacted-network-id]'
    & $addRule "GatewayMacs" '\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b|(?<!hash )\b[0-9a-f]{12}\b' '[redacted-mac]'
    & $addRule "LocalPaths" "(?<![\p{L}\p{N}])[A-Z]:\\(?!Windows\\|Program Files)$pathEnd" '[redacted-path]'
    & $addValues "LocalPaths" $Values.LocalPaths '[redacted-path]'
    & $addValues "AdapterNames" $Values.AdapterNames '[redacted-adapter]'
    & $addValues "ProfileNames" $Values.ProfileNames '[redacted-profile]' 3
    return $rules.ToArray()
}

function ConvertTo-DiagnosticsRedactedText {
    param(
        [AllowEmptyString()][string]$Text,
        $Values,
        [System.Collections.IDictionary]$Report,
        [bool]$PrivacyMode = $true
    )

    $result = [string]$Text
    if (-not $PrivacyMode) { return $result }

    foreach ($rule in $Values.Rules) {
        $found = @([regex]::Matches($result, $rule.Pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase) | ForEach-Object { $_.Value })
        $replacement = $rule.Replacement
        if ($rule.Category -eq "HostNames") {
            # The export says that IP addresses stay in.
            $found = @($found | Where-Object { -not (Test-IPAddressText -Text $_) })
            $replacement = [System.Text.RegularExpressions.MatchEvaluator]{
                param($match)
                if (Test-IPAddressText -Text $match.Value) { $match.Value } else { $rule.Replacement }
            }
        }
        if ($found.Count -eq 0) { continue }
        Add-DiagnosticsRedactionCount -Report $Report -Category $rule.Category -Count $found.Count
        $result = [regex]::Replace($result, $rule.Pattern, $replacement, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    return $result
}

# Works on the values before they become JSON. Replacing text inside JSON breaks its escapes.
function ConvertTo-DiagnosticsRedactedObject {
    param(
        $InputObject,
        $Values,
        [System.Collections.IDictionary]$Report,
        [string]$FieldName = ""
    )

    if ($null -eq $InputObject -or $InputObject -is [System.ValueType]) { return $InputObject }

    if ($InputObject -is [string]) {
        $category = switch -Regex ($FieldName) {
            '^(ProxyServer|ProxyBypass|ProxyBypassList|Server|Bypass)$' { "ProxyServers" }
            '^(MatchSSID|SSID)$' { "SSIDs" }
            '^(MatchGatewayMac|GatewayMac|MacAddress)$' { "GatewayMacs" }
            '^(MatchNetworkId|NetworkId)$' { "NetworkIds" }
            '^RemotePath$' { "MappedDrivePaths" }
        }
        if (-not $category -or [string]::IsNullOrWhiteSpace($InputObject)) {
            return ConvertTo-DiagnosticsRedactedText -Text $InputObject -Values $Values -Report $Report
        }
        Add-DiagnosticsRedactionCount -Report $Report -Category $category -Count 1
        return @{
            ProxyServers = "[redacted-proxy]"
            SSIDs = "[redacted-ssid]"
            GatewayMacs = "[redacted-mac]"
            NetworkIds = "[redacted-network-id]"
            MappedDrivePaths = "\\[redacted-host]\[redacted-share]"
        }[$category]
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in @($InputObject.Keys)) {
            $copy[[string]$key] = ConvertTo-DiagnosticsRedactedObject -InputObject $InputObject[$key] -Values $Values -Report $Report -FieldName ([string]$key)
        }
        return $copy
    }

    if ($InputObject -is [System.Collections.IEnumerable]) {
        $items = foreach ($item in $InputObject) {
            ConvertTo-DiagnosticsRedactedObject -InputObject $item -Values $Values -Report $Report -FieldName $FieldName
        }
        return , @($items)
    }

    $copy = [ordered]@{}
    foreach ($property in $InputObject.PSObject.Properties) {
        $copy[$property.Name] = ConvertTo-DiagnosticsRedactedObject -InputObject $property.Value -Values $Values -Report $Report -FieldName $property.Name
    }
    return [pscustomobject]$copy
}

function ConvertTo-DiagnosticsRedactedProfile {
    param(
        $ProfileData,
        $Values,
        [System.Collections.IDictionary]$Report
    )

    $copy = ConvertTo-DiagnosticsRedactedObject -InputObject $ProfileData -Values $Values -Report $Report
    if ($copy.PSObject.Properties["Name"]) { $copy.Name = "[redacted-profile]" }
    return $copy
}

function New-DiagnosticsExportManifest {
    param(
        [string]$DestinationPath,
        [bool]$PrivacyMode,
        [object[]]$LogFiles = @(),
        [object[]]$ProfileFiles = @()
    )

    return [ordered]@{
        Version = $script:AppVersion
        GeneratedAt = (Get-Date).ToString("o")
        Destination = [System.IO.Path]::GetFileName($DestinationPath)
        PrivacyMode = [bool]$PrivacyMode
        Includes = @(
            [pscustomobject]@{ Name = "adapter-state.json"; Count = 1; Redacted = [bool]$PrivacyMode },
            [pscustomobject]@{ Name = "Logs"; Count = @($LogFiles).Count; Redacted = [bool]$PrivacyMode },
            [pscustomobject]@{ Name = "Profiles"; Count = @($ProfileFiles).Count; Redacted = [bool]$PrivacyMode },
            [pscustomobject]@{ Name = "redaction-report.json"; Count = 1; Redacted = $false }
        )
        RedactionCategories = @("WebhookUrls", "ProxyServers", "MappedDrivePaths", "SSIDs", "GatewayMacs", "NetworkIds", "LocalPaths", "AdapterNames", "HostNames", "ProfileNames")
    }
}

function Format-DiagnosticsExportPreview {
    param($Manifest)

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Diagnostics export preview") | Out-Null
    $sb.AppendLine("==========================") | Out-Null
    $sb.AppendLine("Destination: $($Manifest.Destination)") | Out-Null
    $sb.AppendLine("Privacy mode: $($Manifest.PrivacyMode)") | Out-Null
    foreach ($item in @($Manifest.Includes)) {
        $sb.AppendLine(("{0}: {1} item(s), redacted={2}" -f $item.Name, $item.Count, $item.Redacted)) | Out-Null
    }
    return $sb.ToString()
}

function Write-DiagnosticsArchive {
    param(
        [string]$DestinationPath,
        [bool]$PrivacyMode
    )

    $tempRoot = Join-Path $env:TEMP "NetForgeDiag-$([guid]::NewGuid().ToString('N'))"
    try {
        $logsTarget = Join-Path $tempRoot "Logs"
        $profilesTarget = Join-Path $tempRoot "Profiles"
        New-Item -Path $logsTarget -ItemType Directory -Force | Out-Null
        New-Item -Path $profilesTarget -ItemType Directory -Force | Out-Null

        $adapter = Get-SelectedAdapter
        $profiles = @(Get-Profiles)
        $logFiles = @()
        if (Test-Path -LiteralPath $script:LogsPath) {
            $logFiles = @(Get-ChildItem -LiteralPath $script:LogsPath -File -ErrorAction SilentlyContinue)
        }

        $logTexts = @{}
        foreach ($logFile in $logFiles) {
            $logTexts[$logFile.Name] = [string](Get-Content -Raw -LiteralPath $logFile.FullName -Encoding UTF8 -ErrorAction SilentlyContinue)
        }

        # Read here instead of taken from Get-Profiles, which leaves out files it can't validate.
        $profileFiles = @()
        if (Test-Path -LiteralPath $script:ProfilesPath) {
            $profileFiles = @(Get-ChildItem -LiteralPath $script:ProfilesPath -Filter "*.json" -File -ErrorAction SilentlyContinue | ForEach-Object {
                $text = try { Read-TextFile -Path $_.FullName } catch { "" }
                $parsed = try { $text | ConvertFrom-Json } catch { $null }
                [pscustomobject]@{ FileName = $_.Name; BaseName = $_.BaseName; Text = $text; Data = $parsed }
            })
        }

        $adapterSnapshot = $null
        if ($adapter) {
            try {
                $adapterSnapshot = Get-AdapterNetworkSnapshot -Adapter $adapter -Reason "Diagnostics export"
            } catch {
                $adapterSnapshot = [pscustomobject]@{ Error = $_.Exception.Message }
            }
        }

        $state = [ordered]@{
            ExportedAt = (Get-Date).ToString("o")
            Version = $script:AppVersion
            ConfigPath = $script:ConfigPath
            ProfilesPath = $script:ProfilesPath
            LogsPath = $script:LogsPath
            SelectedAdapter = if ($adapter) { $adapter | Select-Object Name, InterfaceDescription, ifIndex, Status, MacAddress, LinkSpeed } else { $null }
            AdapterSnapshot = $adapterSnapshot
            Profiles = $profiles
            RecentProfileLoadWarnings = $script:LastProfileLoadWarnings
        }

        $report = New-DiagnosticsRedactionReport -PrivacyMode:$PrivacyMode
        $values = $null
        if ($PrivacyMode) {
            $knownProfiles = @($profileFiles | ForEach-Object { $_.Data; [pscustomobject]@{ Name = $_.BaseName } })
            $values = Get-DiagnosticsRedactionValues -LogText @($logTexts.Values) -Profiles $knownProfiles -Adapter (@($adapter) + @(Get-CachedNetAdapterList)) -Snapshot $adapterSnapshot -ConfigPath $script:ConfigPath -ProfilesPath $script:ProfilesPath -LogsPath $script:LogsPath -DestinationPath $DestinationPath
            $state = ConvertTo-DiagnosticsRedactedObject -InputObject $state -Values $values -Report $report
            $state.Profiles = @($profiles | ForEach-Object { ConvertTo-DiagnosticsRedactedProfile -ProfileData $_ -Values $values -Report $report })
        }

        $manifest = New-DiagnosticsExportManifest -DestinationPath $DestinationPath -PrivacyMode:$PrivacyMode -LogFiles $logFiles -ProfileFiles $profileFiles
        if ($PrivacyMode) { $manifest.Destination = ConvertTo-DiagnosticsRedactedText -Text $manifest.Destination -Values $values }
        if ($script:txtDiagOutput) {
            Set-DiagOutput (Format-DiagnosticsExportPreview -Manifest $manifest)
        }
        $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tempRoot "preview-manifest.json") -Encoding UTF8

        foreach ($logFile in $logFiles) {
            ConvertTo-DiagnosticsRedactedText -Text $logTexts[$logFile.Name] -Values $values -Report $report -PrivacyMode:$PrivacyMode | Set-Content -LiteralPath (Join-Path $logsTarget $logFile.Name) -Encoding UTF8
            Add-DiagnosticsRedactionFile -Report $report -Path "Logs/$($logFile.Name)" -Kind "Log" -Redacted:$PrivacyMode
        }

        $profileNumber = 0
        foreach ($profileFile in $profileFiles) {
            $profileNumber++
            $fileName = $profileFile.FileName
            $text = $profileFile.Text
            if ($PrivacyMode) {
                # The file name is the profile name.
                $fileName = "profile-{0:d2}.json" -f $profileNumber
                $content = if ($profileFile.Data) {
                    ConvertTo-DiagnosticsRedactedProfile -ProfileData $profileFile.Data -Values $values -Report $report
                } else {
                    [pscustomobject]@{ Error = "This profile isn't valid JSON, so its text was left out." }
                }
                $text = ConvertTo-Json -InputObject $content -Depth 10
            }
            Set-Content -LiteralPath (Join-Path $profilesTarget $fileName) -Value $text -Encoding UTF8
            Add-DiagnosticsRedactionFile -Report $report -Path "Profiles/$fileName" -Kind "Profile" -Redacted:$PrivacyMode
        }

        ConvertTo-Json -InputObject $state -Depth 10 | Set-Content -LiteralPath (Join-Path $tempRoot "adapter-state.json") -Encoding UTF8
        Add-DiagnosticsRedactionFile -Report $report -Path "adapter-state.json" -Kind "State" -Redacted:$PrivacyMode
        $report["GeneratedAt"] = (Get-Date).ToString("o")
        $report["Version"] = $script:AppVersion
        $report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tempRoot "redaction-report.json") -Encoding UTF8

        if (Test-Path -LiteralPath $DestinationPath) {
            Remove-Item -LiteralPath $DestinationPath -Force
        }
        Compress-Archive -Path (Join-Path $tempRoot "*") -DestinationPath $DestinationPath -Force
        return [pscustomobject]@{ Logs = $logFiles.Count; Profiles = $profileFiles.Count }
    } finally {
        if ((Test-Path -LiteralPath $tempRoot) -and $tempRoot.StartsWith($env:TEMP, [System.StringComparison]::OrdinalIgnoreCase)) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Export-DiagnosticsBundle {
    $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
    $saveDialog.Filter = "Zip Files (*.zip)|*.zip"
    $saveDialog.FileName = "NetForge_Diagnostics_$(Get-Date -Format 'yyyyMMdd_HHmmss').zip"
    $saveDialog.Title = "Export Diagnostics"

    if ($saveDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $privacyMode = [bool]$script:chkDiagnosticsPrivacyMode.IsChecked
    try {
        Write-OperationLog -Action "Export diagnostics" -Result "Started" -Detail $saveDialog.FileName
        $written = Write-DiagnosticsArchive -DestinationPath $saveDialog.FileName -PrivacyMode:$privacyMode
        Write-OperationLog -Action "Export diagnostics" -Result "Succeeded" -Detail "Path=$($saveDialog.FileName); PrivacyMode=$privacyMode; Logs=$($written.Logs); Profiles=$($written.Profiles)"
        Update-Status "Diagnostics exported to $($saveDialog.FileName)" -Type Success
    } catch {
        Write-OperationLog -Action "Export diagnostics" -Result "Failed" -Detail $_.Exception.Message
        Update-Status "Diagnostics export failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Diagnostics export failed:`n$($_.Exception.Message)" -Title "Export Failed" -Icon Error
    }
}

function Export-AllConfiguration {
    $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
    $saveDialog.Filter = "Full backup (*.json)|*.json|Shareable, without private details (*.json)|*.json"
    $saveDialog.FileName = "NetForge_Export_$(Get-Date -Format 'yyyyMMdd_HHmmss').json"
    $saveDialog.Title = "Export Configuration"

    if ($saveDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Export-ConfigurationFile -Path $saveDialog.FileName -Mode $(if ($saveDialog.FilterIndex -eq 2) { "shareable" } else { "full" })
    }
}

function Export-ConfigurationFile {
    param(
        [string]$Path,
        [ValidateSet("full", "shareable")][string]$Mode = "full"
    )

    try {
        $profiles = @(Get-Profiles)
        $manifest = Get-ConfigExportManifest -Profiles $profiles -Mode $Mode
        if ($Mode -eq "shareable") {
            $profiles = @($profiles | ForEach-Object { ConvertTo-ShareableProfile -ProfileData $_ -RemovedFields $manifest.SuppressedFields })
        }

        $export = [ordered]@{
            ExportDate = (Get-Date).ToString("o")
            Version = $script:AppVersion
            Manifest = $manifest
            Profiles = $profiles
            DnsPresets = $script:DnsPresets
        }
        $export | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop

        if ($Mode -eq "shareable") {
            Update-Status "Shareable copy saved to $Path. It still has the profile names, IP addresses and DNS servers." -Type Success
        } else {
            Update-Status "Configuration exported to $Path" -Type Success
        }
    } catch {
        Update-Status "Export failed: $($_.Exception.Message)" -Type Error
    }
}

function Import-Configuration {
    $openDialog = New-Object System.Windows.Forms.OpenFileDialog
    $openDialog.Filter = "Supported Imports (*.json;*.xml)|*.json;*.xml|JSON Files (*.json)|*.json|WLAN Profile XML (*.xml)|*.xml"
    $openDialog.Title = "Import Configuration"

    if ($openDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Show-ProfileImportPreview -Path $openDialog.FileName
    }
}

function Show-ProfileImportPreview {
    param([string]$Path)

    Close-ProfileImportPreview
    try {
        $importRecords = Get-ProfileImportRecords -Path $Path
        $existingNames = @(Get-ChildItem -Path $script:ProfilesPath -Filter "*.json" -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
        $preview = Get-ProfileImportPreview -IncomingProfiles @($importRecords.Profiles) -ExistingProfileNames $existingNames
        Write-ProfileImportLog -Lines @("$Path ($($importRecords.SourceKind))", (Format-ImportPreviewReport -Preview $preview))

        $counts = "$($preview.AcceptedCount) to import, $($preview.ConflictingCount) already here, $($preview.RejectedCount) rejected"
        if ($preview.AcceptedCount -eq 0) {
            Update-Status "Nothing to import: $counts. See the diagnostics output." -Type Warning
            return
        }

        $script:PendingImport = $preview
        $script:txtImportPreview.Text = "$(Split-Path -Leaf $Path): $counts. Names are in the diagnostics output."
        $script:pnlImportPreview.Visibility = [System.Windows.Visibility]::Visible
        [void]$script:btnConfirmImport.Focus()
    } catch {
        Update-Status "Import failed: $($_.Exception.Message)" -Type Error
        Write-ProfileImportLog -Lines @("Import failed:", $_.Exception.Message)
    }
}

function Close-ProfileImportPreview {
    $script:PendingImport = $null
    $script:pnlImportPreview.Visibility = [System.Windows.Visibility]::Collapsed
}

function Complete-ProfileImport {
    $preview = $script:PendingImport
    Close-ProfileImportPreview
    if ($null -eq $preview) { return }

    $imported = 0
    $skipped = $preview.ConflictingCount + $preview.RejectedCount
    try {
        foreach ($item in $preview.Accepted) {
            $filePath = Join-Path $script:ProfilesPath $item.SafeFileName
            if (Test-Path -LiteralPath $filePath) {
                # Saved since the preview was shown.
                $skipped++
                continue
            }
            Write-ProfileFileAtomic -ProfileData $item.Profile -FilePath $filePath
            $imported++
        }
        $message = "Imported $imported profile(s)"
        $type = "Success"
        if ($skipped -gt 0) {
            $message += ", skipped $skipped"
            $type = "Warning"
        }
    } catch {
        $message = "Import stopped after $imported profile(s): $($_.Exception.Message)"
        $type = "Error"
    }
    Refresh-ProfileList
    Update-Status $message -Type $type
}

if (-not [string]::IsNullOrWhiteSpace($ApplyProfile)) {
    Initialize-DnsPresetCatalog
    Invoke-CliApplyProfile -ProfileName $ApplyProfile -AdapterSelector $AdapterName -Quiet:$Silent
}

if (-not [string]::IsNullOrWhiteSpace($RestoreSnapshot)) {
    Invoke-CliRestoreSnapshot -Path $RestoreSnapshot -Quiet:$Silent
}

