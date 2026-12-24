# ============================================================================
# PROFILE FUNCTIONS
# ============================================================================
function Get-ProfileProperty {
    param(
        [pscustomobject]$ProfileData,
        [string]$Name,
        $DefaultValue = $null
    )

    if ($null -eq $ProfileData) { return $DefaultValue }
    $property = $ProfileData.PSObject.Properties[$Name]
    if ($null -eq $property) { return $DefaultValue }
    if ($null -eq $property.Value) { return $DefaultValue }
    return $property.Value
}

function ConvertTo-ProfileBoolean {
    param(
        $Value,
        [bool]$DefaultValue = $false
    )

    if ($null -eq $Value) { return $DefaultValue }
    if ($Value -is [bool]) { return $Value }

    $text = ([string]$Value).Trim()
    if ($text -match '^(true|1|yes)$') { return $true }
    if ($text -match '^(false|0|no)$') { return $false }
    return $DefaultValue
}

function Get-ProfileScheduleDayAliases {
    $aliases = @{
        mon = "Monday"; monday = "Monday"
        tue = "Tuesday"; tues = "Tuesday"; tuesday = "Tuesday"
        wed = "Wednesday"; weds = "Wednesday"; wednesday = "Wednesday"
        thu = "Thursday"; thur = "Thursday"; thurs = "Thursday"; thursday = "Thursday"
        fri = "Friday"; friday = "Friday"
        sat = "Saturday"; saturday = "Saturday"
        sun = "Sunday"; sunday = "Sunday"
    }

    return $aliases
}

function Normalize-ProfileScheduleDays {
    param(
        $Days,
        [switch]$DefaultToEveryDay
    )

    $orderedDays = @("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
    $tokens = @()

    if ($null -ne $Days) {
        if ($Days -is [string]) {
            $dayText = (([string]$Days).Trim() -replace '(?i)\bevery\s+day\b', 'everyday')
            $tokens = @($dayText -split '[,;|\s]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        } else {
            foreach ($day in @($Days)) {
                if ($null -eq $day) { continue }
                $dayText = (([string]$day).Trim() -replace '(?i)\bevery\s+day\b', 'everyday')
                $tokens += @($dayText -split '[,;|\s]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
        }
    }

    if ($tokens.Count -eq 0) {
        return [pscustomobject]@{
            IsValid = $true
            Days = if ($DefaultToEveryDay) { [object[]]@($orderedDays) } else { [object[]]@() }
            Message = ""
        }
    }

    $aliases = Get-ProfileScheduleDayAliases
    $selected = New-Object System.Collections.Generic.List[string]
    $errors = @()

    foreach ($token in $tokens) {
        $key = $token.Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($key)) { continue }

        if ($key -in @("daily", "everyday", "every-day", "all", "*")) {
            foreach ($day in $orderedDays) {
                if (-not $selected.Contains($day)) { [void]$selected.Add($day) }
            }
            continue
        }

        if ($key -in @("weekday", "weekdays", "workday", "workdays")) {
            foreach ($day in @("Monday", "Tuesday", "Wednesday", "Thursday", "Friday")) {
                if (-not $selected.Contains($day)) { [void]$selected.Add($day) }
            }
            continue
        }

        if ($key -in @("weekend", "weekends")) {
            foreach ($day in @("Saturday", "Sunday")) {
                if (-not $selected.Contains($day)) { [void]$selected.Add($day) }
            }
            continue
        }

        if ($aliases.ContainsKey($key)) {
            $dayName = $aliases[$key]
            if (-not $selected.Contains($dayName)) { [void]$selected.Add($dayName) }
        } else {
            $errors += "Unknown schedule day '$token'."
        }
    }

    $normalized = @($orderedDays | Where-Object { $selected.Contains($_) })
    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0 -and $normalized.Count -gt 0)
        Days = [object[]]@($normalized)
        Message = if ($errors.Count -gt 0) {
            ($errors -join " ")
        } elseif ($normalized.Count -eq 0) {
            "Schedule days must include at least one day."
        } else {
            ""
        }
    }
}

function Normalize-ProfileScheduleTime {
    param([string]$Time)

    $text = ([string]$Time).Trim()
    if ($text -notmatch '^(\d{1,2}):(\d{2})$') {
        return [pscustomobject]@{ IsValid = $false; Time = ""; Message = "Schedule time must use HH:mm format." }
    }

    $hour = [int]$Matches[1]
    $minute = [int]$Matches[2]
    if ($hour -lt 0 -or $hour -gt 23 -or $minute -lt 0 -or $minute -gt 59) {
        return [pscustomobject]@{ IsValid = $false; Time = ""; Message = "Schedule time must be a valid 24-hour clock time." }
    }

    return [pscustomobject]@{
        IsValid = $true
        Time = ("{0:D2}:{1:D2}" -f $hour, $minute)
        Message = ""
    }
}

function ConvertTo-ProfileScheduleDaysText {
    param($Days)

    $normalized = Normalize-ProfileScheduleDays -Days $Days
    if (-not $normalized.IsValid -or $normalized.Days.Count -eq 0) { return "" }

    $joined = (@($normalized.Days) -join ",")
    if ($joined -eq "Monday,Tuesday,Wednesday,Thursday,Friday,Saturday,Sunday") { return "Every day" }
    if ($joined -eq "Monday,Tuesday,Wednesday,Thursday,Friday") { return "Weekdays" }
    if ($joined -eq "Saturday,Sunday") { return "Weekends" }
    return $joined
}

function Get-ProfileScheduleDescription {
    param([pscustomobject]$ProfileData)

    if (-not [bool](Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleEnabled" -DefaultValue $false)) {
        return "Disabled"
    }

    $time = [string](Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleTime" -DefaultValue "")
    $daysText = ConvertTo-ProfileScheduleDaysText -Days (Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleDays" -DefaultValue @())
    if ([string]::IsNullOrWhiteSpace($daysText)) { $daysText = "Every day" }
    return "$time $daysText"
}

function Get-ProfileScheduleRuns {
    param(
        [pscustomobject]$ProfileData,
        [datetime]$Now
    )

    # Every run from yesterday through the same weekday next week.
    if (-not [bool](Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleEnabled" -DefaultValue $false)) { return }

    $timeResult = Normalize-ProfileScheduleTime -Time ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleTime" -DefaultValue ""))
    if (-not $timeResult.IsValid) { return }

    $daysResult = Normalize-ProfileScheduleDays -Days (Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleDays" -DefaultValue @()) -DefaultToEveryDay
    if (-not $daysResult.IsValid) { return }

    foreach ($offset in -1..7) {
        $run = $Now.Date.AddDays($offset).Add([timespan]$timeResult.Time)
        if (@($daysResult.Days) -contains $run.DayOfWeek.ToString()) { $run }
    }
}

function Get-ProfileDueRun {
    param(
        [pscustomobject]$ProfileData,
        [datetime]$Now = (Get-Date)
    )

    # A run missed by up to 15 minutes still counts, for example when the PC was asleep.
    return Get-ProfileScheduleRuns -ProfileData $ProfileData -Now $Now |
        Where-Object { $_ -le $Now -and ($Now - $_).TotalMinutes -lt 16 } |
        Select-Object -Last 1
}

function Get-ProfileNextRun {
    param(
        [pscustomobject]$ProfileData,
        [datetime]$Now = (Get-Date)
    )

    return Get-ProfileScheduleRuns -ProfileData $ProfileData -Now $Now | Where-Object { $_ -gt $Now } | Select-Object -First 1
}

function Format-ScheduleRunTime {
    param([datetime]$Run)

    return "$($Run.ToString('dddd, MMMM d')) at $($Run.ToString('t'))"
}

function Update-ProfileNextRunText {
    $next = Get-ProfileNextRun -ProfileData ([pscustomobject]@{
        ScheduleEnabled = ($script:chkProfileSchedule.IsChecked -eq $true)
        ScheduleTime = $script:txtProfileScheduleTime.Text
        ScheduleDays = $script:txtProfileScheduleDays.Text
    })
    $script:txtProfileNextRun.Text = if ($null -ne $next) {
        "Next run: $(Format-ScheduleRunTime -Run $next)"
    } elseif ($script:chkProfileSchedule.IsChecked) {
        "No next run. Enter a time such as 08:00 and at least one day."
    } else {
        "No next run. The schedule is off."
    }
}

function Get-WlanXmlElementText {
    param(
        [System.Xml.XmlNode]$RootNode,
        [string[]]$LocalPath
    )

    $current = $RootNode
    foreach ($segment in $LocalPath) {
        if ($null -eq $current) { return "" }

        $current = @($current.ChildNodes | Where-Object {
            $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq $segment
        } | Select-Object -First 1)[0]
    }

    if ($null -eq $current) { return "" }
    return ([string]$current.InnerText).Trim()
}

function ConvertFrom-WlanSsidHex {
    param([string]$Hex)

    $cleanHex = ([string]$Hex).Trim() -replace '\s', ''
    if ([string]::IsNullOrWhiteSpace($cleanHex)) { return "" }
    if (($cleanHex.Length % 2) -ne 0 -or $cleanHex -notmatch '^[0-9A-Fa-f]+$') { return "" }

    try {
        $bytes = New-Object byte[] ([int]($cleanHex.Length / 2))
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            $bytes[$i] = [Convert]::ToByte($cleanHex.Substring($i * 2, 2), 16)
        }

        return ([System.Text.Encoding]::UTF8.GetString($bytes)).Trim([char]0).Trim()
    } catch {
        return ""
    }
}

function ConvertFrom-WlanProfileXmlDocument {
    param(
        [xml]$Document,
        [string]$SourcePath = ""
    )

    if ($null -eq $Document -or $null -eq $Document.DocumentElement -or $Document.DocumentElement.LocalName -ne "WLANProfile") {
        throw "File is not a Windows WLAN profile XML export."
    }

    $root = $Document.DocumentElement
    $profileName = Get-WlanXmlElementText -RootNode $root -LocalPath @("name")
    $ssid = Get-WlanXmlElementText -RootNode $root -LocalPath @("SSIDConfig", "SSID", "name")
    if ([string]::IsNullOrWhiteSpace($ssid)) {
        $ssidHex = Get-WlanXmlElementText -RootNode $root -LocalPath @("SSIDConfig", "SSID", "hex")
        $ssid = ConvertFrom-WlanSsidHex -Hex $ssidHex
    }

    if ([string]::IsNullOrWhiteSpace($ssid)) {
        throw "WLAN profile XML is missing an SSID name."
    }
    if ([string]::IsNullOrWhiteSpace($profileName)) {
        $profileName = $ssid
    }

    $connectionMode = Get-WlanXmlElementText -RootNode $root -LocalPath @("connectionMode")
    $authentication = Get-WlanXmlElementText -RootNode $root -LocalPath @("MSM", "security", "authEncryption", "authentication")
    $encryption = Get-WlanXmlElementText -RootNode $root -LocalPath @("MSM", "security", "authEncryption", "encryption")
    $sourceName = if ([string]::IsNullOrWhiteSpace($SourcePath)) { "WLAN XML" } else { [System.IO.Path]::GetFileName($SourcePath) }

    $descriptionParts = @(
        "Imported from Windows WLAN profile XML '$sourceName'.",
        "SSID: $ssid."
    )
    if (-not [string]::IsNullOrWhiteSpace($authentication)) {
        $descriptionParts += "Authentication: $authentication."
    }
    if (-not [string]::IsNullOrWhiteSpace($encryption)) {
        $descriptionParts += "Encryption: $encryption."
    }
    if (-not [string]::IsNullOrWhiteSpace($connectionMode)) {
        $descriptionParts += "Connection mode: $connectionMode."
    }
    $descriptionParts += "Wireless key material is not stored in NetForge."

    return [pscustomobject]@{
        SchemaVersion = $script:ProfileSchemaVersion
        Name = "Wi-Fi - $profileName"
        Description = ($descriptionParts -join " ")
        AutoApply = $true
        MatchSSID = $ssid
        MatchGatewayMac = ""
        ScheduleEnabled = $false
        ScheduleTime = ""
        ScheduleDays = @()
        UseDHCP = $true
        IPAddress = ""
        SubnetMask = "255.255.255.0"
        Gateway = ""
        PrefixLength = ""
        UseDHCPForDNS = $true
        PrimaryDNS = ""
        SecondaryDNS = ""
        ConfigureNetworkCategory = $false
        NetworkCategory = ""
        ConfigureProxy = $false
        ProxyEnabled = $false
        ProxyServer = ""
        ProxyBypass = ""
        ConfigureDefaultPrinter = $false
        DefaultPrinterName = ""
        ConfigureMappedDrives = $false
        MappedDrives = @()
        DisconnectOtherDrives = $false
        CreatedAt = (Get-Date).ToString("o")
        UpdatedAt = (Get-Date).ToString("o")
    }
}

function Get-ProfileImportRecords {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Import file was not found: $Path"
    }

    $fileInfo = Get-Item -LiteralPath $Path
    if ($fileInfo.Length -gt 10MB) {
        throw "Import file exceeds 10 MB size limit."
    }

    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($extension -eq ".xml") {
        try {
            [xml]$wlanXml = Read-TextFile -Path $fileInfo.FullName
        } catch {
            throw "Could not read WLAN profile XML: $($_.Exception.Message)"
        }

        return [pscustomobject]@{
            SourceKind = "WLAN XML"
            SourcePath = $Path
            Profiles = @((ConvertFrom-WlanProfileXmlDocument -Document $wlanXml -SourcePath $Path))
        }
    }

    $import = Read-TextFile -Path $fileInfo.FullName | ConvertFrom-Json
    $incomingProfiles = @()

    if ($import.Profiles) {
        $incomingProfiles = @($import.Profiles)
    } elseif ($import.Name) {
        $incomingProfiles = @($import)
    } else {
        throw "No profile records were found in $Path."
    }

    return [pscustomobject]@{
        SourceKind = "JSON"
        SourcePath = $Path
        Profiles = @($incomingProfiles)
    }
}

function Get-ConfigExportManifest {
    param(
        [pscustomobject[]]$Profiles,
        [string]$Mode = "full"
    )

    $redactedFields = @('Description', 'MatchSSID', 'MatchGatewayMac', 'MatchNetworkId', 'ProxyServer', 'ProxyBypass', 'DefaultPrinterName', 'MappedDrives')
    $included = @()
    $suppressed = @()

    foreach ($profile in $Profiles) {
        $entry = [pscustomobject]@{
            Name = [string]$profile.Name
            HasAutoApply = [bool]$profile.AutoApply
        }
        $included += $entry
    }

    if ($Mode -eq "shareable") {
        $suppressed = $redactedFields
    }

    return [pscustomobject]@{
        Mode = $Mode
        ProfileCount = $Profiles.Count
        IncludedProfiles = $included
        SuppressedFields = $suppressed
    }
}

function ConvertTo-ShareableProfile {
    param(
        [pscustomobject]$ProfileData,
        [string[]]$RemovedFields
    )

    $copy = $ProfileData | Select-Object *
    foreach ($field in $RemovedFields) {
        $copy.$field = if ($field -eq "MappedDrives") { @() } else { "" }
    }
    # Without those values these switches would make the profile invalid.
    foreach ($switchName in "AutoApply", "ConfigureProxy", "ProxyEnabled", "ConfigureDefaultPrinter", "ConfigureMappedDrives", "DisconnectOtherDrives") {
        $copy.$switchName = $false
    }
    return $copy
}

function Get-ProfileImportPreview {
    param(
        [pscustomobject[]]$IncomingProfiles,
        [string[]]$ExistingProfileNames
    )

    $accepted = @()
    $conflicting = @()
    $rejected = @()
    $existingFiles = @($ExistingProfileNames | ForEach-Object { Get-SafeProfileFileName -Name $_ })
    $seenFiles = @()

    foreach ($incomingProfile in $IncomingProfiles) {
        $name = ([string]$incomingProfile.Name).Trim()
        if (-not $name) { $name = "(unnamed)" }

        $validation = Get-ProfileValidationResult -ProfileData $incomingProfile
        if (-not $validation.IsValid) {
            $rejected += [pscustomobject]@{ Name = $name; Reason = $validation.Message }
        } elseif ($seenFiles -contains $validation.SafeFileName) {
            $rejected += [pscustomobject]@{ Name = $name; Reason = "Another profile in this file has the same name." }
        } elseif ($existingFiles -contains $validation.SafeFileName) {
            $conflicting += [pscustomobject]@{ Name = $name; Reason = "Profile already exists." }
        } else {
            $seenFiles += $validation.SafeFileName
            $accepted += [pscustomobject]@{ Name = $name; Profile = $validation.Profile; SafeFileName = $validation.SafeFileName }
        }
    }

    return [pscustomobject]@{
        AcceptedCount = $accepted.Count
        ConflictingCount = $conflicting.Count
        RejectedCount = $rejected.Count
        Accepted = $accepted
        Conflicting = $conflicting
        Rejected = $rejected
    }
}

function Format-ImportPreviewReport {
    param([pscustomobject]$Preview)

    $lines = @()
    $lines += "Import preview:"
    $lines += "  Accept: $($Preview.AcceptedCount) profile(s)"
    $lines += "  Conflict: $($Preview.ConflictingCount) profile(s) already exist"
    $lines += "  Rejected: $($Preview.RejectedCount) profile(s) invalid"

    if ($Preview.AcceptedCount -gt 0) {
        $lines += ""
        $lines += "Profiles to import:"
        foreach ($a in $Preview.Accepted) {
            $lines += "  - $($a.Name)"
        }
    }

    if ($Preview.ConflictingCount -gt 0) {
        $lines += ""
        $lines += "Conflicting profiles (will be skipped):"
        foreach ($c in $Preview.Conflicting) {
            $lines += "  - $($c.Name): $($c.Reason)"
        }
    }

    if ($Preview.RejectedCount -gt 0) {
        $lines += ""
        $lines += "Rejected profiles:"
        foreach ($r in $Preview.Rejected) {
            $lines += "  - $($r.Name): $($r.Reason)"
        }
    }

    return ($lines -join "`n")
}

function Get-SafeProfileFileName {
    param([string]$Name)

    $safeName = ([string]$Name).Trim() -replace '[^\w\-]', '_'
    $safeName = $safeName.Trim("_")
    if ([string]::IsNullOrWhiteSpace($safeName)) { $safeName = "Profile" }
    if ($safeName.Length -gt 200) { $safeName = $safeName.Substring(0, 200) }
    return "$safeName.json"
}

function Get-ProfileFilePath {
    param([string]$Name)

    return (Join-Path $script:ProfilesPath (Get-SafeProfileFileName -Name $Name))
}

function ConvertFrom-MappedDriveText {
    param([string]$Text)

    $drives = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $drives }

    foreach ($line in ($Text -split "`r?`n")) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -notmatch '^([A-Za-z]):?\s*(?:=|->)?\s*"?(\\\\[^\s\\"]+\\[^"]+?)"?\s*$') {
            throw "Mapped drive line '$trimmed' must look like Z: \\server\share."
        }

        $driveLetter = $Matches[1].ToUpperInvariant()
        $remotePath = $Matches[2].Trim()
        $drives += [pscustomobject]@{
            DriveLetter = $driveLetter
            RemotePath = $remotePath
            Persistent = $true
        }
    }

    return @($drives)
}

function ConvertTo-MappedDriveText {
    param($MappedDrives)

    $lines = @()
    foreach ($drive in @($MappedDrives)) {
        if ($null -eq $drive) { continue }
        $letter = ([string](Get-ProfileProperty -ProfileData $drive -Name "DriveLetter" -DefaultValue "")).Trim().TrimEnd(":").ToUpperInvariant()
        $remote = ([string](Get-ProfileProperty -ProfileData $drive -Name "RemotePath" -DefaultValue "")).Trim()
        if ([string]::IsNullOrWhiteSpace($letter) -or [string]::IsNullOrWhiteSpace($remote)) { continue }
        $lines += "$letter`: $remote"
    }

    return ($lines -join "`r`n")
}

function Normalize-MappedDriveList {
    param($MappedDrives)

    $errors = @()
    $normalized = @()

    if ($null -eq $MappedDrives) {
        return [pscustomobject]@{ IsValid = $true; MappedDrives = @(); Message = "" }
    }

    if ($MappedDrives -is [string]) {
        try {
            $MappedDrives = ConvertFrom-MappedDriveText -Text $MappedDrives
        } catch {
            return [pscustomobject]@{ IsValid = $false; MappedDrives = @(); Message = $_.Exception.Message }
        }
    }

    foreach ($drive in @($MappedDrives)) {
        if ($null -eq $drive) { continue }

        $driveLetter = ([string](Get-ProfileProperty -ProfileData $drive -Name "DriveLetter" -DefaultValue "")).Trim().TrimEnd(":").ToUpperInvariant()
        $remotePath = ([string](Get-ProfileProperty -ProfileData $drive -Name "RemotePath" -DefaultValue "")).Trim()
        $persistent = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $drive -Name "Persistent" -DefaultValue $true) -DefaultValue $true

        if ($driveLetter -notmatch '^[A-Z]$') {
            $errors += "Mapped drive letters must be A-Z."
            continue
        }
        if ($remotePath -notmatch '^\\\\[^\\]+\\[^\\]+') {
            $errors += "Mapped drive $driveLetter`: must target a UNC path."
            continue
        }
        if ($normalized | Where-Object { $_.DriveLetter -eq $driveLetter }) {
            $errors += "Mapped drive $driveLetter`: is duplicated."
            continue
        }

        $normalized += [pscustomobject]@{
            DriveLetter = $driveLetter
            RemotePath = $remotePath
            Persistent = $persistent
        }
    }

    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0)
        MappedDrives = [object[]]@($normalized)
        Message = ($errors -join " ")
    }
}

function Get-UserInternetSettingsPath {
    $root = if ($script:UserContext -and $script:UserContext.RegistryRoot) { [string]$script:UserContext.RegistryRoot } else { "HKCU:" }
    return "$root\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
}

function Get-SystemProxySnapshot {
    $path = Get-UserInternetSettingsPath
    $values = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue

    return [pscustomobject]@{
        Enabled = ($values -and [int]$values.ProxyEnable -eq 1)
        Server = if ($values -and $values.ProxyServer) { [string]$values.ProxyServer } else { "" }
        Bypass = if ($values -and $values.ProxyOverride) { [string]$values.ProxyOverride } else { "" }
    }
}

function Set-SystemProxyState {
    param(
        [bool]$Enabled,
        [string]$Server = "",
        [string]$Bypass = ""
    )

    if ($Enabled -and -not [string]::IsNullOrWhiteSpace($Server) -and -not (Test-ValidProxyServer -Server $Server)) {
        throw "Proxy server value contains invalid characters."
    }
    if (-not [string]::IsNullOrWhiteSpace($Bypass) -and -not (Test-ValidProxyBypass -Bypass $Bypass)) {
        throw "Proxy bypass list contains invalid characters."
    }

    $path = Get-UserInternetSettingsPath
    Set-ItemProperty -LiteralPath $path -Name ProxyEnable -Value ($(if ($Enabled) { 1 } else { 0 })) -ErrorAction Stop
    Set-ItemProperty -LiteralPath $path -Name ProxyServer -Value $Server -ErrorAction Stop
    Set-ItemProperty -LiteralPath $path -Name ProxyOverride -Value $Bypass -ErrorAction Stop

    try {
        Send-SystemProxyChangeNotice
    } catch {
        Write-OperationLog -Action "System proxy" -Result "NoticeFailed" -Detail $_.Exception.Message
        $script:NetworkApplyNotes += "Restart open programs to make them use the new proxy setting."
    }
}

function Send-SystemProxyChangeNotice {
    # Open programs keep the old proxy until WinINet tells them to read the settings again.
    if (-not ("NetForge.WinInet" -as [type])) {
        Add-Type -Namespace NetForge -Name WinInet -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("wininet.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
[return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)]
public static extern bool InternetSetOption(System.IntPtr hInternet, int dwOption, System.IntPtr lpBuffer, int dwBufferLength);
'@
    }

    # 95 is INTERNET_OPTION_PROXY_SETTINGS_CHANGED and 37 is INTERNET_OPTION_REFRESH.
    foreach ($option in 95, 37) {
        if (-not [NetForge.WinInet]::InternetSetOption([IntPtr]::Zero, $option, [IntPtr]::Zero, 0)) {
            throw (New-Object System.ComponentModel.Win32Exception([System.Runtime.InteropServices.Marshal]::GetLastWin32Error()))
        }
    }
}

function Get-DefaultPrinterName {
    $printer = Get-CimInstance -ClassName Win32_Printer -ErrorAction SilentlyContinue | Where-Object { $_.Default } | Select-Object -First 1
    if ($printer) { return [string]$printer.Name }
    return ""
}

function Set-DefaultPrinterByName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return }
    $printer = Get-CimInstance -ClassName Win32_Printer -ErrorAction Stop | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if (-not $printer) {
        throw "Printer '$Name' was not found."
    }

    $result = Invoke-CimMethod -InputObject $printer -MethodName SetDefaultPrinter -ErrorAction Stop
    if ($result.ReturnValue -ne 0) {
        throw "SetDefaultPrinter returned $($result.ReturnValue)."
    }
}

function Get-MappedDriveState {
    $drives = @()
    $rows = @(Get-CimInstance -ClassName Win32_MappedLogicalDisk -ErrorAction SilentlyContinue)
    foreach ($row in $rows) {
        $letter = ([string]$row.DeviceID).Trim().TrimEnd(":").ToUpperInvariant()
        $remote = ([string]$row.ProviderName).Trim()
        if ($letter -match '^[A-Z]$' -and $remote -match '^\\\\') {
            $drives += [pscustomobject]@{
                DriveLetter = $letter
                RemotePath = $remote
                Persistent = $true
            }
        }
    }

    $root = if ($script:UserContext -and $script:UserContext.RegistryRoot) { [string]$script:UserContext.RegistryRoot } else { "HKCU:" }
    foreach ($key in @(Get-ChildItem -LiteralPath "$root\Network" -ErrorAction SilentlyContinue)) {
        $letter = ([string]$key.PSChildName).Trim().ToUpperInvariant()
        $remote = [string](Get-ItemProperty -LiteralPath $key.PSPath -Name RemotePath -ErrorAction SilentlyContinue).RemotePath
        if ($letter -match '^[A-Z]$' -and $remote -match '^\\\\' -and -not ($drives | Where-Object { $_.DriveLetter -eq $letter })) {
            $drives += [pscustomobject]@{
                DriveLetter = $letter
                RemotePath = $remote.Trim()
                Persistent = $true
            }
        }
    }

    return @($drives)
}

function Get-ExternalMappedDriveServerList {
    param(
        $MappedDrives,
        [string]$ComputerName = $env:COMPUTERNAME,
        [string]$DnsDomain = $env:USERDNSDOMAIN
    )

    $localAliases = @(".", "localhost", "127.0.0.1", "::1")
    if (-not [string]::IsNullOrWhiteSpace($ComputerName)) {
        $localAliases += $ComputerName.Trim()
        if (-not [string]::IsNullOrWhiteSpace($DnsDomain)) {
            $localAliases += "$($ComputerName.Trim()).$($DnsDomain.Trim())"
        }
    }

    $servers = @()
    foreach ($drive in @($MappedDrives)) {
        $remotePath = [string]$drive.RemotePath
        if ($remotePath -notmatch '^\\\\([^\\]+)\\') { continue }
        $server = $Matches[1].Trim()
        if ([string]::IsNullOrWhiteSpace($server)) { continue }
        if ($localAliases -icontains $server) { continue }
        $servers += $server
    }

    return @($servers | Sort-Object -Unique)
}

function Get-HiddenRunnerScriptText {
    return @'
var shell = new ActiveXObject("WScript.Shell");
var line = "";
for (var i = 0; i < WScript.Arguments.length; i++) {
    var arg = WScript.Arguments(i);
    line += (i > 0 ? " " : "") + (/\s/.test(arg) ? "\"" + arg + "\"" : arg);
}
WScript.Quit(shell.Run(line, 0, true));
'@
}

function Invoke-AsSignedInUser {
    param(
        [Parameter(Mandatory = $true)][string]$UserSid,
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [int]$TimeoutSeconds = 60
    )

    # A one-time task in the signed-in user's own session, run through wscript so no console window opens.
    $runnerFolder = Join-Path $env:ProgramData "NetForge"
    if (-not (Test-Path -LiteralPath $runnerFolder)) { New-Item -ItemType Directory -Path $runnerFolder -Force | Out-Null }
    $runner = Join-Path $runnerFolder "RunHidden.js"
    $runnerText = Get-HiddenRunnerScriptText
    if (-not (Test-Path -LiteralPath $runner) -or [System.IO.File]::ReadAllText($runner) -ne $runnerText) {
        [System.IO.File]::WriteAllText($runner, $runnerText)
    }

    $parts = @(@($runner, $FilePath) + @($ArgumentList) | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
    $userId = $UserSid
    try {
        $userId = (New-Object System.Security.Principal.SecurityIdentifier $UserSid).Translate([System.Security.Principal.NTAccount]).Value
    } catch {
        $userId = $UserSid
    }

    $taskName = "NetForge-User-" + [guid]::NewGuid().ToString("N")
    $taskPath = "\NetForge\"
    $action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot "System32\wscript.exe") -Argument ("//B //Nologo " + ($parts -join " "))
    $principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds $TimeoutSeconds)
    Register-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Action $action -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
    try {
        Start-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop | Out-Null
        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
        while ([DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 250
            $info = Get-ScheduledTaskInfo -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop
            $result = [int64]$info.LastTaskResult
            # 0x41301 is still running and 0x41303 is not started yet.
            if ($result -ne 267009 -and $result -ne 267011) { return [int]$result }
        }
        throw "The command didn't finish within $TimeoutSeconds seconds."
    } finally {
        Unregister-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Confirm:$false -ErrorAction SilentlyContinue
    }
}

function Invoke-NetUse {
    param([string[]]$ArgumentList)

    $netPath = Join-Path $env:SystemRoot "System32\net.exe"
    # An elevated process maps drives in its own logon session, which Explorer can't see, so run net use as the signed-in user.
    if ($script:UserContext -and $script:UserContext.SignedInUserFound -and (Get-Command Register-ScheduledTask -ErrorAction SilentlyContinue)) {
        try {
            return (Invoke-AsSignedInUser -UserSid ([string]$script:UserContext.SignedInSid) -FilePath $netPath -ArgumentList (@("use") + @($ArgumentList)))
        } catch {
            Write-OperationLog -Action "Mapped drive" -Result "UserSessionFailed" -Detail $_.Exception.Message
            $note = "Drives were mapped in the elevated session only, so Explorer may not show them until you sign in again."
            if ($script:NetworkApplyNotes -notcontains $note) { $script:NetworkApplyNotes += $note }
        }
    }

    & $netPath use @ArgumentList | Out-Null
    return $LASTEXITCODE
}

function Set-MappedDriveState {
    param(
        $MappedDrives,
        [switch]$SkipExternalServerWarning,
        [switch]$NonInteractive,
        [switch]$DisconnectOthers
    )

    $targetValidation = Normalize-MappedDriveList -MappedDrives $MappedDrives
    if (-not $targetValidation.IsValid) {
        throw $targetValidation.Message
    }

    $targetDrives = @($targetValidation.MappedDrives)
    $currentDrives = @(Get-MappedDriveState)
    $targetLetters = @($targetDrives | ForEach-Object { $_.DriveLetter })
    $pendingDrives = @($targetDrives | Where-Object {
        $target = $_
        $existing = $currentDrives | Where-Object { $_.DriveLetter -eq $target.DriveLetter } | Select-Object -First 1
        $null -eq $existing -or $existing.RemotePath -ine $target.RemotePath
    })

    $externalServers = @(Get-ExternalMappedDriveServerList -MappedDrives $pendingDrives)
    if (-not $SkipExternalServerWarning -and $externalServers.Count -gt 0) {
        if ($NonInteractive) {
            Write-OperationLog -Action "Mapped drive external server warning" -Result "Blocked" -Detail "Interactive confirmation required for $($externalServers.Count) remote SMB server(s)."
            throw "Mapped drives target remote SMB servers and require interactive confirmation. Apply this profile without -Silent after verifying the servers."
        }

        $serverLines = @($externalServers | ForEach-Object { "  \\$_" }) -join "`n"
        $message = "These mapped drives contact remote SMB servers and may send your Windows credentials, including NTLM authentication:`n`n$serverLines`n`nOnly continue if you trust every server. Continue?"
        $decision = Show-MessageBox -Message $message -Title "Confirm Remote SMB Servers" -Buttons YesNo -Icon Warning
        if ([string]$decision -ne "Yes") {
            Write-OperationLog -Action "Mapped drive external server warning" -Result "Cancelled" -Detail "User declined $($externalServers.Count) remote SMB server(s)."
            throw "Mapped drive changes were cancelled before contacting remote SMB servers."
        }
        Write-OperationLog -Action "Mapped drive external server warning" -Result "Confirmed" -Detail "User approved $($externalServers.Count) remote SMB server(s)."
    }

    if ($DisconnectOthers) {
        foreach ($current in $currentDrives) {
            if ($targetLetters -notcontains $current.DriveLetter) {
                [void](Invoke-NetUse -ArgumentList @("$($current.DriveLetter):", "/delete", "/y"))
            }
        }
    }

    foreach ($drive in $targetDrives) {
        $existing = $currentDrives | Where-Object { $_.DriveLetter -eq $drive.DriveLetter } | Select-Object -First 1
        if ($existing -and $existing.RemotePath -ieq $drive.RemotePath) { continue }
        if ($existing -and $existing.RemotePath -ne $drive.RemotePath) {
            [void](Invoke-NetUse -ArgumentList @("$($drive.DriveLetter):", "/delete", "/y"))
        }

        $persistentArg = if ($drive.Persistent) { "/persistent:yes" } else { "/persistent:no" }
        $exitCode = Invoke-NetUse -ArgumentList @("$($drive.DriveLetter):", $drive.RemotePath, $persistentArg)
        if ($exitCode -ne 0) {
            throw "Failed to map drive $($drive.DriveLetter): to $($drive.RemotePath)."
        }
    }
}

function ConvertFrom-AdditionalAddressText {
    param([string]$Text)

    $addresses = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $addresses }

    foreach ($line in ($Text -split '[\r\n;]+')) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -notmatch '^(\S+?)\s*/\s*(\d{1,3})(?:\s+(?:via\s+)?(\S+))?$') {
            throw "Extra address '$trimmed' must look like 10.0.0.51/24, or 10.0.0.51/24 via 10.0.0.1 to give it a gateway."
        }
        $addresses += [pscustomobject]@{
            IPAddress = $Matches[1]
            PrefixLength = $Matches[2]
            Gateway = if ($Matches[3]) { $Matches[3] } else { "" }
        }
    }

    return @($addresses)
}

function ConvertTo-AdditionalAddressText {
    param($Addresses)

    $lines = @()
    foreach ($address in @($Addresses | Where-Object { $null -ne $_ })) {
        $ip = ([string](Get-ProfileProperty -ProfileData $address -Name "IPAddress" -DefaultValue "")).Trim()
        if ([string]::IsNullOrWhiteSpace($ip)) { continue }
        $line = "$ip/$([string](Get-ProfileProperty -ProfileData $address -Name "PrefixLength" -DefaultValue "24"))"
        $gateway = ([string](Get-ProfileProperty -ProfileData $address -Name "Gateway" -DefaultValue "")).Trim()
        if ($gateway) { $line += " via $gateway" }
        $lines += $line
    }

    return ($lines -join "`r`n")
}

function Normalize-AdditionalAddressList {
    param(
        $Addresses,
        [string]$MainAddress = ""
    )

    # Profiles saved before extra addresses existed have none.
    if ($null -eq $Addresses) {
        return [pscustomobject]@{ IsValid = $true; Addresses = @(); Message = "" }
    }
    if ($Addresses -is [string]) {
        try {
            $Addresses = ConvertFrom-AdditionalAddressText -Text $Addresses
        } catch {
            return [pscustomobject]@{ IsValid = $false; Addresses = @(); Message = $_.Exception.Message }
        }
    }

    $errors = @()
    $normalized = @()
    $seen = @(([string]$MainAddress).Trim() | Where-Object { $_ })
    foreach ($entry in @($Addresses | Where-Object { $null -ne $_ })) {
        $ip = ([string](Get-ProfileProperty -ProfileData $entry -Name "IPAddress" -DefaultValue "")).Trim()
        $prefixText = ([string](Get-ProfileProperty -ProfileData $entry -Name "PrefixLength" -DefaultValue "24")).Trim()
        $gateway = ([string](Get-ProfileProperty -ProfileData $entry -Name "Gateway" -DefaultValue "")).Trim()
        $prefix = 0

        if (-not (Test-ValidIPv4Address -IP $ip)) {
            $errors += "Extra address '$ip' isn't a valid IPv4 address."
            continue
        }
        if (-not [int]::TryParse($prefixText, [ref]$prefix) -or -not (Test-ValidIPv4PrefixLength -PrefixLength $prefix)) {
            $errors += "Extra address $ip needs a prefix length from 1 to 32."
            continue
        }
        if ($gateway -and -not (Test-ValidIPv4Address -IP $gateway)) {
            $errors += "The gateway for extra address $ip isn't a valid IPv4 address."
            continue
        }
        if ($seen -contains $ip) {
            $errors += "$ip is listed more than once."
            continue
        }
        $seen += $ip
        $normalized += [pscustomobject]@{ IPAddress = $ip; PrefixLength = $prefix; Gateway = $gateway }
    }

    return [pscustomobject]@{
        IsValid = ($errors.Count -eq 0)
        Addresses = $normalized
        Message = ($errors -join " ")
    }
}

function Get-ProfileValidationResult {
    param([pscustomobject]$ProfileData)

    $errors = @()
    $name = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "Name" -DefaultValue "")).Trim()
    if ([string]::IsNullOrWhiteSpace($name)) {
        $errors += "Profile name is required."
    }

    $schemaRaw = Get-ProfileProperty -ProfileData $ProfileData -Name "SchemaVersion" -DefaultValue $script:ProfileSchemaVersion
    $schemaVersion = 0
    if (-not [int]::TryParse(([string]$schemaRaw), [ref]$schemaVersion)) {
        $errors += "SchemaVersion must be a number."
    } elseif ($schemaVersion -gt $script:ProfileSchemaVersion) {
        $errors += "SchemaVersion $schemaVersion is newer than this NetForge build supports."
    } elseif ($schemaVersion -lt 1) {
        $schemaVersion = $script:ProfileSchemaVersion
    }

    $useDhcp = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "UseDHCP" -DefaultValue $true) -DefaultValue $true
    $useDnsAutomatic = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "UseDHCPForDNS" -DefaultValue $true) -DefaultValue $true
    $autoApply = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "AutoApply" -DefaultValue $false) -DefaultValue $false

    $description = [string](Get-ProfileProperty -ProfileData $ProfileData -Name "Description" -DefaultValue "")
    $matchSsid = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "MatchSSID" -DefaultValue "")).Trim()
    $matchGatewayMacRaw = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "MatchGatewayMac" -DefaultValue "")).Trim()
    $matchGatewayMac = ""
    if (-not [string]::IsNullOrWhiteSpace($matchGatewayMacRaw)) {
        if (Test-ValidMacAddress -MacAddress $matchGatewayMacRaw) {
            $matchGatewayMac = ConvertTo-CleanMacAddress -MacAddress $matchGatewayMacRaw
        } else {
            $errors += "Gateway MAC must be a valid unicast MAC address."
        }
    }

    $matchNetworkIdRaw = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "MatchNetworkId" -DefaultValue "")).Trim()
    $matchNetworkId = ""
    if (-not [string]::IsNullOrWhiteSpace($matchNetworkIdRaw)) {
        $matchNetworkId = ConvertTo-NetworkIdText -NetworkId $matchNetworkIdRaw
        if ([string]::IsNullOrEmpty($matchNetworkId)) {
            $errors += Get-UiString -Key "validation.networkIdInvalid" -DefaultValue "Network ID must be a GUID, like the one Capture Current fills in."
        }
    }
    $matchAllFields = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "MatchAllFields" -DefaultValue $false) -DefaultValue $false
    $priorityText = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "Priority" -DefaultValue "0")).Trim()
    $priority = 0
    if (-not [string]::IsNullOrEmpty($priorityText) -and -not [int]::TryParse($priorityText, [System.Globalization.NumberStyles]::Integer, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$priority)) {
        $errors += Get-UiString -Key "validation.priorityInvalid" -DefaultValue "Priority must be a whole number, like 0 or 10."
    }

    if ($autoApply -and [string]::IsNullOrWhiteSpace($matchSsid) -and [string]::IsNullOrWhiteSpace($matchGatewayMac) -and [string]::IsNullOrWhiteSpace($matchNetworkId)) {
        $errors += Get-UiString -Key "validation.autoApplyNeedsMatch" -DefaultValue "Auto-apply profiles need a match SSID, gateway MAC or network ID."
    }

    $scheduleEnabled = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleEnabled" -DefaultValue $false) -DefaultValue $false
    $scheduleTime = ""
    $scheduleDays = @()
    if ($scheduleEnabled) {
        $scheduleTimeResult = Normalize-ProfileScheduleTime -Time ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleTime" -DefaultValue ""))
        if ($scheduleTimeResult.IsValid) {
            $scheduleTime = $scheduleTimeResult.Time
        } else {
            $errors += $scheduleTimeResult.Message
        }

        $scheduleDaysResult = Normalize-ProfileScheduleDays -Days (Get-ProfileProperty -ProfileData $ProfileData -Name "ScheduleDays" -DefaultValue @()) -DefaultToEveryDay
        if ($scheduleDaysResult.IsValid) {
            $scheduleDays = @($scheduleDaysResult.Days)
        } else {
            $errors += $scheduleDaysResult.Message
        }
    }

    $ipAddress = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "IPAddress" -DefaultValue "")).Trim()
    $subnetMask = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "SubnetMask" -DefaultValue "255.255.255.0")).Trim()
    $gateway = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "Gateway" -DefaultValue "")).Trim()
    $prefixText = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "PrefixLength" -DefaultValue "24")).Trim()
    $prefix = 24

    if (-not $useDhcp) {
        if (-not (Test-ValidIPv4Address -IP $ipAddress)) {
            $errors += "Static profiles need a valid IPv4 address."
        }
        if (-not [string]::IsNullOrWhiteSpace($subnetMask) -and -not (Test-ValidIPv4Address -IP $subnetMask)) {
            $errors += "Subnet mask must be a valid IPv4 mask."
        }
        if (-not [int]::TryParse($prefixText, [ref]$prefix) -or -not (Test-ValidIPv4PrefixLength -PrefixLength $prefix)) {
            $errors += "Prefix length must be a number from 1 to 32."
        }
        if (-not [string]::IsNullOrWhiteSpace($gateway) -and -not (Test-ValidIPv4Address -IP $gateway)) {
            $errors += "Gateway must be a valid IPv4 address."
        }
    }

    $additionalInput = Get-ProfileProperty -ProfileData $ProfileData -Name "AdditionalAddresses" -DefaultValue $null
    $additionalValidation = Normalize-AdditionalAddressList -Addresses $additionalInput -MainAddress $(if ($useDhcp) { "" } else { $ipAddress })
    if (-not $additionalValidation.IsValid) {
        $errors += $additionalValidation.Message
    }

    $primaryDns =([string](Get-ProfileProperty -ProfileData $ProfileData -Name "PrimaryDNS" -DefaultValue "")).Trim()
    $secondaryDns = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "SecondaryDNS" -DefaultValue "")).Trim()
    if (-not $useDnsAutomatic) {
        if (-not (Test-ValidIP -IP $primaryDns)) {
            $errors += "Static DNS profiles need a valid primary DNS server."
        }
        if (-not [string]::IsNullOrWhiteSpace($secondaryDns) -and -not (Test-ValidIP -IP $secondaryDns)) {
            $errors += "Secondary DNS must be a valid IP address."
        }
    }

    $configureNetworkCategory = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ConfigureNetworkCategory" -DefaultValue $false) -DefaultValue $false
    $networkCategory = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "NetworkCategory" -DefaultValue "Private")).Trim()
    if ($configureNetworkCategory -and $networkCategory -notin @("Public", "Private")) {
        $errors += "Network category must be Public or Private."
    }

    $configureProxy = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ConfigureProxy" -DefaultValue $false) -DefaultValue $false
    $proxyEnabled = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ProxyEnabled" -DefaultValue $false) -DefaultValue $false
    $proxyServer = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "ProxyServer" -DefaultValue "")).Trim()
    $proxyBypass = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "ProxyBypass" -DefaultValue "")).Trim()
    if ($configureProxy -and $proxyEnabled) {
        if ([string]::IsNullOrWhiteSpace($proxyServer)) {
            $errors += "Enabled proxy profiles need a proxy server."
        } elseif (-not (Test-ValidProxyServer -Server $proxyServer)) {
            $errors += "Proxy server must be a host:port value using only letters, digits, dots, colons, and hyphens."
        }
    }
    if ($configureProxy -and -not [string]::IsNullOrWhiteSpace($proxyBypass)) {
        if (-not (Test-ValidProxyBypass -Bypass $proxyBypass)) {
            $errors += "Proxy bypass list contains invalid characters."
        }
    }

    $configureDefaultPrinter = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ConfigureDefaultPrinter" -DefaultValue $false) -DefaultValue $false
    $defaultPrinterName = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "DefaultPrinterName" -DefaultValue "")).Trim()
    if ($configureDefaultPrinter -and [string]::IsNullOrWhiteSpace($defaultPrinterName)) {
        $errors += "Default printer profiles need a printer name."
    }

    $configureMappedDrives = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "ConfigureMappedDrives" -DefaultValue $false) -DefaultValue $false
    $disconnectOtherDrives = ConvertTo-ProfileBoolean -Value (Get-ProfileProperty -ProfileData $ProfileData -Name "DisconnectOtherDrives" -DefaultValue $false) -DefaultValue $false
    $mappedDriveInput = Get-ProfileProperty -ProfileData $ProfileData -Name "MappedDrives" -DefaultValue @()
    $mappedDriveValidation = Normalize-MappedDriveList -MappedDrives $mappedDriveInput
    if ($configureMappedDrives -and -not $mappedDriveValidation.IsValid) {
        $errors += $mappedDriveValidation.Message
    }

    $createdAt = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "CreatedAt" -DefaultValue "")).Trim()
    if ([string]::IsNullOrWhiteSpace($createdAt)) {
        $createdAt = (Get-Date).ToString("o")
    }
    $updatedAt = ([string](Get-ProfileProperty -ProfileData $ProfileData -Name "UpdatedAt" -DefaultValue "")).Trim()
    if ([string]::IsNullOrWhiteSpace($updatedAt)) {
        $updatedAt = $createdAt
    }

    if ($errors.Count -gt 0) {
        return [pscustomobject]@{
            IsValid = $false
            Message = ($errors -join " ")
            Profile = $null
            SafeFileName = ""
        }
    }

    $normalized = [ordered]@{
        SchemaVersion = $script:ProfileSchemaVersion
        Name = $name
        Description = $description
        AutoApply = $autoApply
        MatchSSID = $matchSsid
        MatchGatewayMac = $matchGatewayMac
        MatchNetworkId = $matchNetworkId
        MatchAllFields = $matchAllFields
        Priority = $priority
        ScheduleEnabled = $scheduleEnabled
        ScheduleTime = if ($scheduleEnabled) { $scheduleTime } else { "" }
        ScheduleDays = if ($scheduleEnabled) { ,([object[]]@($scheduleDays)) } else { ,([object[]]@()) }
        UseDHCP = $useDhcp
        IPAddress = $ipAddress
        SubnetMask = $subnetMask
        Gateway = $gateway
        PrefixLength = if ($useDhcp) { "" } else { [string]$prefix }
        AdditionalAddresses = [object[]]@($additionalValidation.Addresses)
        UseDHCPForDNS = $useDnsAutomatic
        PrimaryDNS = $primaryDns
        SecondaryDNS = $secondaryDns
        ConfigureNetworkCategory = $configureNetworkCategory
        NetworkCategory = if ($configureNetworkCategory) { $networkCategory } else { "" }
        ConfigureProxy = $configureProxy
        ProxyEnabled = $proxyEnabled
        ProxyServer = if ($configureProxy) { $proxyServer } else { "" }
        ProxyBypass = if ($configureProxy) { $proxyBypass } else { "" }
        ConfigureDefaultPrinter = $configureDefaultPrinter
        DefaultPrinterName = if ($configureDefaultPrinter) { $defaultPrinterName } else { "" }
        ConfigureMappedDrives = $configureMappedDrives
        MappedDrives = if ($configureMappedDrives) { ,([object[]]@($mappedDriveValidation.MappedDrives)) } else { ,([object[]]@()) }
        DisconnectOtherDrives = ($configureMappedDrives -and $disconnectOtherDrives)
        CreatedAt = $createdAt
        UpdatedAt = $updatedAt
    }

    return [pscustomobject]@{
        IsValid = $true
        Message = ""
        Profile = [pscustomobject]$normalized
        SafeFileName = (Get-SafeProfileFileName -Name $name)
    }
}

function Write-ProfileFileAtomic {
    param(
        [pscustomobject]$ProfileData,
        [string]$FilePath
    )

    $directory = Split-Path -Path $FilePath -Parent
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -Path $directory -ItemType Directory -Force | Out-Null
    }

    $fileName = [System.IO.Path]::GetFileName($FilePath)
    $tempPath = Join-Path $directory ".$fileName.$([guid]::NewGuid().ToString('N')).tmp"
    $backupPath = Join-Path $directory ".$fileName.bak"

    try {
        $ProfileData | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tempPath -Encoding UTF8

        if (Test-Path -LiteralPath $FilePath) {
            [System.IO.File]::Replace($tempPath, $FilePath, $backupPath, $true)
            if (Test-Path -LiteralPath $backupPath) {
                Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
            }
        } else {
            [System.IO.File]::Move($tempPath, $FilePath)
        }
    } finally {
        if (Test-Path -LiteralPath $tempPath) {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-VerifiedLibraryPath {
    param([Parameter(Mandatory = $true)][string]$FileName)

    $path = Join-Path $script:LibraryPath $FileName
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "$FileName was not found in $script:LibraryPath."
    }

    $expected = [string]$script:BundledLibraryHashes[$FileName]
    if ([string]::IsNullOrWhiteSpace($expected)) {
        throw "$FileName has no pinned SHA256 in this NetForge build, so it wasn't loaded."
    }

    $actual = Get-FileSha256 -Path $path
    if ($actual -ne $expected.ToLowerInvariant()) {
        throw "$FileName doesn't match the file this NetForge build ships with, so it wasn't loaded. Reinstall NetForge from the release zip."
    }

    return $path
}

function Import-NetForgeQrAssembly {
    param(
        [switch]$Encoder,
        [switch]$Decoder
    )

    if ($Encoder -and -not [type]::GetType("QRCoder.QRCodeGenerator, QRCoder", $false)) {
        Add-Type -Path (Get-VerifiedLibraryPath -FileName "QRCoder.dll")
    }

    if ($Decoder -and -not [type]::GetType("ZXing.BarcodeReader, zxing", $false)) {
        Add-Type -Path (Get-VerifiedLibraryPath -FileName "zxing.dll")
    }
}

function ConvertTo-Base64Url {
    param([byte[]]$Bytes)

    if ($null -eq $Bytes) { return "" }
    return ([Convert]::ToBase64String($Bytes).TrimEnd("=") -replace "\+", "-" -replace "/", "_")
}

function ConvertFrom-Base64Url {
    param([string]$Text)

    $normalized = ([string]$Text).Trim() -replace "-", "+" -replace "_", "/"
    switch ($normalized.Length % 4) {
        2 { $normalized += "==" }
        3 { $normalized += "=" }
        1 { throw "Invalid Base64URL payload length." }
    }

    return [Convert]::FromBase64String($normalized)
}

function ConvertTo-GzipBase64Url {
    param([string]$Text)

    $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
    $stream = New-Object System.IO.MemoryStream
    $gzip = $null
    try {
        $gzip = New-Object System.IO.Compression.GzipStream -ArgumentList $stream, ([System.IO.Compression.CompressionMode]::Compress)
        $gzip.Write($bytes, 0, $bytes.Length)
        $gzip.Dispose()
        $gzip = $null
        return ConvertTo-Base64Url -Bytes $stream.ToArray()
    } finally {
        if ($gzip) { $gzip.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
}

function ConvertFrom-GzipBase64Url {
    param([string]$Text)

    $bytes = ConvertFrom-Base64Url -Text $Text
    $inputStream = New-Object System.IO.MemoryStream -ArgumentList @(,$bytes)
    $gzip = $null
    $outputStream = New-Object System.IO.MemoryStream
    try {
        $gzip = New-Object System.IO.Compression.GzipStream -ArgumentList $inputStream, ([System.IO.Compression.CompressionMode]::Decompress)
        $buffer = New-Object byte[] 4096
        $maxDecompressed = 1 * 1024 * 1024
        $totalRead = 0
        while (($read = $gzip.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $totalRead += $read
            if ($totalRead -gt $maxDecompressed) { throw "Decompressed payload exceeds 1 MB limit." }
            $outputStream.Write($buffer, 0, $read)
        }
        return [System.Text.Encoding]::UTF8.GetString($outputStream.ToArray())
    } finally {
        if ($gzip) { $gzip.Dispose() }
        if ($inputStream) { $inputStream.Dispose() }
        if ($outputStream) { $outputStream.Dispose() }
    }
}

function ConvertTo-ProfileQrPayload {
    param([pscustomobject]$ProfileData)

    $validation = Get-ProfileValidationResult -ProfileData $ProfileData
    if (-not $validation.IsValid) {
        throw $validation.Message
    }

    $envelope = [ordered]@{
        Kind = "NetForgeProfile"
        PayloadVersion = 1
        AppVersion = $script:AppVersion
        ExportedAt = (Get-Date).ToString("o")
        Profile = $validation.Profile
    }

    $json = ([pscustomobject]$envelope | ConvertTo-Json -Depth 12 -Compress)
    $payload = "$script:ProfileQrPayloadPrefix$(ConvertTo-GzipBase64Url -Text $json)"
    if ($payload.Length -gt $script:ProfileQrMaxPayloadLength) {
        throw "Profile QR payload is $($payload.Length) characters, above the $script:ProfileQrMaxPayloadLength character limit. Use JSON export for this profile."
    }

    return $payload
}

function ConvertFrom-ProfileQrPayload {
    param([string]$Payload)

    $text = ([string]$Payload).Trim()
    if (-not $text.StartsWith($script:ProfileQrPayloadPrefix, [System.StringComparison]::Ordinal)) {
        throw "QR payload is not a NetForge profile QR code."
    }

    $encoded = $text.Substring($script:ProfileQrPayloadPrefix.Length)
    $json = ConvertFrom-GzipBase64Url -Text $encoded
    $envelope = $json | ConvertFrom-Json
    if ($envelope.Kind -ne "NetForgeProfile" -or [int]$envelope.PayloadVersion -ne 1) {
        throw "Unsupported NetForge profile QR payload."
    }

    $validation = Get-ProfileValidationResult -ProfileData $envelope.Profile
    if (-not $validation.IsValid) {
        throw $validation.Message
    }

    return [pscustomobject]@{
        Profile = $validation.Profile
        SafeFileName = $validation.SafeFileName
        ExportedAt = $envelope.ExportedAt
        AppVersion = $envelope.AppVersion
    }
}

function Write-ProfileImportLog {
    param([string[]]$Lines)

    if ($script:txtDiagOutput) {
        Set-DiagOutput ($Lines -join "`n")
    }
}

function Resolve-ProfileStorePath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return "" }

    try {
        $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim())
        if (-not [System.IO.Path]::IsPathRooted($expanded)) { return "" }
        return [System.IO.Path]::GetFullPath($expanded)
    } catch {
        return ""
    }
}

function Test-SamePath {
    param(
        [string]$PathA,
        [string]$PathB
    )

    $resolvedA = Resolve-ProfileStorePath -Path $PathA
    $resolvedB = Resolve-ProfileStorePath -Path $PathB
    if ([string]::IsNullOrWhiteSpace($resolvedA) -or [string]::IsNullOrWhiteSpace($resolvedB)) { return $false }

    $trimChars = [char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $normalizedA = $resolvedA.TrimEnd($trimChars)
    $normalizedB = $resolvedB.TrimEnd($trimChars)
    return $normalizedA.Equals($normalizedB, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-FileSha256 {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return "" }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = $null
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        $hashBytes = $sha.ComputeHash($stream)
        return ([System.BitConverter]::ToString($hashBytes) -replace "-", "").ToLowerInvariant()
    } finally {
        if ($stream) { $stream.Dispose() }
        if ($sha) { $sha.Dispose() }
    }
}

function Get-KnownSettingNames {
    return @(
        'SettingsSchemaVersion',
        'ProfileStorePath',
        'UiLocale',
        'UiTheme',
        'CompactMode',
        'TimedRevert',
        'PublicIpLookupEnabled',
        'DnsBenchmarkEnabled',
        'ReleaseCheckEnabled',
        'RdapLookupEnabled',
        'ExternalSpeedTestEnabled',
        'SpeedTestEndpoint',
        'DiscordWebhookEnabled',
        'DiscordWebhookUrl',
        'DiscordWebhookUrlProtected',
        'AppRoutingPolicies',
        'PacketCaptureKeepCount',
        'DoqProxyReviewedSha256',
        'UpdatedAt'
    )
}

function Test-SettingsSchema {
    param($Settings)

    $issues = @()
    $known = Get-KnownSettingNames

    foreach ($key in @($Settings.Keys)) {
        if ($key -eq 'SettingsReadWarning') { continue }
        if ($known -notcontains $key) {
            $issues += "Unknown setting key: $key"
        }
    }

    $schemaVersion = 0
    if ($Settings.Contains('SettingsSchemaVersion')) {
        [void][int]::TryParse([string]$Settings['SettingsSchemaVersion'], [ref]$schemaVersion)
    }

    if ($schemaVersion -gt $script:SettingsSchemaVersion) {
        $issues += "Settings schema version $schemaVersion is newer than supported version $($script:SettingsSchemaVersion)."
    }

    return [pscustomobject]@{
        IsValid = ($issues.Count -eq 0)
        SchemaVersion = $schemaVersion
        Issues = $issues
    }
}

function Backup-SettingsFile {
    param(
        [string]$SettingsPath,
        [string]$ConfigDirectory,
        [string]$Reason = "migration"
    )

    if (-not (Test-Path -LiteralPath $SettingsPath -PathType Leaf)) { return $null }

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $backupName = "settings-backup-$stamp-$Reason.json"
    $backupPath = Join-Path $ConfigDirectory $backupName

    try {
        Copy-Item -LiteralPath $SettingsPath -Destination $backupPath -Force -ErrorAction Stop
        return $backupPath
    } catch {
        return $null
    }
}

function Get-AppSettings {
    param([switch]$ForSave)

    $settings = [ordered]@{}
    if (-not (Test-Path -LiteralPath $script:SettingsFile)) { return $settings }

    try {
        $rawJson = Read-TextFile -Path $script:SettingsFile
    } catch {
        # Saving now would replace every setting with the one being changed.
        if ($ForSave) { throw "settings.json could not be read, so nothing was saved. $($_.Exception.GetBaseException().Message)" }
        $settings["SettingsReadWarning"] = "Settings file could not be read: $($_.Exception.GetBaseException().Message)"
        return $settings
    }

    try {
        if ([string]::IsNullOrWhiteSpace($rawJson)) { return $settings }

        $json = $rawJson | ConvertFrom-Json
        foreach ($property in $json.PSObject.Properties) {
            $settings[$property.Name] = $property.Value
        }
    } catch {
        $quarantinePath = Backup-SettingsFile -SettingsPath $script:SettingsFile -ConfigDirectory $script:ConfigPath -Reason "corrupt"
        $quarantineNote = if ($quarantinePath) { " Quarantined to $([System.IO.Path]::GetFileName($quarantinePath))." } else { "" }
        $settings["SettingsReadWarning"] = "Settings file is corrupt: $($_.Exception.Message).$quarantineNote"
    }

    if ($settings.Count -gt 0 -and -not $settings.Contains('SettingsReadWarning')) {
        $validation = Test-SettingsSchema -Settings $settings
        if (-not $validation.IsValid) {
            foreach ($issue in $validation.Issues) {
                Write-OperationLog -Action "SettingsValidation" -Result "Warning" -Detail $issue
            }
        }
    }

    return $settings
}

function Save-AppSetting {
    param(
        [string]$Name,
        $Value
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw "Setting name is required."
    }
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) {
        New-Item -Path $script:ConfigPath -ItemType Directory -Force | Out-Null
    }

    $settings = Get-AppSettings -ForSave
    [void]$settings.Remove('SettingsReadWarning')
    if (Test-ProtectedAppSettingName -Name $Name) {
        $protectedName = Get-ProtectedAppSettingName -Name $Name
        if ([string]::IsNullOrWhiteSpace([string]$Value)) {
            [void]$settings.Remove($Name)
            [void]$settings.Remove($protectedName)
        } else {
            $settings[$protectedName] = Protect-AppSettingSecret -Value ([string]$Value)
            [void]$settings.Remove($Name)
        }
    } else {
        $settings[$Name] = $Value
    }
    $hasSchema = try { $settings.Contains('SettingsSchemaVersion') } catch { $false }
    if (-not $hasSchema) {
        Backup-SettingsFile -SettingsPath $script:SettingsFile -ConfigDirectory $script:ConfigPath -Reason "schema-upgrade" | Out-Null
    }
    $settings["SettingsSchemaVersion"] = $script:SettingsSchemaVersion
    $settings["UpdatedAt"] = (Get-Date).ToString("o")

    $tempPath = Join-Path $script:ConfigPath "settings.$([guid]::NewGuid().ToString('N')).tmp"
    $backupPath = Join-Path $script:ConfigPath "settings.bak"

    try {
        [pscustomobject]$settings | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tempPath -Encoding UTF8
        if (Test-Path -LiteralPath $script:SettingsFile) {
            [System.IO.File]::Replace($tempPath, $script:SettingsFile, $backupPath, $true)
            if (Test-Path -LiteralPath $backupPath) {
                Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
            }
        } else {
            [System.IO.File]::Move($tempPath, $script:SettingsFile)
        }
    } finally {
        if (Test-Path -LiteralPath $tempPath) {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Complete-PendingProtectedSettingMigrations {
    if ($null -eq $script:PendingProtectedSettingMigrations -or $script:PendingProtectedSettingMigrations.Count -eq 0) {
        return
    }

    foreach ($settingName in @($script:PendingProtectedSettingMigrations.Keys)) {
        try {
            Save-AppSetting -Name $settingName -Value $script:PendingProtectedSettingMigrations[$settingName]
        } catch {
            $script:SecretSettingLoadWarning = "Could not migrate protected setting '$settingName'. $($_.Exception.Message)"
        }
    }

    $script:PendingProtectedSettingMigrations = [ordered]@{}
}

Complete-PendingProtectedSettingMigrations

function Test-CapabilityAvailable {
    param(
        [string]$Name,
        [string]$Type = "Cmdlet"
    )

    switch ($Type) {
        "Cmdlet" {
            $cmd = Get-Command $Name -ErrorAction SilentlyContinue
            return [pscustomobject]@{ Name = $Name; Type = $Type; Available = ($null -ne $cmd); Detail = if ($cmd) { "Available" } else { "Not found" } }
        }
        "Module" {
            $mod = Get-Module -ListAvailable -Name $Name -ErrorAction SilentlyContinue | Select-Object -First 1
            return [pscustomobject]@{ Name = $Name; Type = $Type; Available = ($null -ne $mod); Detail = if ($mod) { "v$($mod.Version)" } else { "Not installed" } }
        }
        "Executable" {
            $exe = Get-Command $Name -ErrorAction SilentlyContinue
            return [pscustomobject]@{ Name = $Name; Type = $Type; Available = ($null -ne $exe); Detail = if ($exe) { $exe.Source } else { "Not found" } }
        }
        "Admin" {
            $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            return [pscustomobject]@{ Name = $Name; Type = $Type; Available = $isAdmin; Detail = if ($isAdmin) { "Elevated" } else { "Standard user" } }
        }
        default {
            return [pscustomobject]@{ Name = $Name; Type = $Type; Available = $false; Detail = "Unknown check type" }
        }
    }
}

function Get-CapabilityMatrix {
    $checks = @(
        Test-CapabilityAvailable -Name "Administrator" -Type "Admin"
        Test-CapabilityAvailable -Name "NetTCPIP" -Type "Module"
        Test-CapabilityAvailable -Name "DnsClient" -Type "Module"
        Test-CapabilityAvailable -Name "NetSecurity" -Type "Module"
        Test-CapabilityAvailable -Name "DhcpServer" -Type "Module"
        Test-CapabilityAvailable -Name "Get-FileHash" -Type "Cmdlet"
        Test-CapabilityAvailable -Name "Get-AuthenticodeSignature" -Type "Cmdlet"
        Test-CapabilityAvailable -Name "pktmon" -Type "Executable"
        Test-CapabilityAvailable -Name "netsh" -Type "Executable"
    )

    return $checks
}

function Format-CapabilityMatrixReport {
    param([pscustomobject[]]$Checks)

    $lines = @()
    $lines += "Capability matrix:"
    foreach ($check in $Checks) {
        $label = if ($check.Available) { "OK" } else { "UNAVAILABLE" }
        $lines += "  [$label] $($check.Name) ($($check.Type)): $($check.Detail)"
    }

    $unavailable = @($Checks | Where-Object { -not $_.Available })
    $lines += ""
    if ($unavailable.Count -eq 0) {
        $lines += "All capabilities available."
    } else {
        $lines += "$($unavailable.Count) capability(ies) unavailable. Some features may be limited."
    }

    return ($lines -join "`n")
}

function Get-AvailableLocales {
    $locales = @()
    if (-not (Test-Path -LiteralPath $script:StringsPath)) { return $locales }

    $files = @(Get-ChildItem -LiteralPath $script:StringsPath -Filter '*.json' -File -ErrorAction SilentlyContinue)
    foreach ($file in $files) {
        $locale = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
        if ($locale -match '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$') {
            $locales += $locale
        }
    }
    return @($locales | Sort-Object)
}

function Initialize-LocaleSelector {
    if (-not $script:cmbLocaleSelector) { return }

    $script:cmbLocaleSelector.Items.Clear()
    $available = Get-AvailableLocales

    foreach ($locale in $available) {
        $item = New-Object System.Windows.Controls.ComboBoxItem
        $item.Content = $locale
        $item.Tag = $locale
        [void]$script:cmbLocaleSelector.Items.Add($item)
        if ($locale -eq $script:UiLocale) {
            $script:cmbLocaleSelector.SelectedItem = $item
        }
    }

    $script:txtLocaleStatus.Text = "Current locale: $($script:UiLocale). $($script:LocalizationStatus)"
}

function Save-LocaleSelection {
    $selected = $null
    if ($script:cmbLocaleSelector -and $script:cmbLocaleSelector.SelectedItem) {
        $selected = [string]$script:cmbLocaleSelector.SelectedItem.Tag
    }

    if ([string]::IsNullOrWhiteSpace($selected)) {
        $script:txtLocaleStatus.Text = "Select a locale before saving."
        Update-Status "No locale selected" -Type Warning
        return
    }

    try {
        Save-AppSetting -Name 'UiLocale' -Value $selected
        $script:txtLocaleStatus.Text = "Locale set to $selected. Restart NetForge to apply the new language."
        Update-Status "Locale saved: $selected (restart required)" -Type Success
    } catch {
        $script:txtLocaleStatus.Text = "Failed to save locale: $($_.Exception.Message)"
        Update-Status "Locale save failed" -Type Error
    }
}

function Set-EndpointPolicyStatus {
    param([string]$Message)

    if ($script:txtEndpointPolicyStatus) {
        $script:txtEndpointPolicyStatus.Text = $Message
    }
}

function Get-EndpointLookupSwitchControls {
    return @(
        @{ Setting = 'PublicIpLookupEnabled'; Control = 'chkPublicIpLookup' },
        @{ Setting = 'DnsBenchmarkEnabled'; Control = 'chkDnsBenchmarkLookup' },
        @{ Setting = 'ReleaseCheckEnabled'; Control = 'chkReleaseCheckLookup' },
        @{ Setting = 'RdapLookupEnabled'; Control = 'chkRdapLookup' }
    )
}

function Format-EndpointLookupSummary {
    $onText = Get-UiString -Key "message.lookupOn" -DefaultValue "on"
    $offText = Get-UiString -Key "message.lookupOff" -DefaultValue "off"
    $parts = foreach ($entry in @(
        @{ Label = (Get-UiString -Key "checkbox.publicIpLookup" -DefaultValue "Public IP lookup"); Enabled = $script:PublicIpLookupEnabled },
        @{ Label = (Get-UiString -Key "checkbox.dnsBenchmarkLookup" -DefaultValue "DNS benchmark"); Enabled = $script:DnsBenchmarkEnabled },
        @{ Label = (Get-UiString -Key "checkbox.releaseCheckLookup" -DefaultValue "GitHub release check"); Enabled = $script:ReleaseCheckEnabled },
        @{ Label = (Get-UiString -Key "checkbox.rdapLookup" -DefaultValue "RDAP address lookup"); Enabled = $script:RdapLookupEnabled }
    )) {
        "$($entry.Label): $(if ($entry.Enabled) { $onText } else { $offText })"
    }
    return ($parts -join ", ")
}

function Initialize-EndpointPolicyControls {
    foreach ($entry in Get-EndpointLookupSwitchControls) {
        $checkBox = Get-Variable -Scope Script -Name $entry.Control -ValueOnly -ErrorAction SilentlyContinue
        if ($checkBox) {
            $checkBox.IsChecked = [bool](Get-Variable -Scope Script -Name $entry.Setting -ValueOnly)
        }
    }
    if ($script:btnShowPublicIP) {
        $script:btnShowPublicIP.ToolTip = Get-UiString -Key "tooltip.showPublicIp" -DefaultValue "Asks an outside service for your public address. Nothing is sent until you click."
    }
    if (-not $script:PublicIpLookupEnabled -and $script:txtConnPublicIP) {
        $script:txtConnPublicIP.Text = "Disabled"
    }
    if ($script:chkExternalSpeedTest) {
        $script:chkExternalSpeedTest.IsChecked = [bool]$script:ExternalSpeedTestEnabled
    }
    if ($script:cmbSpeedTestEndpoint) {
        $script:cmbSpeedTestEndpoint.Items.Clear()
        $selectedEndpoint = Resolve-SpeedTestEndpoint -Endpoint $script:SpeedTestEndpoint

        foreach ($endpoint in Get-SpeedTestEndpointCatalog) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = $endpoint.Name
            $item.Tag = $endpoint.Url
            [void]$script:cmbSpeedTestEndpoint.Items.Add($item)
            if ($endpoint.Url -eq $selectedEndpoint.Url) {
                $script:cmbSpeedTestEndpoint.SelectedItem = $item
            }
        }

        $script:SpeedTestEndpoint = $selectedEndpoint.Url
    }

    if ($script:btnSpeedTest) {
        $script:btnSpeedTest.IsEnabled = [bool]$script:ExternalSpeedTestEnabled
    }

    $speedLabel = if ($script:ExternalSpeedTestEnabled) { (Resolve-SpeedTestEndpoint -Endpoint $script:SpeedTestEndpoint).Name } else { "disabled" }
    Set-EndpointPolicyStatus -Message "$(Format-EndpointLookupSummary). Speed test endpoint: $speedLabel."
}

function Save-EndpointPolicySettings {
    $lookupValues = [ordered]@{}
    foreach ($entry in Get-EndpointLookupSwitchControls) {
        $checkBox = Get-Variable -Scope Script -Name $entry.Control -ValueOnly -ErrorAction SilentlyContinue
        $lookupValues[$entry.Setting] = [bool]($checkBox -and $checkBox.IsChecked -eq $true)
    }
    $publicEnabled = $lookupValues.PublicIpLookupEnabled
    $speedEnabled = ($script:chkExternalSpeedTest -and $script:chkExternalSpeedTest.IsChecked -eq $true)
    $endpointUrl = $script:SpeedTestEndpoint

    if ($script:cmbSpeedTestEndpoint -and $script:cmbSpeedTestEndpoint.SelectedItem) {
        $endpointUrl = [string]$script:cmbSpeedTestEndpoint.SelectedItem.Tag
    }

    $endpoint = Resolve-SpeedTestEndpoint -Endpoint $endpointUrl
    if (-not (Test-HttpsEndpointUri -Uri $endpoint.Url)) {
        $endpoint = Resolve-SpeedTestEndpoint -Endpoint ""
    }

    try {
        foreach ($settingName in $lookupValues.Keys) {
            Save-AppSetting -Name $settingName -Value $lookupValues[$settingName]
        }
        Save-AppSetting -Name "ExternalSpeedTestEnabled" -Value $speedEnabled
        Save-AppSetting -Name "SpeedTestEndpoint" -Value $endpoint.Url
    } catch {
        Set-EndpointPolicyStatus -Message "Policy not saved. $($_.Exception.Message)"
        Update-Status "Endpoint policy save failed" -Type Error
        return
    }

    foreach ($settingName in $lookupValues.Keys) {
        Set-Variable -Scope Script -Name $settingName -Value $lookupValues[$settingName]
    }
    $script:ExternalSpeedTestEnabled = $speedEnabled
    $script:SpeedTestEndpoint = $endpoint.Url

    if ($script:btnSpeedTest) {
        $script:btnSpeedTest.IsEnabled = $speedEnabled
    }
    # Turning the lookup back on doesn't run it; the address waits for a click on Show public IP.
    if (-not $publicEnabled -and $script:txtConnPublicIP) {
        $script:CachedPublicIP = $null
        $script:txtConnPublicIP.Text = "Disabled"
    } elseif ($publicEnabled -and $script:txtConnPublicIP -and $script:txtConnPublicIP.Text -eq "Disabled") {
        $script:txtConnPublicIP.Text = "--"
    }

    $lookupDetail = ($lookupValues.Keys | ForEach-Object { "$_=$($lookupValues[$_])" }) -join "; "
    Write-OperationLog -Action "EndpointPolicy" -Result "Saved" -Detail "$lookupDetail; ExternalSpeedTestEnabled=$speedEnabled; SpeedTestEndpoint=$($endpoint.Url)"
    Set-EndpointPolicyStatus -Message "Policy saved. $(Format-EndpointLookupSummary). Speed test endpoint: $($endpoint.Name)."
    Update-Status "Endpoint policy saved" -Type Success
}

function ConvertTo-DiscordWebhookSafeText {
    param(
        $Value,
        [int]$MaxLength = 256
    )

    if ($null -eq $Value) { return "Unknown" }
    if ($MaxLength -lt 4) { $MaxLength = 4 }

    $text = ([string]$Value).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return "Unknown" }

    $text = [regex]::Replace($text, '[\x00-\x1F\x7F]', ' ')
    $text = [regex]::Replace($text, '\s+', ' ').Trim()
    if ($text.Length -le $MaxLength) { return $text }

    return ($text.Substring(0, $MaxLength - 3) + "...")
}

function Test-DiscordWebhookUrl {
    param([string]$Url)

    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }

    $parsedUri = $null
    if (-not [System.Uri]::TryCreate($Url.Trim(), [System.UriKind]::Absolute, [ref]$parsedUri)) {
        return $false
    }

    $webhookHost = $parsedUri.Host.ToLowerInvariant()
    if ($parsedUri.Scheme -ne [System.Uri]::UriSchemeHttps) { return $false }
    if ($webhookHost -notin @("discord.com", "discordapp.com")) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($parsedUri.Query)) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($parsedUri.Fragment)) { return $false }

    $path = $parsedUri.AbsolutePath.TrimEnd("/")
    return ($path -match '^/api/webhooks/[0-9]{15,25}/[A-Za-z0-9_\.-]+$')
}

function Get-DiscordWebhookRedactedUrl {
    param([string]$Url)

    if (-not (Test-DiscordWebhookUrl -Url $Url)) {
        return "invalid Discord webhook URL"
    }

    $parsedUri = [System.Uri]$Url.Trim()
    $segments = @($parsedUri.AbsolutePath.Trim("/").Split("/"))
    $webhookId = if ($segments.Count -ge 3) { $segments[2] } else { "unknown" }
    return "$($parsedUri.Scheme)://$($parsedUri.Host)/api/webhooks/$webhookId/[redacted]"
}

function New-DiscordProfileWebhookPayload {
    param(
        [pscustomobject]$ProfileData,
        $Adapter,
        [string]$Source = "Manual"
    )

    $profileName = "Unknown"
    if ($ProfileData -and $ProfileData.PSObject.Properties["Name"]) {
        $profileName = ConvertTo-DiscordWebhookSafeText -Value $ProfileData.Name -MaxLength 256
    }

    $adapterName = "Unknown"
    if ($Adapter -and $Adapter.PSObject.Properties["Name"]) {
        $adapterName = ConvertTo-DiscordWebhookSafeText -Value $Adapter.Name -MaxLength 256
    }

    $adapterIndex = "Unknown"
    if ($Adapter -and $Adapter.PSObject.Properties["ifIndex"]) {
        $adapterIndex = ConvertTo-DiscordWebhookSafeText -Value $Adapter.ifIndex -MaxLength 32
    } elseif ($Adapter -and $Adapter.PSObject.Properties["InterfaceIndex"]) {
        $adapterIndex = ConvertTo-DiscordWebhookSafeText -Value $Adapter.InterfaceIndex -MaxLength 32
    }

    $hostName = ConvertTo-DiscordWebhookSafeText -Value $env:COMPUTERNAME -MaxLength 128
    $sourceName = ConvertTo-DiscordWebhookSafeText -Value $Source -MaxLength 64
    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", [System.Globalization.CultureInfo]::InvariantCulture)

    $fields = @(
        [ordered]@{ name = "Profile"; value = $profileName; inline = $true },
        [ordered]@{ name = "Adapter"; value = "$adapterName [$adapterIndex]"; inline = $true },
        [ordered]@{ name = "Source"; value = $sourceName; inline = $true },
        [ordered]@{ name = "Host"; value = $hostName; inline = $true },
        [ordered]@{ name = "Version"; value = $script:AppVersion; inline = $true },
        [ordered]@{ name = "Time"; value = $utcNow; inline = $true }
    )

    $payload = [ordered]@{
        username = "NetForge"
        content = "NetForge applied profile '$profileName' on $hostName."
        allowed_mentions = [ordered]@{
            parse = @()
        }
        embeds = @(
            [ordered]@{
                title = "Profile applied"
                color = 16753920
                timestamp = $utcNow
                fields = $fields
            }
        )
    }

    return ($payload | ConvertTo-Json -Depth 8 -Compress)
}

function Invoke-DiscordWebhookPost {
    param(
        [string]$WebhookUrl,
        [string]$PayloadJson,
        [string]$AppVersion
    )

    $request = $null
    $requestStream = $null
    $response = $null

    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    } catch {
        [void]$_.Exception
    }

    try {
        $request = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($WebhookUrl)
        $request.Method = "POST"
        $request.ContentType = "application/json"
        $request.UserAgent = "NetForge/$AppVersion"
        $request.Timeout = 5000
        $request.ReadWriteTimeout = 5000

        $bytes = [System.Text.Encoding]::UTF8.GetBytes($PayloadJson)
        $request.ContentLength = $bytes.Length
        $requestStream = $request.GetRequestStream()
        $requestStream.Write($bytes, 0, $bytes.Length)
        $requestStream.Dispose()
        $requestStream = $null

        $response = [System.Net.HttpWebResponse]$request.GetResponse()
        return [pscustomobject]@{
            Success = $true
            StatusCode = [int]$response.StatusCode
            Error = ""
        }
    } catch [System.Net.WebException] {
        $statusCode = 0
        if ($_.Exception.Response -is [System.Net.HttpWebResponse]) {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }

        return [pscustomobject]@{
            Success = $false
            StatusCode = $statusCode
            Error = $_.Exception.Message
        }
    } catch {
        return [pscustomobject]@{
            Success = $false
            StatusCode = 0
            Error = $_.Exception.Message
        }
    } finally {
        if ($requestStream) { $requestStream.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

function Set-DiscordWebhookStatus {
    param([string]$Message)

    if ([string]::IsNullOrWhiteSpace($Message)) {
        $Message = "Discord webhook notifications are disabled."
    }

    $script:DiscordWebhookLastStatus = $Message
    if ($script:txtDiscordWebhookStatus) {
        $script:txtDiscordWebhookStatus.Text = $Message
    }
}

function Complete-DiscordWebhookResult {
    param(
        $Result,
        [string]$RedactedUrl
    )

    if ($Result -and $Result.Success) {
        Set-DiscordWebhookStatus -Message "Last Discord webhook sent to $RedactedUrl."
        Write-OperationLog -Action "Discord profile webhook" -Result "Succeeded" -Detail "Endpoint=$RedactedUrl; StatusCode=$($Result.StatusCode)"
        return
    }

    $errorText = if ($Result -and $Result.Error) { [string]$Result.Error } else { "Unknown webhook error." }
    Set-DiscordWebhookStatus -Message "Discord webhook failed: $errorText"
    Write-OperationLog -Action "Discord profile webhook" -Result "Failed" -Detail "Endpoint=$RedactedUrl; $errorText"
}

function Initialize-DiscordWebhookControls {
    if ($script:chkDiscordWebhook) {
        $script:chkDiscordWebhook.IsChecked = [bool]$script:DiscordWebhookEnabled
    }
    if ($script:txtDiscordWebhookUrl) {
        if (-not [string]::IsNullOrWhiteSpace($script:DiscordWebhookUrl)) {
            $script:txtDiscordWebhookUrl.Text = Get-DiscordWebhookRedactedUrl -Url $script:DiscordWebhookUrl
        } else {
            $script:txtDiscordWebhookUrl.Text = ""
        }
    }

    if (-not $script:DiscordWebhookEnabled) {
        Set-DiscordWebhookStatus -Message "Discord webhook notifications are disabled."
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$script:SecretSettingLoadWarning)) {
        Set-DiscordWebhookStatus -Message "Discord webhook secret could not be read: $script:SecretSettingLoadWarning"
    } elseif (Test-DiscordWebhookUrl -Url $script:DiscordWebhookUrl) {
        Set-DiscordWebhookStatus -Message "Discord webhook enabled for $(Get-DiscordWebhookRedactedUrl -Url $script:DiscordWebhookUrl)."
    } else {
        Set-DiscordWebhookStatus -Message "Discord webhook is enabled, but the saved URL is invalid."
    }
}

function Save-DiscordWebhookSettings {
    $enabled = ($script:chkDiscordWebhook -and $script:chkDiscordWebhook.IsChecked -eq $true)
    $url = ""
    if ($script:txtDiscordWebhookUrl) {
        $url = ([string]$script:txtDiscordWebhookUrl.Text).Trim()
    }

    if (-not [string]::IsNullOrWhiteSpace($url) -and $url -match '/\[redacted\]$') {
        $url = [string]$script:DiscordWebhookUrl
    }

    if (-not [string]::IsNullOrWhiteSpace($url) -and -not (Test-DiscordWebhookUrl -Url $url)) {
        Set-DiscordWebhookStatus -Message "Discord webhook URL must be an HTTPS discord.com/api/webhooks URL."
        Write-OperationLog -Action "Discord profile webhook" -Result "Rejected" -Detail "Invalid webhook URL was not saved."
        Update-Status "Discord webhook URL rejected" -Type Warning
        return
    }

    if ($enabled -and [string]::IsNullOrWhiteSpace($url)) {
        Set-DiscordWebhookStatus -Message "Discord webhook URL is required before enabling notifications."
        Write-OperationLog -Action "Discord profile webhook" -Result "Rejected" -Detail "Webhook enable requested without a URL."
        Update-Status "Discord webhook URL required" -Type Warning
        return
    }

    $script:DiscordWebhookEnabled = $enabled
    $script:DiscordWebhookUrl = $url

    try {
        Save-AppSetting -Name "DiscordWebhookUrl" -Value $url
        Save-AppSetting -Name "DiscordWebhookEnabled" -Value $enabled
    } catch {
        $errorText = $_.Exception.Message
        Set-DiscordWebhookStatus -Message "Discord webhook settings could not be saved: $errorText"
        Write-OperationLog -Action "Discord profile webhook" -Result "Failed" -Detail "Settings save failed. $errorText"
        Update-Status "Discord webhook settings save failed" -Type Error
        return
    }

    if ($enabled) {
        $redactedUrl = Get-DiscordWebhookRedactedUrl -Url $url
        Set-DiscordWebhookStatus -Message "Discord webhook enabled for $redactedUrl."
        Write-OperationLog -Action "Discord profile webhook" -Result "Saved" -Detail "Enabled=True; Endpoint=$redactedUrl"
    } else {
        Set-DiscordWebhookStatus -Message "Discord webhook notifications are disabled."
        Write-OperationLog -Action "Discord profile webhook" -Result "Saved" -Detail "Enabled=False"
    }

    if ($script:txtDiscordWebhookUrl -and -not [string]::IsNullOrWhiteSpace($url)) {
        $script:txtDiscordWebhookUrl.Text = Get-DiscordWebhookRedactedUrl -Url $url
    }

    Update-Status "Discord webhook settings saved" -Type Success
}

function Complete-DiscordWebhookPost {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $info = if ($ErrorMessage) { [pscustomobject]@{ Success = $false; Error = $ErrorMessage } } else { @($Result)[0] }
    Complete-DiscordWebhookResult -Result $info -RedactedUrl $State.RedactedUrl
}

function Send-DiscordProfileWebhook {
    param(
        [pscustomobject]$ProfileData,
        $Adapter,
        [string]$Source = "Manual",
        [switch]$Synchronous
    )

    if (-not $script:DiscordWebhookEnabled) { return }
    if (-not (Test-DiscordWebhookUrl -Url $script:DiscordWebhookUrl)) {
        Set-DiscordWebhookStatus -Message "Discord webhook skipped because the saved URL is invalid."
        Write-OperationLog -Action "Discord profile webhook" -Result "Rejected" -Detail "Saved webhook URL is invalid."
        return
    }

    $url = [string]$script:DiscordWebhookUrl
    $redactedUrl = Get-DiscordWebhookRedactedUrl -Url $url
    $payloadJson = New-DiscordProfileWebhookPayload -ProfileData $ProfileData -Adapter $Adapter -Source $Source

    if ($Synchronous) {
        Set-DiscordWebhookStatus -Message "Sending Discord webhook to $redactedUrl..."
        $result = Invoke-DiscordWebhookPost -WebhookUrl $url -PayloadJson $payloadJson -AppVersion $script:AppVersion
        Complete-DiscordWebhookResult -Result $result -RedactedUrl $redactedUrl
        return
    }

    Set-DiscordWebhookStatus -Message "Sending Discord webhook to $redactedUrl..."

    try {
        $ps = [PowerShell]::Create()
        $postFunction = ${function:Invoke-DiscordWebhookPost}.ToString()
        $asyncScript = @"
param(
    [string]`$WebhookUrl,
    [string]`$PayloadJson,
    [string]`$AppVersion
)

function Invoke-DiscordWebhookPost {
$postFunction
}

Invoke-DiscordWebhookPost -WebhookUrl `$WebhookUrl -PayloadJson `$PayloadJson -AppVersion `$AppVersion
"@
        [void]$ps.AddScript($asyncScript).AddArgument($url).AddArgument($payloadJson).AddArgument($script:AppVersion)

        Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-DiscordWebhookPost' -State @{ RedactedUrl = $redactedUrl } -IntervalMilliseconds 500 -FinishOnCloseSeconds 10
    } catch {
        Set-DiscordWebhookStatus -Message "Discord webhook failed to start: $($_.Exception.Message)"
        Write-OperationLog -Action "Discord profile webhook" -Result "Failed" -Detail "Endpoint=$redactedUrl; $($_.Exception.Message)"
    }
}

function Test-ProfileStorePath {
    param(
        [string]$Path,
        [switch]$Create
    )

    $resolved = Resolve-ProfileStorePath -Path $Path
    if ([string]::IsNullOrWhiteSpace($resolved)) {
        return [pscustomobject]@{ IsValid = $false; Path = ""; Message = "Profile store path must be a rooted folder path." }
    }
    if (Test-Path -LiteralPath $resolved -PathType Leaf) {
        return [pscustomobject]@{ IsValid = $false; Path = $resolved; Message = "Profile store path points to a file." }
    }

    try {
        if (-not (Test-Path -LiteralPath $resolved)) {
            if ($Create) {
                New-Item -Path $resolved -ItemType Directory -Force | Out-Null
            } else {
                return [pscustomobject]@{ IsValid = $false; Path = $resolved; Message = "Profile store path does not exist." }
            }
        }

        $probePath = Join-Path $resolved ".netforge-write-test-$([guid]::NewGuid().ToString('N')).tmp"
        Set-Content -LiteralPath $probePath -Value "write-test" -Encoding UTF8
        Remove-Item -LiteralPath $probePath -Force

        return [pscustomobject]@{ IsValid = $true; Path = $resolved; Message = "Profile store is writable." }
    } catch {
        return [pscustomobject]@{ IsValid = $false; Path = $resolved; Message = "Profile store is not writable: $($_.Exception.Message)" }
    }
}

function Get-ProfileStoreHealth {
    param([string]$Path = $script:ProfilesPath)

    $pathResult = Test-ProfileStorePath -Path $Path
    $profileCount = 0
    $invalidCount = 0
    $profileFiles = @()

    if ($pathResult.IsValid) {
        $profileFiles = @(Get-ChildItem -Path $pathResult.Path -Filter "*.json" -ErrorAction SilentlyContinue)
        $profileCount = $profileFiles.Count
        foreach ($file in $profileFiles) {
            try {
                $content = Read-TextFile -Path $file.FullName | ConvertFrom-Json
                $validation = Get-ProfileValidationResult -ProfileData $content
                if (-not $validation.IsValid) { $invalidCount++ }
            } catch {
                $invalidCount++
            }
        }
    }

    $isDefault = Test-SamePath -PathA $pathResult.Path -PathB $script:DefaultProfilesPath
    $mode = if ($isDefault) { "Local" } else { "Custom/synced" }
    $message = if ($pathResult.IsValid) {
        "$mode store healthy. $profileCount profile file(s), $invalidCount invalid."
    } else {
        "$mode store problem: $($pathResult.Message)"
    }

    if (-not [string]::IsNullOrWhiteSpace($script:ProfileStoreLoadWarning)) {
        $message = "$message Startup warning: $script:ProfileStoreLoadWarning"
    }

    return [pscustomobject]@{
        IsValid = [bool]$pathResult.IsValid
        Path = $pathResult.Path
        IsDefault = $isDefault
        ProfileCount = $profileCount
        InvalidCount = $invalidCount
        Message = $message
    }
}

function Get-ProfileStoreMigrationPlan {
    param(
        [string]$SourcePath,
        [string]$TargetPath
    )

    $source = Resolve-ProfileStorePath -Path $SourcePath
    $target = Resolve-ProfileStorePath -Path $TargetPath
    $copyFiles = @()
    $skipped = @()
    $conflicts = @()
    $invalid = @()

    if ([string]::IsNullOrWhiteSpace($source) -or [string]::IsNullOrWhiteSpace($target)) {
        return [pscustomobject]@{
            CanMigrate = $false
            SourcePath = $source
            TargetPath = $target
            CopyFiles = @()
            Skipped = @()
            Conflicts = @("Source and target paths must be rooted folder paths.")
            InvalidProfiles = @()
        }
    }

    if (-not (Test-Path -LiteralPath $source)) {
        return [pscustomobject]@{
            CanMigrate = $true
            SourcePath = $source
            TargetPath = $target
            CopyFiles = @()
            Skipped = @("Source path does not exist; no profiles to copy.")
            Conflicts = @()
            InvalidProfiles = @()
        }
    }

    foreach ($file in @(Get-ChildItem -Path $source -Filter "*.json" -ErrorAction SilentlyContinue)) {
        try {
            $content = Read-TextFile -Path $file.FullName | ConvertFrom-Json
            $validation = Get-ProfileValidationResult -ProfileData $content
            if (-not $validation.IsValid) {
                $invalid += "$($file.Name): $($validation.Message)"
                continue
            }

            $targetFile = Join-Path $target $validation.SafeFileName
            if (Test-Path -LiteralPath $targetFile) {
                $sourceHash = Get-FileSha256 -Path $file.FullName
                $targetHash = Get-FileSha256 -Path $targetFile
                if ($sourceHash -eq $targetHash) {
                    $skipped += "$($validation.Profile.Name): identical file already exists at target."
                } else {
                    $conflicts += "$($validation.Profile.Name): target already has $($validation.SafeFileName)."
                }
                continue
            }

            $copyFiles += [pscustomobject]@{
                Name = $validation.Profile.Name
                SafeFileName = $validation.SafeFileName
                SourcePath = $file.FullName
                TargetPath = $targetFile
                Sha256 = Get-FileSha256 -Path $file.FullName
            }
        } catch {
            $invalid += "$($file.Name): $($_.Exception.Message)"
        }
    }

    return [pscustomobject]@{
        CanMigrate = ($conflicts.Count -eq 0)
        SourcePath = $source
        TargetPath = $target
        CopyFiles = $copyFiles
        Skipped = $skipped
        Conflicts = $conflicts
        InvalidProfiles = $invalid
    }
}

function Write-ProfileStoreBackupManifest {
    param(
        [pscustomobject]$Plan,
        [string]$ActionName
    )

    $manifestRoot = Join-Path $script:ConfigPath "ProfileStoreBackups"
    if (-not (Test-Path -LiteralPath $manifestRoot)) {
        New-Item -Path $manifestRoot -ItemType Directory -Force | Out-Null
    }

    $manifestPath = Join-Path $manifestRoot "profile-store-$((Get-Date).ToString('yyyyMMdd-HHmmss'))-$([guid]::NewGuid().ToString('N').Substring(0, 8)).json"
    $manifest = [ordered]@{
        Version = $script:AppVersion
        Action = $ActionName
        CreatedAt = (Get-Date).ToString("o")
        SourcePath = $Plan.SourcePath
        TargetPath = $Plan.TargetPath
        CanMigrate = $Plan.CanMigrate
        Copied = @($Plan.CopyFiles)
        Skipped = @($Plan.Skipped)
        Conflicts = @($Plan.Conflicts)
        InvalidProfiles = @($Plan.InvalidProfiles)
    }

    [pscustomobject]$manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    return $manifestPath
}

function Update-ProfileStoreDisplay {
    if (-not $script:txtProfileStorePath -or -not $script:txtProfileStoreStatus) { return }

    $health = Get-ProfileStoreHealth -Path $script:ProfilesPath
    $script:txtProfileStorePath.Text = if ([string]::IsNullOrWhiteSpace($health.Path)) { $script:ProfilesPath } else { $health.Path }
    $script:txtProfileStoreStatus.Text = $health.Message
    $script:txtProfileStoreStatus.Foreground = if ($health.IsValid -and $health.InvalidCount -eq 0) {
        $window.Resources["AccentGreenBrush"]
    } elseif ($health.IsValid) {
        $window.Resources["AccentOrangeBrush"]
    } else {
        $window.Resources["AccentRedBrush"]
    }
}

function Invoke-ProfileStoreChange {
    param(
        [string]$TargetPath,
        [string]$Source = "Manual"
    )

    $targetHealth = Test-ProfileStorePath -Path $TargetPath -Create
    if (-not $targetHealth.IsValid) {
        Write-ProfileImportLog -Lines @("Profile storage change rejected:", $targetHealth.Message)
        Update-Status "Profile storage change rejected" -Type Error
        Show-MessageBox -Message $targetHealth.Message -Title "Profile Storage" -Icon Error
        Update-ProfileStoreDisplay
        return $false
    }

    if (Test-SamePath -PathA $script:ProfilesPath -PathB $targetHealth.Path) {
        Save-AppSetting -Name "ProfileStorePath" -Value $targetHealth.Path
        Update-ProfileStoreDisplay
        Update-Status "Profile storage already uses $($targetHealth.Path)" -Type Success
        return $true
    }

    $plan = Get-ProfileStoreMigrationPlan -SourcePath $script:ProfilesPath -TargetPath $targetHealth.Path
    $manifestPath = Write-ProfileStoreBackupManifest -Plan $plan -ActionName $Source

    if ($plan.Conflicts.Count -gt 0) {
        $lines = @(
            "Profile storage migration blocked.",
            "Source: $($plan.SourcePath)",
            "Target: $($plan.TargetPath)",
            "Manifest: $manifestPath",
            "",
            "Conflicts:"
        ) + $plan.Conflicts
        Write-ProfileImportLog -Lines $lines
        Update-Status "Profile storage migration blocked by same-name conflicts" -Type Error
        Show-MessageBox -Message "Profile storage migration blocked by same-name conflicts. See diagnostics output for details.`n`nManifest: $manifestPath" -Title "Profile Storage Conflict" -Icon Error
        return $false
    }

    try {
        foreach ($item in $plan.CopyFiles) {
            Copy-Item -LiteralPath $item.SourcePath -Destination $item.TargetPath -ErrorAction Stop
        }

        Save-AppSetting -Name "ProfileStorePath" -Value $targetHealth.Path
        $script:ProfilesPath = $targetHealth.Path
        Refresh-ProfileList
        Update-ProfileStoreDisplay

        $lines = @(
            "Profile storage migration complete.",
            "Source: $($plan.SourcePath)",
            "Target: $($plan.TargetPath)",
            "Copied: $($plan.CopyFiles.Count)",
            "Skipped: $($plan.Skipped.Count)",
            "Invalid skipped: $($plan.InvalidProfiles.Count)",
            "Manifest: $manifestPath"
        )
        if ($plan.Skipped.Count -gt 0) {
            $lines += "Skipped:"
            $lines += $plan.Skipped
        }
        if ($plan.InvalidProfiles.Count -gt 0) {
            $lines += "Invalid profiles:"
            $lines += $plan.InvalidProfiles
        }
        Write-ProfileImportLog -Lines $lines
        Write-OperationLog -Action "Profile store migration" -Result "Succeeded" -Detail "Source=$($plan.SourcePath); Target=$($plan.TargetPath); Manifest=$manifestPath"
        Update-Status "Profile storage changed; copied $($plan.CopyFiles.Count) profile(s)" -Type Success
        return $true
    } catch {
        Write-OperationLog -Action "Profile store migration" -Result "Failed" -Detail $_.Exception.Message
        Write-ProfileImportLog -Lines @("Profile storage migration failed:", $_.Exception.Message, "Manifest: $manifestPath")
        Update-Status "Profile storage migration failed" -Type Error
        Show-MessageBox -Message "Profile storage migration failed:`n$($_.Exception.Message)`n`nOriginal profile store is still active." -Title "Profile Storage" -Icon Error
        Update-ProfileStoreDisplay
        return $false
    }
}

function Get-OneDriveProfileStore {
    $candidates = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return (Join-Path $candidate "NetForge\Profiles")
        }
    }

    return ""
}

function Invoke-ChooseProfileStore {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Choose the folder NetForge should use for profile JSON files."
    $dialog.ShowNewFolderButton = $true
    if (Test-Path -LiteralPath $script:ProfilesPath -PathType Container) {
        $dialog.SelectedPath = $script:ProfilesPath
    }

    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        [void](Invoke-ProfileStoreChange -TargetPath $dialog.SelectedPath -Source "ChooseFolder")
    }
}

function Invoke-OneDriveProfileStore {
    $oneDriveStore = Get-OneDriveProfileStore
    if ([string]::IsNullOrWhiteSpace($oneDriveStore)) {
        Update-Status "OneDrive folder was not found" -Type Warning
        Show-MessageBox -Message "No OneDrive folder was found in the current user environment." -Title "Profile Storage" -Icon Warning
        return
    }

    [void](Invoke-ProfileStoreChange -TargetPath $oneDriveStore -Source "OneDrive")
}

function Invoke-RevertProfileStore {
    [void](Invoke-ProfileStoreChange -TargetPath $script:DefaultProfilesPath -Source "RevertLocal")
}

function Get-Profiles {
    $profiles = @()
    $script:LastProfileLoadWarnings = @()
    if (Test-Path $script:ProfilesPath) {
        Get-ChildItem -Path $script:ProfilesPath -Filter "*.json" | ForEach-Object {
            $file = $_
            try {
                $content = Read-TextFile -Path $file.FullName | ConvertFrom-Json
                $validation = Get-ProfileValidationResult -ProfileData $content
                if ($validation.IsValid) {
                    $profiles += $validation.Profile
                } else {
                    $script:LastProfileLoadWarnings += "$($file.Name): $($validation.Message)"
                }
            } catch {
                $script:LastProfileLoadWarnings += "$($file.Name): $($_.Exception.Message)"
            }
        }
    }
    return $profiles
}

function Refresh-ProfileList {
    $script:lstProfiles.Items.Clear()
    $profiles = Get-Profiles

    foreach ($profile in $profiles) {
        $item = New-Object System.Windows.Controls.StackPanel
        $item.Orientation = "Vertical"
        $item.Tag = $profile

        $nameText = New-Object System.Windows.Controls.TextBlock
        $nameText.Text = $profile.Name
        $nameText.FontSize = 13
        $nameText.FontWeight = "Medium"
        $nameText.Foreground = $window.Resources["TextPrimaryBrush"]

        $descText = New-Object System.Windows.Controls.TextBlock
        $descText.Text = if ($profile.Description) { $profile.Description } else { "No description" }
        $descText.FontSize = 11
        $descText.Foreground = $window.Resources["TextSecondaryBrush"]
        $descText.Margin = "0,4,0,0"

        $item.Children.Add($nameText) | Out-Null
        $item.Children.Add($descText) | Out-Null

        $script:lstProfiles.Items.Add($item) | Out-Null
    }

    if ($profiles.Count -eq 0) {
        $emptyItem = New-Object System.Windows.Controls.TextBlock
        $emptyItem.Text = "No profiles saved. Enter a name above and click Save Profile to create one."
        $emptyItem.FontSize = 12
        $emptyItem.Foreground = $window.Resources["TextMutedBrush"]
        $emptyItem.Margin = "8,12"
        $emptyItem.TextWrapping = "Wrap"
        $script:lstProfiles.Items.Add($emptyItem) | Out-Null
    }

    # Once per set of files, so the result of a save, delete or import stays on screen.
    $loadWarnings = $script:LastProfileLoadWarnings -join "`n"
    $isNewWarning = $loadWarnings -and $loadWarnings -ne $script:ShownProfileLoadWarnings
    $script:ShownProfileLoadWarnings = $loadWarnings
    if ($isNewWarning) {
        Write-ProfileImportLog -Lines (@("Profile load skipped $($script:LastProfileLoadWarnings.Count) invalid file(s):") + $script:LastProfileLoadWarnings)
        Update-Status "Skipped $($script:LastProfileLoadWarnings.Count) invalid profile file(s); see diagnostics output" -Type Warning
    }

    Update-ProfileStoreDisplay
    if ($script:TrayIcon) {
        Update-TrayMenu
    }
    if ($script:CompactModeEnabled) {
        Apply-CompactMode -Enabled $true
    }
}

function Update-ProfileDnsWarning {
    $servers = if ($script:chkProfileDnsDHCP.IsChecked) { @() } else { @($script:txtProfileDns1.Text, $script:txtProfileDns2.Text) }
    $warning = Get-RetiredDnsWarning -Servers $servers
    $script:txtProfileDnsWarning.Text = $warning
    $script:txtProfileDnsWarning.Visibility = if ($warning) { "Visible" } else { "Collapsed" }
}

function Load-ProfileToEditor {
    $selected = $script:lstProfiles.SelectedItem
    if ($null -eq $selected) { return }

    $profile = $selected.Tag
    $script:txtProfileName.Text = $profile.Name
    $script:txtProfileDesc.Text = $profile.Description
    $script:chkProfileAutoApply.IsChecked = [bool]$profile.AutoApply
    $script:txtProfileMatchSsid.Text = if ($profile.MatchSSID) { $profile.MatchSSID } else { "" }
    $script:txtProfileGatewayMac.Text = if ($profile.MatchGatewayMac) { $profile.MatchGatewayMac } else { "" }
    $script:txtProfileMatchNetworkId.Text = if ($profile.PSObject.Properties["MatchNetworkId"] -and $profile.MatchNetworkId) { [string]$profile.MatchNetworkId } else { "" }
    $script:chkProfileMatchAll.IsChecked = [bool]($profile.PSObject.Properties["MatchAllFields"] -and $profile.MatchAllFields)
    $script:txtProfilePriority.Text = [string](Get-ProfilePriority -ProfileData $profile)
    $script:chkProfileSchedule.IsChecked = [bool]$profile.ScheduleEnabled
    $script:txtProfileScheduleTime.Text = if ($profile.ScheduleTime) { $profile.ScheduleTime } else { "08:00" }
    $scheduleDaysText = ConvertTo-ProfileScheduleDaysText -Days $profile.ScheduleDays
    $script:txtProfileScheduleDays.Text = if ([string]::IsNullOrWhiteSpace($scheduleDaysText)) { Get-UiString -Key "message.everyDay" -DefaultValue "Every day" } else { $scheduleDaysText }
    $script:chkProfileDHCP.IsChecked = $profile.UseDHCP
    $script:txtProfileIP.Text = $profile.IPAddress
    $script:txtProfileSubnet.Text = $profile.SubnetMask
    $script:txtProfileGateway.Text = $profile.Gateway
    $script:txtProfilePrefix.Text = $profile.PrefixLength
    $script:txtProfileExtraAddresses.Text = ConvertTo-AdditionalAddressText -Addresses $profile.AdditionalAddresses
    $script:chkProfileDnsDHCP.IsChecked = $profile.UseDHCPForDNS
    $script:txtProfileDns1.Text = $profile.PrimaryDNS
    $script:txtProfileDns2.Text = $profile.SecondaryDNS
    $script:chkProfileNetworkCategory.IsChecked = [bool]$profile.ConfigureNetworkCategory
    foreach ($item in @($script:cmbProfileNetworkCategory.Items)) {
        if ([string]$item.Content -eq [string]$profile.NetworkCategory) {
            $script:cmbProfileNetworkCategory.SelectedItem = $item
            break
        }
    }
    $script:chkProfileProxy.IsChecked = [bool]$profile.ConfigureProxy
    $script:chkProfileProxyEnabled.IsChecked = [bool]$profile.ProxyEnabled
    $script:txtProfileProxyServer.Text = if ($profile.ProxyServer) { $profile.ProxyServer } else { "" }
    $script:txtProfileProxyBypass.Text = if ($profile.ProxyBypass) { $profile.ProxyBypass } else { "" }
    $script:chkProfilePrinter.IsChecked = [bool]$profile.ConfigureDefaultPrinter
    $script:txtProfilePrinterName.Text = if ($profile.DefaultPrinterName) { $profile.DefaultPrinterName } else { "" }
    $script:chkProfileMappedDrives.IsChecked = [bool]$profile.ConfigureMappedDrives
    $script:txtProfileMappedDrives.Text = ConvertTo-MappedDriveText -MappedDrives $profile.MappedDrives
    $script:chkProfileDisconnectOtherDrives.IsChecked = [bool]$profile.DisconnectOtherDrives
}

function Save-Profile {
    $name = $script:txtProfileName.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($name)) {
        Show-MessageBox -Message "Please enter a profile name." -Title "Validation Error" -Icon Warning
        return
    }

    $profile = @{
        SchemaVersion = $script:ProfileSchemaVersion
        Name = $name
        Description = $script:txtProfileDesc.Text
        AutoApply = [bool]$script:chkProfileAutoApply.IsChecked
        MatchSSID = $script:txtProfileMatchSsid.Text.Trim()
        MatchGatewayMac = $script:txtProfileGatewayMac.Text.Trim()
        MatchNetworkId = $script:txtProfileMatchNetworkId.Text.Trim()
        MatchAllFields = [bool]$script:chkProfileMatchAll.IsChecked
        Priority = $script:txtProfilePriority.Text.Trim()
        ScheduleEnabled = [bool]$script:chkProfileSchedule.IsChecked
        ScheduleTime = $script:txtProfileScheduleTime.Text.Trim()
        ScheduleDays = $script:txtProfileScheduleDays.Text.Trim()
        UseDHCP = $script:chkProfileDHCP.IsChecked
        IPAddress = $script:txtProfileIP.Text
        SubnetMask = $script:txtProfileSubnet.Text
        Gateway = $script:txtProfileGateway.Text
        PrefixLength = $script:txtProfilePrefix.Text
        AdditionalAddresses = $script:txtProfileExtraAddresses.Text
        UseDHCPForDNS = $script:chkProfileDnsDHCP.IsChecked
        PrimaryDNS = $script:txtProfileDns1.Text
        SecondaryDNS = $script:txtProfileDns2.Text
        ConfigureNetworkCategory = [bool]$script:chkProfileNetworkCategory.IsChecked
        NetworkCategory = if ($script:cmbProfileNetworkCategory.SelectedItem) { [string]$script:cmbProfileNetworkCategory.SelectedItem.Content } else { "Private" }
        ConfigureProxy = [bool]$script:chkProfileProxy.IsChecked
        ProxyEnabled = [bool]$script:chkProfileProxyEnabled.IsChecked
        ProxyServer = $script:txtProfileProxyServer.Text
        ProxyBypass = $script:txtProfileProxyBypass.Text
        ConfigureDefaultPrinter = [bool]$script:chkProfilePrinter.IsChecked
        DefaultPrinterName = $script:txtProfilePrinterName.Text
        ConfigureMappedDrives = [bool]$script:chkProfileMappedDrives.IsChecked
        MappedDrives = $script:txtProfileMappedDrives.Text
        DisconnectOtherDrives = [bool]$script:chkProfileDisconnectOtherDrives.IsChecked
        CreatedAt = (Get-Date).ToString("o")
        UpdatedAt = (Get-Date).ToString("o")
    }

    $selected = $script:lstProfiles.SelectedItem
    if ($selected -and $selected.Tag -and $selected.Tag.CreatedAt) {
        $profile.CreatedAt = $selected.Tag.CreatedAt
    }

    $validation = Get-ProfileValidationResult -ProfileData ([pscustomobject]$profile)
    if (-not $validation.IsValid) {
        Update-Status "Profile validation failed: $($validation.Message)" -Type Error
        Show-MessageBox -Message $validation.Message -Title "Profile Validation Failed" -Icon Error
        return
    }

    $filePath = Join-Path $script:ProfilesPath $validation.SafeFileName
    $selectedSafeName = ""
    if ($selected -and $selected.Tag -and $selected.Tag.Name) {
        $selectedSafeName = Get-SafeProfileFileName -Name $selected.Tag.Name
    }

    if ((Test-Path -LiteralPath $filePath) -and $selectedSafeName -ne $validation.SafeFileName) {
        Update-Status "Profile '$name' already exists; select it before updating or choose another name" -Type Warning
        Write-ProfileImportLog -Lines @("Profile save rejected:", "Profile '$name' already exists at $filePath.", "Select the existing profile before updating, or choose another name.")
        return
    }

    Write-ProfileFileAtomic -ProfileData $validation.Profile -FilePath $filePath

    if (-not [string]::IsNullOrWhiteSpace($selectedSafeName) -and $selectedSafeName -ne $validation.SafeFileName) {
        $oldPath = Join-Path $script:ProfilesPath $selectedSafeName
        if (Test-Path -LiteralPath $oldPath) {
            Remove-Item -LiteralPath $oldPath -Force -ErrorAction SilentlyContinue
        }
    }

    Update-Status "Profile '$name' saved successfully" -Type Success
    Refresh-ProfileList
}

function Delete-Profile {
    $selected = $script:lstProfiles.SelectedItem
    if ($null -eq $selected) {
        Show-MessageBox -Message "Please select a profile to delete." -Title "No Selection" -Icon Warning
        return
    }

    $profile = $selected.Tag
    $result = Show-MessageBox -Message "Are you sure you want to delete profile '$($profile.Name)'?" -Title "Confirm Delete" -Buttons YesNo -Icon Question

    if ($result -eq [System.Windows.MessageBoxResult]::Yes) {
        $filePath = Get-ProfileFilePath -Name $profile.Name
        if (Test-Path $filePath) {
            Remove-Item -LiteralPath $filePath -Force
        }
        Update-Status "Profile '$($profile.Name)' deleted" -Type Success
        Refresh-ProfileList
    }
}

function Export-SelectedProfileQrCode {
    $selected = $script:lstProfiles.SelectedItem
    if ($null -eq $selected) {
        Update-Status "Select a profile before exporting a QR code" -Type Warning
        Show-MessageBox -Message "Please select a profile to export as a QR code." -Title "No Profile Selected" -Icon Warning
        return
    }

    $profile = $selected.Tag
    $safeName = ([System.IO.Path]::GetFileNameWithoutExtension((Get-SafeProfileFileName -Name $profile.Name)))

    $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
    $saveDialog.Filter = "PNG Images (*.png)|*.png"
    $saveDialog.FileName = "$safeName-qr.png"
    $saveDialog.Title = "Export Profile QR"

    if ($saveDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    try {
        $payload = ConvertTo-ProfileQrPayload -ProfileData $profile
        Import-NetForgeQrAssembly -Encoder

        $generator = New-Object QRCoder.QRCodeGenerator
        $qrData = $null
        $qrCode = $null
        try {
            $qrData = $generator.CreateQrCode($payload, [QRCoder.QRCodeGenerator+ECCLevel]::Q)
            $qrCode = New-Object QRCoder.PngByteQRCode -ArgumentList $qrData
            $bytes = $qrCode.GetGraphic(16)
            [System.IO.File]::WriteAllBytes($saveDialog.FileName, $bytes)
        } finally {
            if ($qrCode -and ($qrCode -is [System.IDisposable])) { $qrCode.Dispose() }
            if ($qrData -and ($qrData -is [System.IDisposable])) { $qrData.Dispose() }
            if ($generator -and ($generator -is [System.IDisposable])) { $generator.Dispose() }
        }

        Write-OperationLog -Action "Export profile QR" -Result "Succeeded" -Detail "Profile=$($profile.Name); Path=$($saveDialog.FileName); PayloadLength=$($payload.Length)"
        Update-Status "Profile QR exported to $($saveDialog.FileName)" -Type Success
    } catch {
        Write-OperationLog -Action "Export profile QR" -Result "Failed" -Detail $_.Exception.Message
        Update-Status "Profile QR export failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Profile QR export failed:`n$($_.Exception.Message)" -Title "QR Export Failed" -Icon Error
    }
}

function Import-ProfileQrCode {
    $openDialog = New-Object System.Windows.Forms.OpenFileDialog
    $openDialog.Filter = "QR Images (*.png;*.jpg;*.jpeg;*.bmp)|*.png;*.jpg;*.jpeg;*.bmp|All Files (*.*)|*.*"
    $openDialog.Title = "Import Profile QR"

    if ($openDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    try {
        Import-NetForgeQrAssembly -Decoder

        $bitmap = $null
        try {
            $bitmap = [System.Drawing.Bitmap]::FromFile($openDialog.FileName)
            $reader = New-Object ZXing.BarcodeReader
            $result = $reader.Decode($bitmap)
        } finally {
            if ($bitmap) { $bitmap.Dispose() }
        }

        if ($null -eq $result -or [string]::IsNullOrWhiteSpace($result.Text)) {
            throw "No QR code payload was found in the selected image."
        }

        $record = ConvertFrom-ProfileQrPayload -Payload $result.Text
        $filePath = Join-Path $script:ProfilesPath $record.SafeFileName
        if (Test-Path -LiteralPath $filePath) {
            throw "Profile '$($record.Profile.Name)' already exists. Delete or rename the existing profile before importing."
        }

        Write-ProfileFileAtomic -ProfileData $record.Profile -FilePath $filePath
        Write-ProfileImportLog -Lines @(
            "QR profile import complete.",
            "Source: $($openDialog.FileName)",
            "Profile: $($record.Profile.Name)",
            "ExportedAt: $($record.ExportedAt)",
            "AppVersion: $($record.AppVersion)"
        )
        Refresh-ProfileList
        Write-OperationLog -Action "Import profile QR" -Result "Succeeded" -Detail "Profile=$($record.Profile.Name); Source=$($openDialog.FileName)"
        Update-Status "Imported profile '$($record.Profile.Name)' from QR" -Type Success
    } catch {
        Write-OperationLog -Action "Import profile QR" -Result "Failed" -Detail $_.Exception.Message
        Update-Status "Profile QR import failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Profile QR import failed:`n$($_.Exception.Message)" -Title "QR Import Failed" -Icon Error
    }
}

function Get-NetworkListManagerIdentity {
    try {
        $nlm = [Activator]::CreateInstance([Type]::GetTypeFromCLSID([guid]'DCB00C01-570F-4A9B-8D69-199FDBA5723B'))
        $networks = $nlm.GetNetworks(1)

        $results = @()
        foreach ($network in $networks) {
            $name = try { [string]$network.GetName() } catch { "" }
            $networkId = try { [string]$network.GetNetworkId() } catch { "" }
            $category = try {
                switch ([int]$network.GetCategory()) {
                    0 { "Public" }
                    1 { "Private" }
                    2 { "DomainAuthenticated" }
                    default { "Unknown" }
                }
            } catch { "Unknown" }

            $results += [pscustomobject]@{
                Name = $name
                NetworkId = $networkId
                Category = $category
            }
        }
        return [pscustomobject]@{ Available = $true; Networks = $results; Error = $null }
    } catch {
        return [pscustomobject]@{ Available = $false; Networks = @(); Error = $_.Exception.Message }
    }
}

function Select-DefaultRouteAdapter {
    # The adapter Windows sends traffic through holds the default route with the lowest total metric.
    param(
        [object[]]$Adapters,
        [object[]]$Routes
    )

    $best = $null
    $bestRoute = $null
    $bestMetric = [long]::MaxValue
    foreach ($route in @($Routes | Where-Object { $null -ne $_ })) {
        $adapter = @($Adapters | Where-Object { $null -ne $_ -and $_.ifIndex -eq $route.InterfaceIndex }) | Select-Object -First 1
        if ($null -eq $adapter) { continue }
        $metric = [long]$route.RouteMetric + [long]$route.InterfaceMetric
        if ($metric -lt $bestMetric) {
            $best = $adapter
            $bestRoute = $route
            $bestMetric = $metric
        }
    }

    if ($null -eq $best) {
        $best = @($Adapters | Where-Object { $null -ne $_ }) | Select-Object -First 1
    }
    return [pscustomobject]@{ Adapter = $best; Route = $bestRoute }
}

function ConvertTo-NetworkIdText {
    param([string]$NetworkId)

    $parsed = [guid]::Empty
    if ([guid]::TryParse(([string]$NetworkId).Trim(), [ref]$parsed) -and $parsed -ne [guid]::Empty) {
        return $parsed.ToString("B").ToUpperInvariant()
    }
    return ""
}

function Get-AdapterNetworkId {
    param(
        $Adapter,
        [object[]]$Connections
    )

    $adapterGuid = [guid]::Empty
    if ($null -eq $Adapter -or -not [guid]::TryParse([string]$Adapter.InterfaceGuid, [ref]$adapterGuid)) { return "" }
    foreach ($connection in @($Connections | Where-Object { $null -ne $_ })) {
        $connectionGuid = [guid]::Empty
        if ([guid]::TryParse([string]$connection.AdapterId, [ref]$connectionGuid) -and $connectionGuid -eq $adapterGuid) {
            return ConvertTo-NetworkIdText -NetworkId ([string]$connection.NetworkId)
        }
    }
    return ""
}

function Get-NetworkListConnections {
    if (-not (Test-NativeNetworkType)) { return @() }
    try {
        return @([NetForge.NetworkList]::GetConnections())
    } catch {
        Write-OperationLog -Action "Read Network List Manager connections" -Result "Warning" -Detail $_.Exception.Message
        return @()
    }
}

function Request-GatewayNeighbor {
    # Sending a ping makes Windows resolve the gateway's MAC. Only the first 80 ms are waited
    # for, which covers ARP on a working network; the ping finishes on its own after that.
    param([string]$GatewayIp, [int]$WaitMilliseconds = 80)

    $pending = $script:GatewayNeighborPing
    if ($null -ne $pending) {
        if (-not $pending.Task.IsCompleted) { return }
        $pending.Ping.Dispose()
        $script:GatewayNeighborPing = $null
    }

    $ping = New-Object System.Net.NetworkInformation.Ping
    try {
        $task = $ping.SendPingAsync($GatewayIp, 1000)
    } catch {
        $ping.Dispose()
        Write-OperationLog -Action "Gateway lookup" -Result "Info" -Detail "Ping to $GatewayIp didn't start: $($_.Exception.Message)"
        return
    }
    $script:GatewayNeighborPing = [pscustomobject]@{ Ping = $ping; Task = $task }
    try {
        [void]$task.Wait($WaitMilliseconds)
    } catch {
        # A ping that fails (no route, gateway gone) still leaves Windows' neighbor table as it is.
        Write-OperationLog -Action "Gateway lookup" -Result "Info" -Detail "Ping to $GatewayIp failed: $($_.Exception.InnerException.Message)"
    }
}

function Get-CurrentNetworkSignature {
    $upAdapters = @(Get-CachedNetAdapterList | Where-Object { $_.Status -eq "Up" -and (Test-NetForgeAdapter -Adapter $_) })
    if ($upAdapters.Count -eq 0) { return $null }

    $defaultRoutes = @(Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue)
    $choice = Select-DefaultRouteAdapter -Adapters $upAdapters -Routes $defaultRoutes
    $activeAdapter = $choice.Adapter
    $gatewayIp = if ($choice.Route) { [string]$choice.Route.NextHop } else { "" }
    $gatewayMac = ""

    if (Test-ValidIP -IP $gatewayIp) {
        $neighbor = Get-NetNeighbor -InterfaceIndex $activeAdapter.ifIndex -IPAddress $gatewayIp -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $neighbor -or [string]::IsNullOrWhiteSpace($neighbor.LinkLayerAddress)) {
            Request-GatewayNeighbor -GatewayIp $gatewayIp
            $neighbor = Get-NetNeighbor -InterfaceIndex $activeAdapter.ifIndex -IPAddress $gatewayIp -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        if ($neighbor -and $neighbor.LinkLayerAddress) {
            $gatewayMac = ConvertTo-CleanMacAddress -MacAddress $neighbor.LinkLayerAddress
        }
    }

    $ssid = ""
    $ssidUnavailable = $false
    if ((Get-AdapterConnectionKind -Adapter $activeAdapter) -eq "WiFi") {
        $wlanState = Get-CachedWlanInterfaceState
        $wifiRow = if ($null -ne $wlanState) { Select-WlanInterfaceRow -Rows @($wlanState.Interfaces) -InterfaceGuid ([string]$activeAdapter.InterfaceGuid) } else { $null }
        if ($wifiRow -and $wifiRow.Connected -and $wifiRow.SSID -ne "--") { $ssid = [string]$wifiRow.SSID }
        $ssidUnavailable = [bool]($wifiRow -and $wifiRow.LocationDenied)
    }

    return [pscustomobject]@{
        Adapter = $activeAdapter
        SSID = $ssid
        SsidUnavailable = $ssidUnavailable
        Gateway = $gatewayIp
        GatewayMac = $gatewayMac
        NetworkId = Get-AdapterNetworkId -Adapter $activeAdapter -Connections (Get-NetworkListConnections)
        NativeReady = Test-NativeNetworkType
    }
}

function Invoke-CaptureProfileMatch {
    $signature = Get-CurrentNetworkSignature
    if ($null -eq $signature) {
        Show-MessageBox -Message "No active network signature is available to capture." -Title "No Active Network" -Icon Warning
        return
    }

    $script:chkProfileAutoApply.IsChecked = $true
    $script:txtProfileMatchSsid.Text = $signature.SSID
    $script:txtProfileGatewayMac.Text = $signature.GatewayMac
    $script:txtProfileMatchNetworkId.Text = $signature.NetworkId
    Update-Status "Captured current network match fields" -Type Success
}

function Get-ProfilePriority {
    param($ProfileData)

    $value = 0
    if ($null -ne $ProfileData -and $ProfileData.PSObject.Properties["Priority"] -and [int]::TryParse(([string]$ProfileData.Priority).Trim(), [ref]$value)) {
        return $value
    }
    return 0
}

function Get-ProfileMatchResult {
    # The one place that decides whether a profile fits the current network, for auto-apply and the inspector.
    param(
        [pscustomobject]$ProfileData,
        [pscustomobject]$Signature
    )

    if (-not [bool]$ProfileData.AutoApply) {
        return [pscustomobject]@{ Matched = $false; Status = "Disabled"; Reason = "Auto-apply not enabled."; MatchedBy = @() }
    }
    if ($null -eq $Signature) {
        return [pscustomobject]@{ Matched = $false; Status = "NoNetwork"; Reason = "No active network signature."; MatchedBy = @() }
    }

    $matchSsid = if ($ProfileData.MatchSSID) { ([string]$ProfileData.MatchSSID).Trim() } else { "" }
    $matchGatewayMac = if ($ProfileData.MatchGatewayMac) { ConvertTo-CleanMacAddress -MacAddress $ProfileData.MatchGatewayMac } else { "" }
    $matchNetworkId = if ($ProfileData.PSObject.Properties["MatchNetworkId"]) { ConvertTo-NetworkIdText -NetworkId ([string]$ProfileData.MatchNetworkId) } else { "" }
    $matchAll = $ProfileData.PSObject.Properties["MatchAllFields"] -and [bool]$ProfileData.MatchAllFields

    $rules = @()
    if ($matchSsid) {
        $rules += [pscustomobject]@{ Label = "SSID"; Rule = "SSID=$matchSsid"; Matched = ([string]$Signature.SSID -ieq $matchSsid) }
    }
    if ($matchGatewayMac) {
        $rules += [pscustomobject]@{ Label = "Gateway MAC"; Rule = "GW=$matchGatewayMac"; Matched = ([string]$Signature.GatewayMac -eq $matchGatewayMac) }
    }
    if ($matchNetworkId) {
        $rules += [pscustomobject]@{ Label = "Network ID"; Rule = "NetworkId=$matchNetworkId"; Matched = ((ConvertTo-NetworkIdText -NetworkId ([string]$Signature.NetworkId)) -eq $matchNetworkId) }
    }

    if ($rules.Count -eq 0) {
        return [pscustomobject]@{ Matched = $false; Status = "NoMatch"; Reason = "Rules: No match rules"; MatchedBy = @() }
    }

    $matchedLabels = @($rules | Where-Object { $_.Matched } | ForEach-Object { $_.Label })
    $matched = if ($matchAll) { $matchedLabels.Count -eq $rules.Count } else { $matchedLabels.Count -gt 0 }
    $allNote = if ($matchAll -and $rules.Count -gt 1) { " " + (Get-UiString -Key "message.inspectorAllFields" -DefaultValue "Every filled field must match.") } else { "" }

    if ($matched) {
        return [pscustomobject]@{ Matched = $true; Status = "Matched"; Reason = "Matched by $($matchedLabels -join ' + ').$allNote"; MatchedBy = $matchedLabels }
    }

    $ruleText = "Rules: " + (@($rules | ForEach-Object { $_.Rule }) -join ", ") + $allNote
    if ($matchSsid -and [bool]$Signature.SsidUnavailable) {
        $unavailable = Get-UiString -Key "message.inspectorSsidUnavailable" -DefaultValue "SSID unavailable because Windows location access is off."
        return [pscustomobject]@{ Matched = $false; Status = "SsidUnavailable"; Reason = "$unavailable $ruleText"; MatchedBy = $matchedLabels }
    }
    return [pscustomobject]@{ Matched = $false; Status = "NoMatch"; Reason = $ruleText; MatchedBy = $matchedLabels }
}

function Select-AutoApplyProfile {
    # Higher priority wins. A tie goes to the name that sorts first, so the choice never depends on file order.
    param(
        [object[]]$Profiles,
        [pscustomobject]$Signature
    )

    $candidates = @()
    foreach ($candidate in @($Profiles | Where-Object { $null -ne $_ })) {
        $result = Get-ProfileMatchResult -ProfileData $candidate -Signature $Signature
        if ($result.Matched) {
            $candidates += [pscustomobject]@{ Profile = $candidate; Result = $result; Priority = Get-ProfilePriority -ProfileData $candidate; Name = [string]$candidate.Name }
        }
    }

    $ordered = @($candidates | Sort-Object -Property @{ Expression = "Priority"; Descending = $true }, @{ Expression = "Name"; Descending = $false })
    $winner = if ($ordered.Count -gt 0) { $ordered[0] } else { $null }
    return [pscustomobject]@{ Winner = $winner; Matches = $ordered }
}

function Get-NetworkSignatureKey {
    param([pscustomobject]$Signature)

    if ($null -eq $Signature) { return "" }
    $adapterIndex = if ($Signature.Adapter) { [string]$Signature.Adapter.ifIndex } else { "" }
    return (@($adapterIndex, $Signature.SSID, $Signature.Gateway, $Signature.GatewayMac) | ForEach-Object { [string]$_ }) -join "|"
}

function Invoke-ApplyProfileObject {
    param(
        [pscustomobject]$ProfileData,
        $Adapter,
        [string]$Source = "Manual"
    )

    $target = Get-ProfileApplyTarget -ProfileData $ProfileData
    if (-not $target.IsValid) {
        Update-Status $target.Message -Type Error
        if ($Source -notin @("Auto", "Scheduled", "Tray", "Cli", "Rdp")) {
            Show-MessageBox -Message $target.Message -Title "Profile Validation Failed" -Icon Error
        }
        return $false
    }

    Update-Status "Applying profile '$($ProfileData.Name)'..."

    $quietApply = ($Source -in @("Auto", "Scheduled", "Tray", "Cli", "Rdp"))
    $success = Invoke-NetworkMutation -Adapter $Adapter -ActionName "Apply profile '$($ProfileData.Name)'" -Quiet:$quietApply -OfferTimedRevert:($Source -eq "Manual") -ScriptBlock {
        Invoke-AdapterIPTarget -Adapter $Adapter -Target $target
        Invoke-AdapterDNSTarget -Adapter $Adapter -Target $target
        Invoke-ProfileEnvironmentTarget -Adapter $Adapter -Target $target
    }

    if ($success) {
        $script:LastAutoAppliedProfile = if ($Source -eq "Auto") { $ProfileData.Name } else { $script:LastAutoAppliedProfile }
        $warnings = @(Get-RetiredDnsWarning -Servers $target.Servers) + @($script:NetworkApplyNotes) | Where-Object { $_ }
        if ($warnings) {
            Update-Status "Profile '$($ProfileData.Name)' applied. $($warnings -join ' ')" -Type Warning
            if ($Source -eq "Cli") { $warnings | ForEach-Object { Write-Warning $_ } }
        } else {
            Update-Status "Profile '$($ProfileData.Name)' applied successfully" -Type Success
        }
        Send-DiscordProfileWebhook -ProfileData $ProfileData -Adapter $Adapter -Source $Source -Synchronous:($Source -eq "Cli")
        if ($Source -ne "Cli" -and $script:txtAdapterName) {
            Start-OneShotTimer -DelayMilliseconds 500 -Command "Update-AdapterDisplay"
        }
        return $true
    }

    return $false
}

function Invoke-DeferredAutoApply {
    if ([string]::IsNullOrEmpty($script:AutoApplyDeferredTrigger)) { return }
    if (-not (Test-NativeNetworkType) -and -not $script:NativeTypeUnavailable) { return }

    $trigger = $script:AutoApplyDeferredTrigger
    $script:AutoApplyDeferredTrigger = ""
    Invoke-AutoApplyProfile -Trigger $trigger
}

function Invoke-AutoApplyProfile {
    param([string]$Trigger = "FallbackTimer")

    if (-not (Test-NativeNetworkType) -and -not $script:NativeTypeUnavailable) {
        # The SSID and network ID come from readers a background worker is still compiling. It runs this
        # again when it's done, so a lower-priority match on the gateway alone can't win in the meantime.
        $script:AutoApplyDeferredTrigger = $Trigger
        Write-OperationLog -Action "Profile auto-apply" -Result "Deferred" -Detail "Trigger=$Trigger"
        return
    }

    $signature = Get-CurrentNetworkSignature
    if ($null -eq $signature) {
        $script:LastAutoAppliedProfile = ""
        $script:LastAutoApplySignature = ""
        $script:LastAutoApplyAttemptKey = ""
        Write-OperationLog -Action "Profile auto-apply" -Result "NoActiveNetwork" -Detail "Trigger=$Trigger"
        return
    }

    $signatureKey = Get-NetworkSignatureKey -Signature $signature
    $selection = Select-AutoApplyProfile -Profiles (Get-Profiles) -Signature $signature
    if ($null -eq $selection.Winner) {
        $script:LastAutoAppliedProfile = ""
        $script:LastAutoApplySignature = ""
        $script:LastAutoApplyAttemptKey = ""
        Write-OperationLog -Action "Profile auto-apply" -Result "NoMatch" -Detail "Trigger=$Trigger; Signature=$signatureKey"
        return
    }

    $candidate = $selection.Winner.Profile
    if (@($selection.Matches).Count -gt 1) {
        $skipped = @($selection.Matches | Select-Object -Skip 1 | ForEach-Object { $_.Name }) -join ", "
        Write-OperationLog -Action "Profile auto-apply" -Result "MultipleMatches" -Detail "Trigger=$Trigger; Applying=$($candidate.Name); Skipped=$skipped"
    }

    $attemptKey = "$($candidate.Name)|$signatureKey"
    if ($script:LastAutoApplyAttemptKey -eq $attemptKey) {
        Write-OperationLog -Action "Profile auto-apply" -Result "Skipped" -Detail "Trigger=$Trigger; Profile=$($candidate.Name); unchanged signature"
        return
    }

    # Windows can raise several network events for one change, so a profile waits before it applies again.
    $now = Get-Date
    $lastAttempt = $script:AutoApplyLastAttempt[[string]$candidate.Name]
    if ($null -ne $lastAttempt -and ($now - $lastAttempt).TotalSeconds -lt $script:AutoApplyCooldownSec -and ($now - $lastAttempt).TotalSeconds -ge 0) {
        Write-OperationLog -Action "Profile auto-apply" -Result "Cooldown" -Detail "Trigger=$Trigger; Profile=$($candidate.Name)"
        return
    }
    $script:AutoApplyLastAttempt[[string]$candidate.Name] = $now

    Write-OperationLog -Action "Profile auto-apply" -Result "Matched" -Detail "Trigger=$Trigger; Profile=$($candidate.Name); Signature=$signatureKey"
    $applied = Invoke-ApplyProfileObject -ProfileData $candidate -Adapter $signature.Adapter -Source "Auto"
    if ($applied) {
        $script:LastAutoApplyAttemptKey = $attemptKey
        $script:LastAutoApplySignature = $signatureKey
    }
}

function Get-ScheduledProfileAdapter {
    $signature = Get-CurrentNetworkSignature
    if ($signature -and $signature.Adapter) { return $signature.Adapter }

    $selected = Get-SelectedAdapter
    if ($selected) { return $selected }

    return (Get-CachedNetAdapterList | Where-Object { $_.Status -eq "Up" -and (Test-NetForgeAdapter -Adapter $_) } | Select-Object -First 1)
}

function Invoke-ScheduledProfileSwitch {
    param(
        [datetime]$Now = (Get-Date),
        [string]$Trigger = "ScheduleTimer"
    )

    # With more than one run waiting, the latest one wins.
    $profile = $null
    $dueRun = $script:LastScheduledRunTime
    $dueNames = @()
    foreach ($candidate in Get-Profiles) {
        $run = Get-ProfileDueRun -ProfileData $candidate -Now $Now
        if ($null -eq $run -or $run -le $script:LastScheduledRunTime) { continue }
        $dueNames += $candidate.Name
        if ($run -gt $dueRun) {
            $profile = $candidate
            $dueRun = $run
        }
    }

    if ($null -eq $profile) { return }

    # The next tick tries again, so a change that is still running doesn't cost the scheduled one.
    if ($script:NetworkChangeRunning) { return }

    $adapter = Get-ScheduledProfileAdapter
    if ($null -eq $adapter) {
        Write-OperationLog -Action "Profile schedule" -Result "NoAdapter" -Detail "Trigger=$Trigger; Profile=$($profile.Name)"
        Update-Status "Scheduled profile '$($profile.Name)' is waiting for an active adapter" -Type Warning
        return
    }

    if ($dueNames.Count -gt 1) {
        $skipped = @($dueNames | Where-Object { $_ -ne $profile.Name }) -join ", "
        Write-OperationLog -Action "Profile schedule" -Result "MultipleDue" -Detail "Trigger=$Trigger; Applying=$($profile.Name); Skipped=$skipped"
    }

    Write-OperationLog -Action "Profile schedule" -Result "Due" -Detail "Trigger=$Trigger; Profile=$($profile.Name); Adapter=$($adapter.Name); Time=$($Now.ToString('o'))"
    $script:LastScheduledRunTime = $dueRun
    [void](Invoke-ApplyProfileObject -ProfileData $profile -Adapter $adapter -Source "Scheduled")
}

function Format-AutoApplyInspectorLine {
    param(
        [pscustomobject]$ProfileData,
        [pscustomobject]$Signature,
        [string]$LastAppliedName = "",
        [pscustomobject]$Selection = $null
    )

    $name = [string]$ProfileData.Name
    $result = Get-ProfileMatchResult -ProfileData $ProfileData -Signature $Signature
    if (-not $result.Matched) {
        return [pscustomobject]@{ Name = $name; Status = $result.Status; Reason = $result.Reason }
    }

    $status = if ($name -eq $LastAppliedName) { "Active" } else { "Matched" }
    $reason = $result.Reason
    $ranked = if ($null -ne $Selection) { @($Selection.Matches) } else { @() }
    if ($ranked.Count -gt 1 -and $null -ne $Selection.Winner) {
        $priority = Get-ProfilePriority -ProfileData $ProfileData
        $winner = $Selection.Winner
        if ($winner.Name -eq $name) {
            $others = @($ranked | Select-Object -Skip 1)
            $otherNames = @($others | ForEach-Object { "'$($_.Name)'" }) -join ", "
            $tie = @($others | Where-Object { $_.Priority -eq $priority }).Count -gt 0
            $reason += " " + $(if ($tie) {
                (Get-UiString -Key "message.inspectorWinsByName" -DefaultValue "Wins over {0}: same priority ({1}), first by name.") -f $otherNames, $priority
            } else {
                (Get-UiString -Key "message.inspectorWinsByPriority" -DefaultValue "Wins over {0} with priority {1}.") -f $otherNames, $priority
            })
        } else {
            $status = "Outranked"
            $reason += " " + $(if ($winner.Priority -gt $priority) {
                (Get-UiString -Key "message.inspectorLosesByPriority" -DefaultValue "'{0}' wins with a higher priority ({1} vs {2}).") -f $winner.Name, $winner.Priority, $priority
            } else {
                (Get-UiString -Key "message.inspectorLosesByName" -DefaultValue "'{0}' wins: same priority ({1}), first by name.") -f $winner.Name, $priority
            })
        }
    }

    return [pscustomobject]@{ Name = $name; Status = $status; Reason = $reason }
}

function Format-AutoApplyInspectorReport {
    param(
        [pscustomobject[]]$Lines,
        [pscustomobject]$Signature,
        [string]$LastAppliedName = "",
        [pscustomobject]$NextScheduled = $null,
        [pscustomobject]$NlmIdentity = $null
    )

    $parts = @()

    if ($null -ne $Signature) {
        $sigParts = @()
        if ($Signature.SSID) {
            $sigParts += "SSID: $($Signature.SSID)"
        } elseif ([bool]$Signature.SsidUnavailable) {
            $sigParts += "SSID: " + (Get-UiString -Key "label.ssidUnavailable" -DefaultValue "SSID unavailable")
        }
        if ($Signature.Gateway) { $sigParts += "GW: $($Signature.Gateway)" }
        if ($Signature.GatewayMac) { $sigParts += "GW MAC: $($Signature.GatewayMac)" }
        if ($Signature.NetworkId) { $sigParts += "Network ID: $($Signature.NetworkId)" }
        $parts += "Network: " + ($sigParts -join " | ")
    } else {
        $parts += "Network: No active connection."
    }

    if ($null -ne $NlmIdentity -and $NlmIdentity.Available -and $NlmIdentity.Networks.Count -gt 0) {
        foreach ($nlmNet in $NlmIdentity.Networks) {
            $parts += "NLM: $($nlmNet.Name) [$($nlmNet.Category)]"
        }
    } elseif ($null -ne $NlmIdentity -and -not $NlmIdentity.Available) {
        $parts += "NLM: unavailable"
    }

    if (-not [string]::IsNullOrWhiteSpace($LastAppliedName)) {
        $parts += "Last applied: $LastAppliedName"
    }

    if ($null -ne $NextScheduled) {
        $parts += "Next scheduled: $($NextScheduled.Name), $($NextScheduled.RunTime)"
    }

    $parts += ""

    foreach ($line in $Lines) {
        $label = switch ($line.Status) {
            "Active"    { "[ACTIVE]" }
            "Matched"   { "[MATCH]" }
            "Outranked" { "[SKIP]" }
            "NoMatch"   { "[--]" }
            "SsidUnavailable" { "[N/A]" }
            "Disabled"  { "[OFF]" }
            "NoNetwork" { "[--]" }
            default     { "[--]" }
        }
        $parts += "$label $($line.Name): $($line.Reason)"
    }

    return ($parts -join "`n")
}

function Invoke-RefreshAutoApplyInspector {
    try {
        $signature = Get-CurrentNetworkSignature
        $profiles = Get-Profiles
        $lastApplied = $script:LastAutoAppliedProfile
        $selection = Select-AutoApplyProfile -Profiles $profiles -Signature $signature

        $lines = @()
        foreach ($profile in $profiles) {
            $lines += Format-AutoApplyInspectorLine -ProfileData $profile -Signature $signature -LastAppliedName $lastApplied -Selection $selection
        }

        $nextScheduled = $null
        $nextRun = [datetime]::MaxValue
        foreach ($candidate in $profiles) {
            $run = Get-ProfileNextRun -ProfileData $candidate
            if ($null -ne $run -and $run -lt $nextRun) {
                $nextRun = $run
                $nextScheduled = [pscustomobject]@{ Name = $candidate.Name; RunTime = Format-ScheduleRunTime -Run $run }
            }
        }

        $nlmIdentity = Get-NetworkListManagerIdentity
        $report = Format-AutoApplyInspectorReport -Lines $lines -Signature $signature -LastAppliedName $lastApplied -NextScheduled $nextScheduled -NlmIdentity $nlmIdentity
        $script:txtAutoApplyInspector.Text = $report
        Update-Status "Auto-apply inspector refreshed" -Type Success
    } catch {
        $script:txtAutoApplyInspector.Text = "Inspector refresh failed: $($_.Exception.Message)"
        Update-Status "Auto-apply inspector failed" -Type Error
    }
}

function Invoke-PendingNetworkChange {
    $pending = @(Get-Event | Where-Object { $_.SourceIdentifier -like "NetForge.Network*" })
    if ($pending.Count -gt 0) {
        $pending | Remove-Event
        # Windows can list an adapter a moment after announcing it, so the next few ticks look again.
        $script:AdapterListChecksLeft = 6
    }
    if ($script:AdapterListChecksLeft -gt 0) {
        $script:AdapterListChecksLeft--
        Update-AdapterListOnChange
    }

    $changes = @($pending | Where-Object { $_.SourceIdentifier -like "*Changed" })
    if ($changes.Count -eq 0) { return }

    $trigger = "NetworkAddressChanged"
    $availability = @($changes | Where-Object { $_.SourceIdentifier -eq "NetForge.NetworkAvailabilityChanged" }) | Select-Object -Last 1
    if ($availability) {
        $trigger = "NetworkAvailabilityChanged:$($availability.SourceEventArgs.IsAvailable)"
    }

    $script:CachedWlanInterfaceState = $null
    Invoke-AutoApplyProfile -Trigger $trigger
    [void](Invoke-AppRoutingPolicyRepair -Trigger $trigger)
}

function Remove-NetworkChangeSubscription {
    Get-EventSubscriber | Where-Object { $_.SourceIdentifier -like "NetForge.Network*" } | Unregister-Event
    Get-Event | Where-Object { $_.SourceIdentifier -like "NetForge.Network*" } | Remove-Event
}

function Register-NetworkChangeAutoApply {
    if ($script:NetworkChangeSubscribed) { return }

    try {
        # Subscriptions belong to the PowerShell session, so an earlier run can have left some behind.
        Remove-NetworkChangeSubscription
        # Windows raises these on a thread-pool thread, where a script block handler has no runspace
        # and the exception ends the process. Queue them instead and read the queue on the UI thread.
        foreach ($eventName in "NetworkAddressChanged", "NetworkAvailabilityChanged") {
            Register-ObjectEvent -InputObject ([System.Net.NetworkInformation.NetworkChange]) -EventName $eventName -SourceIdentifier "NetForge.$eventName" -ErrorAction Stop | Out-Null
        }
        # An adapter without a cable has no address to change, so ask Windows about the adapters too.
        try {
            foreach ($eventName in "Arrival", "Removal") {
                Register-CimIndicationEvent -Namespace "root/wmi" -ClassName "MSNdis_NotifyAdapter$eventName" -SourceIdentifier "NetForge.NetworkAdapter$eventName" -ErrorAction Stop | Out-Null
            }
        } catch {
            Write-OperationLog -Action "Adapter list events" -Result "Failed" -Detail $_.Exception.Message
        }
        $script:NetworkChangeTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:NetworkChangeTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:NetworkChangeTimer.Add_Tick({ Invoke-PendingNetworkChange })
        $script:NetworkChangeTimer.Start()
        $script:NetworkChangeSubscribed = $true
        Write-OperationLog -Action "Profile auto-apply events" -Result "Subscribed" -Detail "NetworkChange handlers registered"
    } catch {
        Write-OperationLog -Action "Profile auto-apply events" -Result "Failed" -Detail $_.Exception.Message
        Remove-NetworkChangeSubscription
        Update-Status "Network change event subscription failed; timer fallback remains active" -Type Warning
    }
}

function Unregister-NetworkChangeAutoApply {
    if (-not $script:NetworkChangeSubscribed) { return }

    try {
        $script:NetworkChangeTimer.Stop()
        Remove-NetworkChangeSubscription
        Write-OperationLog -Action "Profile auto-apply events" -Result "Unsubscribed" -Detail "NetworkChange handlers removed"
    } catch {
        Write-OperationLog -Action "Profile auto-apply events" -Result "UnsubscribeWarning" -Detail $_.Exception.Message
    } finally {
        $script:NetworkChangeTimer = $null
        $script:NetworkChangeSubscribed = $false
    }
}

function Show-ProfileDiff {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    if ([string]::IsNullOrWhiteSpace($script:txtProfileName.Text.Trim())) {
        Show-MessageBox -Message "Enter or select a profile before previewing differences." -Title "No Profile" -Icon Warning
        return
    }

    $currentAddresses = @(Get-ReplaceableAddressRows -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4)
    $currentGateway = Get-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Select-Object -First 1
    $currentDns = Get-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
    $currentInterface = Get-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1

    $currentIpMode = if ($currentInterface -and $currentInterface.Dhcp -eq "Enabled") { "DHCP" } else { "Static" }
    $targetIpMode = if ($script:chkProfileDHCP.IsChecked) { "DHCP" } else { "Static" }
    $currentDnsMode = if (-not $currentDns -or -not $currentDns.ServerAddresses -or $currentDns.ServerAddresses.Count -eq 0) { "DHCP" } else { "Static" }
    $targetDnsMode = if ($script:chkProfileDnsDHCP.IsChecked) { "DHCP" } else { "Static" }

    $lines = @("Profile: $($script:txtProfileName.Text.Trim())", "Adapter: $($adapter.Name)", "")

    function Add-DiffLine {
        param(
            [string]$Label,
            [string]$CurrentValue,
            [string]$TargetValue
        )

        $currentText = if ([string]::IsNullOrWhiteSpace($CurrentValue)) { "--" } else { $CurrentValue }
        $targetText = if ([string]::IsNullOrWhiteSpace($TargetValue)) { "--" } else { $TargetValue }
        $marker = if ($currentText -eq $targetText) { "same" } else { "change" }
        $script:profileDiffLines += "[$marker] $Label`: $currentText => $targetText"
    }

    $script:profileDiffLines = $lines
    Add-DiffLine -Label "IP Mode" -CurrentValue $currentIpMode -TargetValue $targetIpMode
    Add-DiffLine -Label "IP Address" -CurrentValue (@($currentAddresses | ForEach-Object { $_.IPAddress }) -join ", ") -TargetValue $(if ($script:chkProfileDHCP.IsChecked) { "Automatic" } else { $script:txtProfileIP.Text.Trim() })
    Add-DiffLine -Label "Prefix" -CurrentValue (@($currentAddresses | ForEach-Object { $_.PrefixLength }) -join ", ") -TargetValue $(if ($script:chkProfileDHCP.IsChecked) { "Automatic" } else { $script:txtProfilePrefix.Text.Trim() })
    Add-DiffLine -Label "Gateway" -CurrentValue $(if ($currentGateway) { $currentGateway.NextHop } else { "" }) -TargetValue $(if ($script:chkProfileDHCP.IsChecked) { "Automatic" } else { $script:txtProfileGateway.Text.Trim() })
    $targetExtras = Normalize-AdditionalAddressList -Addresses $script:txtProfileExtraAddresses.Text
    $currentExtras = @($currentAddresses | Where-Object { $_.PrefixOrigin -eq "Manual" } | Select-Object -Skip $(if ($currentIpMode -eq "DHCP") { 0 } else { 1 }) | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" })
    $targetExtraText = if ($targetExtras.IsValid) { @($targetExtras.Addresses | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }) -join ", " } else { $targetExtras.Message }
    Add-DiffLine -Label "Extra Addresses" -CurrentValue ($currentExtras -join ", ") -TargetValue $targetExtraText
    foreach ($removed in @(Get-AddressRemovalList -Adapter $adapter -Target ([pscustomobject]@{ UseDHCP = [bool]$script:chkProfileDHCP.IsChecked; IPAddress = $script:txtProfileIP.Text.Trim(); AdditionalAddresses = @($targetExtras.Addresses); ConfigureIPv6 = $false }))) {
        $script:profileDiffLines += "[remove] IP Address: $removed"
    }
    Add-DiffLine -Label "DNS Mode" -CurrentValue $currentDnsMode -TargetValue $targetDnsMode
    Add-DiffLine -Label "DNS Servers" -CurrentValue $(if ($currentDns -and $currentDns.ServerAddresses) { $currentDns.ServerAddresses -join ", " } else { "" }) -TargetValue $(if ($script:chkProfileDnsDHCP.IsChecked) { "Automatic" } else { (@($script:txtProfileDns1.Text.Trim(), $script:txtProfileDns2.Text.Trim()) | Where-Object { $_ }) -join ", " })
    if (-not $script:chkProfileDnsDHCP.IsChecked) {
        foreach ($removed in @(Get-LeftoverIPv6DnsList -Adapter $adapter -Servers @($script:txtProfileDns1.Text.Trim(), $script:txtProfileDns2.Text.Trim()))) {
            $script:profileDiffLines += "[remove] DNS Server: $removed"
        }
    }
    Add-DiffLine -Label "Auto-Apply" -CurrentValue "--" -TargetValue $(if ($script:chkProfileAutoApply.IsChecked) { "Enabled" } else { "Disabled" })
    $schedulePreview = if ($script:chkProfileSchedule.IsChecked) {
        $dayPreview = ConvertTo-ProfileScheduleDaysText -Days $script:txtProfileScheduleDays.Text
        if ([string]::IsNullOrWhiteSpace($dayPreview)) { $dayPreview = "Every day" }
        "$($script:txtProfileScheduleTime.Text.Trim()) $dayPreview"
    } else {
        "Disabled"
    }
    Add-DiffLine -Label "Schedule" -CurrentValue "--" -TargetValue $schedulePreview
    Add-DiffLine -Label "Match SSID" -CurrentValue "--" -TargetValue $script:txtProfileMatchSsid.Text.Trim()
    Add-DiffLine -Label "Gateway MAC" -CurrentValue "--" -TargetValue (ConvertTo-CleanMacAddress -MacAddress $script:txtProfileGatewayMac.Text)
    Add-DiffLine -Label "Network ID" -CurrentValue "--" -TargetValue $script:txtProfileMatchNetworkId.Text.Trim()
    Add-DiffLine -Label "Priority" -CurrentValue "--" -TargetValue $script:txtProfilePriority.Text.Trim()
    if ($script:chkProfileNetworkCategory.IsChecked) {
        $currentProfile = Get-NetConnectionProfile -InterfaceIndex $adapter.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
        $currentCategory = if ($currentProfile) { [string]$currentProfile.NetworkCategory } else { "" }
        $targetCategory = if ($script:cmbProfileNetworkCategory.SelectedItem) { [string]$script:cmbProfileNetworkCategory.SelectedItem.Content } else { "Private" }
        Add-DiffLine -Label "Network Category" -CurrentValue $currentCategory -TargetValue $targetCategory
    }
    if ($script:chkProfileProxy.IsChecked) {
        $proxy = Get-SystemProxySnapshot
        $currentProxy = if ($proxy.Enabled) { "Enabled $($proxy.Server)" } else { "Disabled" }
        $targetProxy = if ($script:chkProfileProxyEnabled.IsChecked) { "Enabled $($script:txtProfileProxyServer.Text.Trim())" } else { "Disabled" }
        Add-DiffLine -Label "System Proxy" -CurrentValue $currentProxy -TargetValue $targetProxy
        Add-DiffLine -Label "Proxy Bypass" -CurrentValue $proxy.Bypass -TargetValue $script:txtProfileProxyBypass.Text.Trim()
    }
    if ($script:chkProfilePrinter.IsChecked) {
        Add-DiffLine -Label "Default Printer" -CurrentValue (Get-DefaultPrinterName) -TargetValue $script:txtProfilePrinterName.Text.Trim()
    }
    if ($script:chkProfileMappedDrives.IsChecked) {
        $currentDrives = @(Get-MappedDriveState)
        $targetDriveText = $script:txtProfileMappedDrives.Text.Trim()
        $targetLetters = @()
        try {
            $targetLetters = @(ConvertFrom-MappedDriveText -Text $targetDriveText | ForEach-Object { $_.DriveLetter })
        } catch {
            $targetLetters = @()
        }
        $sameLetterDrives = @($currentDrives | Where-Object { $targetLetters -contains $_.DriveLetter })
        $otherDrives = @($currentDrives | Where-Object { $targetLetters -notcontains $_.DriveLetter })
        Add-DiffLine -Label "Mapped Drives" -CurrentValue (ConvertTo-MappedDriveText -MappedDrives $sameLetterDrives) -TargetValue $targetDriveText
        if ($otherDrives.Count -gt 0) {
            $otherText = @($otherDrives | ForEach-Object { "$($_.DriveLetter):" }) -join ", "
            $otherTarget = if ($script:chkProfileDisconnectOtherDrives.IsChecked) { "Disconnected" } else { $otherText }
            Add-DiffLine -Label "Other Drives" -CurrentValue $otherText -TargetValue $otherTarget
        }
    }

    $script:txtProfileDiffOutput.Text = $script:profileDiffLines -join "`n"
    $script:profileDiffLines = $null
    Update-Status "Profile diff generated" -Type Success
}

