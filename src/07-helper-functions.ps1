# ============================================================================
# HELPER FUNCTIONS
# ============================================================================
function Get-OperationLogPath {
    return (Join-Path $script:LogsPath "operations-$(Get-Date -Format 'yyyyMMdd').log")
}

function Write-OperationLog {
    param(
        [string]$Action,
        [string]$Result = "Info",
        [string]$Detail = ""
    )

    try {
        if (-not (Test-Path -LiteralPath $script:LogsPath)) {
            New-Item -Path $script:LogsPath -ItemType Directory -Force | Out-Null
        }

        $line = "{0}`t{1}`t{2}`t{3}" -f (Get-Date).ToString("o"), $Result, $Action, (($Detail -replace "`r?`n", " ") -replace "`t", " ")
        Add-Content -LiteralPath (Get-OperationLogPath) -Value $line -Encoding UTF8
    } catch {
        Write-Warning "NetForge operation log write failed: $($_.Exception.Message)"
    }
}

function Write-CrashLog {
    param(
        $Exception,
        [string]$Context = "Unhandled"
    )

    try {
        if (-not (Test-Path -LiteralPath $script:LogsPath)) {
            New-Item -Path $script:LogsPath -ItemType Directory -Force | Out-Null
        }

        $path = Join-Path $script:LogsPath "crash-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
        $exceptionText = if ($Exception -is [System.Exception]) { $Exception.ToString() } else { [string]$Exception }
        $lines = @(
            "NetForge crash log",
            "Version: $script:AppVersion",
            "Time: $((Get-Date).ToString('o'))",
            "Context: $Context",
            "",
            $exceptionText
        )
        Set-Content -LiteralPath $path -Value $lines -Encoding UTF8
        Write-OperationLog -Action "CrashLog" -Result "Error" -Detail "$Context -> $path"
        return $path
    } catch {
        Write-Warning "NetForge crash log write failed: $($_.Exception.Message)"
        return ""
    }
}

function Register-CrashHandler {
    [System.AppDomain]::CurrentDomain.add_UnhandledException({
        param($eventSource, $exceptionEvent)
        [void]$eventSource
        [void](Write-CrashLog -Exception $exceptionEvent.ExceptionObject -Context "AppDomain unhandled exception")
    })

    $window.Dispatcher.add_UnhandledException({
        param($eventSource, $dispatcherEvent)
        [void]$eventSource
        $path = Write-CrashLog -Exception $dispatcherEvent.Exception -Context "WPF dispatcher unhandled exception"
        Update-Status "Unexpected error logged to $path" -Type Error
        Show-MessageBox -Message "An unexpected error was logged to:`n$path" -Title "NetForge Error" -Icon Error
        $dispatcherEvent.Handled = $true
    })
}

function Update-Status {
    param([string]$Message, [string]$Type = "Info")

    # The log keeps the English text; the status bar shows the locale's wording.
    $displayMessage = ConvertTo-LocalizedMessage -Text $Message
    $window.Dispatcher.Invoke([action]{
        $script:txtStatusBar.Text = $displayMessage
        switch ($Type) {
            "Success" { $script:txtStatusBar.Foreground = $window.Resources["AccentGreenBrush"] }
            "Error"   { $script:txtStatusBar.Foreground = $window.Resources["AccentRedBrush"] }
            "Warning" { $script:txtStatusBar.Foreground = $window.Resources["AccentOrangeBrush"] }
            default   { $script:txtStatusBar.Foreground = $window.Resources["TextSecondaryBrush"] }
        }
    })
    Write-OperationLog -Action "Status" -Result $Type -Detail $Message
}

function Show-MessageBox {
    param(
        [string]$Message,
        [string]$Title = "NetForge",
        [System.Windows.MessageBoxButton]$Buttons = [System.Windows.MessageBoxButton]::OK,
        [System.Windows.MessageBoxImage]$Icon = [System.Windows.MessageBoxImage]::Information
    )
    return [System.Windows.MessageBox]::Show((ConvertTo-LocalizedMessage -Text $Message), (ConvertTo-LocalizedMessage -Text $Title), $Buttons, $Icon)
}

# Runs a [PowerShell] instance in the background and hands its output to a named function on the
# UI thread: -Result (array), -ErrorMessage (empty on success) and -State (the caller's hashtable,
# plus PowerShell). The tick handler must stay a plain script block. GetNewClosure() would move it
# to its own module, where $script: is empty and the app's functions can be out of reach.
function Start-OneShotTimer {
    param(
        [int]$DelayMilliseconds,
        [string]$Command
    )

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds($DelayMilliseconds)
    $timer.Tag = $Command
    $timer.Add_Tick({
        param($source, $eventInfo)
        $source.Stop()
        & $source.Tag
    })
    $timer.Start()
}

function Test-ProcessRunsOnlyScript {
    # True when PowerShell was started just for this script, so ending the process can't close a
    # console or an editor such as ISE, or cut off the rest of another script.
    param([string[]]$CommandLine, [object[]]$CallStack, [string]$ScriptPath)

    if (@($CallStack | Where-Object { $_.ScriptName -and $_.ScriptName -ne $ScriptPath }).Count -gt 0) { return $false }
    if ([System.IO.Path]::GetFileNameWithoutExtension([string]($CommandLine | Select-Object -First 1)) -notin "powershell", "pwsh") { return $false }
    $arguments = @($CommandLine | Select-Object -Skip 1)
    if ($arguments -match '^[-/]noe') { return $false }

    $scriptName = [System.IO.Path]::GetFileName($ScriptPath)
    $code = ""
    for ($i = 0; $i -lt $arguments.Count -and -not $code; $i++) {
        $rest = "$($arguments | Select-Object -Skip ($i + 1))"
        if ($arguments[$i] -match '^[-/]f(i|il|ile)?$') { return $true }
        if ($arguments[$i] -match '^[-/](c|com\w*)$') {
            $code = $rest
        } elseif ($arguments[$i] -match '^[-/]e(c|n\w*)?$') {
            try { $code = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($rest.Trim())) } catch { return $false }
        } elseif ($arguments[$i] -notmatch '^[-/]' -and $arguments[$i] -like "*$scriptName*") {
            $code = "$($arguments[$i]) $rest"
        }
    }

    # The call to this script has to be the last thing in the command, on its own or inside & { }.
    $block = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null)
    while ($block) {
        $last = $block.EndBlock.Statements | Where-Object { $_ -isnot [System.Management.Automation.Language.ExitStatementAst] -or $_.Pipeline } | Select-Object -Last 1
        if ($last -isnot [System.Management.Automation.Language.PipelineAst] -or $last.PipelineElements.Count -ne 1) { return $false }
        $command = $last.PipelineElements[0]
        if ($command -isnot [System.Management.Automation.Language.CommandAst]) { return $false }
        if ($command.GetCommandName()) { return ($command.GetCommandName() -split '[\\/]')[-1] -eq $scriptName }
        $block = $command.CommandElements[0].ScriptBlock
    }
    return $false
}

function Start-BackgroundWork {
    param(
        [Parameter(Mandatory = $true)][System.Management.Automation.PowerShell]$PowerShell,
        [Parameter(Mandatory = $true)][string]$OnCompleted,
        [hashtable]$State = @{},
        [int]$IntervalMilliseconds = 250,
        [int]$TimeoutSeconds = 0,
        [int]$FinishOnCloseSeconds = 0
    )

    $State.PowerShell = $PowerShell
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds($IntervalMilliseconds)
    $timer.Tag = @{
        PowerShell = $PowerShell
        Handle = $PowerShell.BeginInvoke()
        OnCompleted = $OnCompleted
        State = $State
        TimeoutSeconds = $TimeoutSeconds
        TimedOut = $false
        FinishOnCloseSeconds = $FinishOnCloseSeconds
        Elapsed = [System.Diagnostics.Stopwatch]::StartNew()
    }
    if ($FinishOnCloseSeconds -gt 0) {
        # Closing the app waits this long for it, see Add_Closing.
        $script:WorkToFinish = @($script:WorkToFinish | Where-Object { -not $_.Handle.IsCompleted }) + @($timer.Tag)
    }
    $timer.Add_Tick({
        param($source, $eventInfo)
        Complete-BackgroundWork -Timer $source
    })
    $timer.Start()
}

function Complete-BackgroundWork {
    param([System.Windows.Threading.DispatcherTimer]$Timer)

    $work = $Timer.Tag
    if (-not $work.Handle.IsCompleted) {
        if (-not $work.TimedOut -and $work.TimeoutSeconds -gt 0 -and $work.Elapsed.Elapsed.TotalSeconds -gt $work.TimeoutSeconds) {
            $work.TimedOut = $true
            [void]$work.PowerShell.BeginStop($null, $null)
        }
        return
    }

    $Timer.Stop()
    $result = @()
    $errorMessage = ""
    try {
        $result = @($work.PowerShell.EndInvoke($work.Handle))
    } catch {
        $errorMessage = $_.Exception.GetBaseException().Message
    } finally {
        $work.PowerShell.Dispose()
    }
    if ($work.TimedOut) {
        $errorMessage = "Timed out after $($work.TimeoutSeconds) seconds."
    }

    try {
        & $work.OnCompleted -Result $result -ErrorMessage $errorMessage -State $work.State
    } catch {
        Write-OperationLog -Action $work.OnCompleted -Result "Failed" -Detail $_.Exception.Message
        Update-Status "Could not show the result: $($_.Exception.Message)" -Type Error
    }
}

Register-CrashHandler

function Set-ThemeBrushColor {
    param(
        [string]$BrushKey,
        [string]$Color
    )

    if ([string]::IsNullOrWhiteSpace($BrushKey) -or [string]::IsNullOrWhiteSpace($Color)) { return }

    $brush = $window.Resources[$BrushKey]
    $wpfColor = [System.Windows.Media.ColorConverter]::ConvertFromString($Color)
    if ($brush -is [System.Windows.Media.SolidColorBrush] -and -not $brush.IsFrozen) {
        $brush.Color = $wpfColor
    } else {
        $replacementBrush = New-Object System.Windows.Media.SolidColorBrush $wpfColor
        $window.Resources[$BrushKey] = [System.Windows.Media.Brush]$replacementBrush
    }
}

function Apply-UiTheme {
    param([string]$ThemeName)

    $resolvedName = Resolve-UiThemeName -Name $ThemeName
    # Windows high contrast wins over the app theme so the user's own colors apply.
    $theme = if ([System.Windows.SystemParameters]::HighContrast) { Get-HighContrastTheme } else { (Get-UiThemeCatalog)[$resolvedName] }
    $script:UiTheme = $resolvedName

    $brushMap = [ordered]@{
        BgPrimaryBrush = "BgPrimary"
        BgSecondaryBrush = "BgSecondary"
        BgTertiaryBrush = "BgTertiary"
        BgStatusBrush = "BgStatus"
        BorderBrush = "BorderColor"
        AccentBlueBrush = "AccentBlue"
        AccentGreenBrush = "AccentGreen"
        AccentOrangeBrush = "AccentOrange"
        AccentRedBrush = "AccentRed"
        AccentPurpleBrush = "AccentPurple"
        TextPrimaryBrush = "TextPrimary"
        TextSecondaryBrush = "TextSecondary"
        TextMutedBrush = "TextMuted"
        ButtonHoverBrush = "ButtonHover"
        ButtonPressedBrush = "ButtonPressed"
        SuccessButtonBrush = "SuccessButton"
        SuccessButtonHoverBrush = "SuccessButtonHover"
        DangerButtonBgBrush = "DangerButtonBg"
        DangerButtonHoverBrush = "DangerButtonHover"
        DangerButtonPressedBrush = "DangerButtonPressed"
        ListItemHoverBrush = "ListItemHover"
        ListItemSelectedBrush = "ListItemSelected"
    }

    foreach ($brushKey in $brushMap.Keys) {
        Set-ThemeBrushColor -BrushKey $brushKey -Color $theme[$brushMap[$brushKey]]
    }

    $window.Background = $window.Resources["BgPrimaryBrush"]
    Write-OperationLog -Action "UI theme" -Result "Applied" -Detail $resolvedName
}

function Initialize-ThemeSelector {
    if ($null -eq $script:cmbUiTheme) {
        Apply-UiTheme -ThemeName $script:UiTheme
        return
    }

    $script:ThemeSelectorInitializing = $true
    try {
        $script:cmbUiTheme.Items.Clear()
        foreach ($themeName in Get-UiThemeNames) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = $themeName
            $item.Tag = $themeName
            [void]$script:cmbUiTheme.Items.Add($item)
            if ($themeName -eq $script:UiTheme) {
                $script:cmbUiTheme.SelectedItem = $item
            }
        }

        if ($null -eq $script:cmbUiTheme.SelectedItem -and $script:cmbUiTheme.Items.Count -gt 0) {
            $script:cmbUiTheme.SelectedIndex = 0
            $selected = $script:cmbUiTheme.SelectedItem
            if ($selected -and $selected.Tag) {
                $script:UiTheme = [string]$selected.Tag
            }
        }
    } finally {
        $script:ThemeSelectorInitializing = $false
    }

    Apply-UiTheme -ThemeName $script:UiTheme
}

function Save-UiThemeSelection {
    if ($script:ThemeSelectorInitializing -or $null -eq $script:cmbUiTheme.SelectedItem) { return }

    $themeName = Resolve-UiThemeName -Name ([string]$script:cmbUiTheme.SelectedItem.Tag)
    Apply-UiTheme -ThemeName $themeName
    try {
        Save-AppSetting -Name "UiTheme" -Value $themeName
        Update-Status "Theme set to $themeName" -Type Success
    } catch {
        Update-Status "Theme is $themeName until you close NetForge. $($_.Exception.Message)" -Type Error
    }
}

function ConvertTo-ScaledThickness {
    param(
        [System.Windows.Thickness]$Thickness,
        [double]$Scale,
        [double]$Minimum = 0
    )

    return New-Object System.Windows.Thickness -ArgumentList @(
        [Math]::Max($Minimum, [Math]::Round($Thickness.Left * $Scale, 1)),
        [Math]::Max($Minimum, [Math]::Round($Thickness.Top * $Scale, 1)),
        [Math]::Max($Minimum, [Math]::Round($Thickness.Right * $Scale, 1)),
        [Math]::Max($Minimum, [Math]::Round($Thickness.Bottom * $Scale, 1))
    )
}

function ConvertTo-CompactFontSize {
    param(
        [double]$FontSize,
        [double]$Scale,
        [double]$Minimum = 9
    )

    if ($FontSize -le 0) { return $FontSize }
    return [Math]::Max($Minimum, [Math]::Round($FontSize * $Scale, 1))
}

function Get-VisualDescendants {
    param($Root)

    $items = @()
    if ($null -eq $Root) { return $items }

    $items += $Root
    try {
        $count = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($Root)
        for ($index = 0; $index -lt $count; $index++) {
            $child = [System.Windows.Media.VisualTreeHelper]::GetChild($Root, $index)
            $items += Get-VisualDescendants -Root $child
        }
    } catch {
        return $items
    }

    return $items
}

function Get-CompactMetricKey {
    param($Element)

    return [System.Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($Element).ToString()
}

function Get-ClrPropertyValue {
    param(
        $Object,
        [string]$PropertyName
    )

    if ($null -eq $Object) { return $null }
    $property = $Object.GetType().GetProperty($PropertyName)
    if ($null -eq $property -or -not $property.CanRead) { return $null }
    return $property.GetValue($Object, $null)
}

function Set-ClrPropertyValue {
    param(
        $Object,
        [string]$PropertyName,
        $Value
    )

    if ($null -eq $Object) { return }
    $property = $Object.GetType().GetProperty($PropertyName)
    if ($null -eq $property -or -not $property.CanWrite) { return }
    $property.SetValue($Object, $Value, $null)
}

function Register-CompactOriginalMetrics {
    param($Element)

    $key = Get-CompactMetricKey -Element $Element
    if ($script:CompactOriginalMetrics.ContainsKey($key)) { return }

    $script:CompactOriginalMetrics[$key] = [pscustomobject]@{
        Margin = Get-ClrPropertyValue -Object $Element -PropertyName "Margin"
        Padding = Get-ClrPropertyValue -Object $Element -PropertyName "Padding"
        FontSize = Get-ClrPropertyValue -Object $Element -PropertyName "FontSize"
    }
}

function Apply-CompactMode {
    param([bool]$Enabled)

    $script:CompactModeEnabled = $Enabled
    $window.MinWidth = if ($Enabled) { 900 } else { 1000 }
    $window.MinHeight = if ($Enabled) { 620 } else { 700 }

    $scale = if ($Enabled) { 0.82 } else { 1.0 }
    # The window's content holds every scaled element; its chrome has no text or padding to scale.
    $compactRoot = if ($window.Content -is [System.Windows.DependencyObject]) { $window.Content } else { $window }
    foreach ($element in Get-VisualDescendants -Root $compactRoot) {
        Register-CompactOriginalMetrics -Element $element
        $key = Get-CompactMetricKey -Element $element
        $original = $script:CompactOriginalMetrics[$key]
        if ($null -eq $original) { continue }

        if ($original.Margin -is [System.Windows.Thickness]) {
            Set-ClrPropertyValue -Object $element -PropertyName "Margin" -Value (ConvertTo-ScaledThickness -Thickness $original.Margin -Scale $scale)
        }
        if ($original.Padding -is [System.Windows.Thickness]) {
            Set-ClrPropertyValue -Object $element -PropertyName "Padding" -Value (ConvertTo-ScaledThickness -Thickness $original.Padding -Scale $scale)
        }
        if ($original.FontSize -is [double]) {
            Set-ClrPropertyValue -Object $element -PropertyName "FontSize" -Value (ConvertTo-CompactFontSize -FontSize $original.FontSize -Scale $scale)
        }
    }
}

function Initialize-CompactModeControl {
    if ($null -eq $script:chkCompactMode) {
        Apply-CompactMode -Enabled $script:CompactModeEnabled
        return
    }

    $script:CompactModeInitializing = $true
    try {
        $script:chkCompactMode.IsChecked = $script:CompactModeEnabled
    } finally {
        $script:CompactModeInitializing = $false
    }

    Apply-CompactMode -Enabled $script:CompactModeEnabled
}

function Save-CompactModeSelection {
    if ($script:CompactModeInitializing) { return }

    $enabled = [bool]$script:chkCompactMode.IsChecked
    Apply-CompactMode -Enabled $enabled
    $status = if ($enabled) { "enabled" } else { "disabled" }
    try {
        Save-AppSetting -Name "CompactMode" -Value $enabled
        Update-Status "Compact mode $status" -Type Success
    } catch {
        Update-Status "Compact mode is $status until you close NetForge. $($_.Exception.Message)" -Type Error
    }
}

function Initialize-AccessibilityMetadata {
    foreach ($controlName in $script:AccessibilityNames.Keys) {
        $control = $window.FindName($controlName)
        if ($null -eq $control) { continue }
        [System.Windows.Automation.AutomationProperties]::SetName($control, $script:AccessibilityNames[$controlName])
    }

    $tabIndex = 0
    foreach ($controlName in $script:AccessibilityTabOrder) {
        $control = $window.FindName($controlName)
        if ($null -eq $control) { continue }
        if ($control -is [System.Windows.Controls.Control]) {
            $control.TabIndex = $tabIndex
            $tabIndex++
        }
    }

    if ([System.Windows.SystemParameters]::HighContrast) {
        Write-OperationLog -Action "Accessibility" -Result "HighContrast" -Detail "Windows high contrast is on, so NetForge uses the system colors instead of its theme."
    }
}

function Test-ValidIP {
    param([string]$IP)
    if ([string]::IsNullOrWhiteSpace($IP)) { return $false }
    try {
        $parsed = [System.Net.IPAddress]::Parse($IP)
        return $true
    } catch {
        return $false
    }
}

function Test-ValidIPv4Address {
    param([string]$IP)

    if ([string]::IsNullOrWhiteSpace($IP)) { return $false }
    try {
        # .NET reads "192.168.1" as 192.168.0.1 and "010.0.0.1" as 8.0.0.1, so take only the full form.
        $parsed = [System.Net.IPAddress]::Parse($IP)
        return ($parsed.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $parsed.ToString() -eq $IP)
    } catch {
        return $false
    }
}

function Test-ValidIPv4PrefixLength {
    param([int]$PrefixLength)

    return ($PrefixLength -ge 1 -and $PrefixLength -le 32)
}

function Test-ValidIPv6Address {
    param([string]$IP)

    if ([string]::IsNullOrWhiteSpace($IP)) { return $false }
    try {
        $parsed = [System.Net.IPAddress]::Parse($IP)
        return ($parsed.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6)
    } catch {
        return $false
    }
}

function Test-ValidIPv6PrefixLength {
    param([int]$PrefixLength)

    return ($PrefixLength -ge 1 -and $PrefixLength -le 128)
}

function Test-ValidDiagnosticTarget {
    param([string]$Target)

    $text = ([string]$Target).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return $false }
    if ($text.Length -gt 253) { return $false }
    return ($text -match '^[A-Za-z0-9._:\-\[\]/]+$')
}

function Test-ValidProxyServer {
    param([string]$Server)

    $text = ([string]$Server).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return $false }
    if ($text.Length -gt 260) { return $false }
    return ($text -match '^[A-Za-z0-9._:\-;=]+$')
}

function Test-ValidProxyBypass {
    param([string]$Bypass)

    $text = ([string]$Bypass).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return $true }
    if ($text.Length -gt 2000) { return $false }
    return ($text -match '^[A-Za-z0-9._;\-*<>\s]+$')
}

function Get-ApplyValidationResult {
    param(
        [bool]$IsValid,
        [string]$Message,
        [hashtable]$Data = @{}
    )

    $result = [ordered]@{
        IsValid = $IsValid
        Message = $Message
    }

    foreach ($key in $Data.Keys) {
        $result[$key] = $Data[$key]
    }

    return [pscustomobject]$result
}

function Get-AdapterInterfaceRegistryPath {
    param(
        $Adapter,
        [string]$AddressFamily
    )

    if (-not $Adapter -or -not $Adapter.InterfaceGuid) { return "" }

    $basePath = if ($AddressFamily -eq "IPv6") {
        "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces"
    } else {
        "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
    }

    $guidText = ([string]$Adapter.InterfaceGuid).Trim()
    $guidTrimmed = $guidText.Trim("{}")
    $candidateKeys = @($guidText, "{$guidTrimmed}", $guidTrimmed) | Select-Object -Unique

    foreach ($candidate in $candidateKeys) {
        $path = Join-Path $basePath $candidate
        if (Test-Path -LiteralPath $path) { return $path }
    }

    return ""
}

function Get-StaticDnsServersFromRegistry {
    param(
        $Adapter,
        [string]$AddressFamily
    )

    $path = Get-AdapterInterfaceRegistryPath -Adapter $Adapter -AddressFamily $AddressFamily
    if ([string]::IsNullOrWhiteSpace($path)) { return @() }

    try {
        $nameServer = (Get-ItemProperty -LiteralPath $path -Name NameServer -ErrorAction SilentlyContinue).NameServer
        if ([string]::IsNullOrWhiteSpace($nameServer)) { return @() }

        return @($nameServer -split '[,\s]+' | Where-Object { Test-ValidIP $_ } | Select-Object -Unique)
    } catch {
        return @()
    }
}

function Get-AdapterNetworkSnapshot {
    param(
        $Adapter,
        [string]$Reason
    )

    if ($null -eq $Adapter) {
        throw "No adapter was supplied for network snapshot."
    }

    $ipInterface = Get-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -ErrorAction Stop | Select-Object -First 1
    $addresses = @(Get-ReplaceableAddressRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 |
        ForEach-Object {
            [pscustomobject]@{
                IPAddress = $_.IPAddress
                PrefixLength = [int]$_.PrefixLength
                PrefixOrigin = [string]$_.PrefixOrigin
                AddressState = [string]$_.AddressState
            }
        })

    $ipv6Addresses = @(Get-ReplaceableAddressRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv6 |
        ForEach-Object {
            [pscustomobject]@{
                IPAddress = $_.IPAddress
                PrefixLength = [int]$_.PrefixLength
                PrefixOrigin = [string]$_.PrefixOrigin
            }
        })

    $routes = @(Get-DefaultRouteRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 |
        ForEach-Object {
            [pscustomobject]@{
                NextHop = $_.NextHop
                RouteMetric = $_.RouteMetric
                Manual = (Test-ManualRouteRow -Route $_)
            }
        })

    $ipv6Routes = @(Get-DefaultRouteRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv6 |
        ForEach-Object {
            [pscustomobject]@{
                NextHop = $_.NextHop
                RouteMetric = $_.RouteMetric
            }
        })

    # Routes a person added for other networks. Windows lists a saved route once per store.
    $staticRoutes = @(Get-NetRoute -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue |
        Where-Object { $_.DestinationPrefix -notin @("0.0.0.0/0", "::/0") -and (Test-ManualRouteRow -Route $_) } |
        ForEach-Object {
            [pscustomobject]@{
                DestinationPrefix = [string]$_.DestinationPrefix
                NextHop = [string]$_.NextHop
                RouteMetric = $_.RouteMetric
            }
        } | Sort-Object DestinationPrefix, NextHop -Unique)

    $staticDnsServers = @()
    $staticDnsServers += Get-StaticDnsServersFromRegistry -Adapter $Adapter -AddressFamily IPv4
    $staticDnsServers += Get-StaticDnsServersFromRegistry -Adapter $Adapter -AddressFamily IPv6
    $staticDnsServers = @($staticDnsServers | Where-Object { Test-ValidIP $_ } | Select-Object -Unique)

    $effectiveDnsServers = @()
    $dnsRows = @(Get-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue)
    foreach ($row in $dnsRows) {
        if ($row.ServerAddresses) {
            $effectiveDnsServers += @($row.ServerAddresses | Where-Object { Test-ValidIP $_ })
        }
    }
    $effectiveDnsServers = @($effectiveDnsServers | Select-Object -Unique)
    $networkProfile = Get-NetConnectionProfile -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue | Select-Object -First 1
    $networkCategory = if ($networkProfile) { [string]$networkProfile.NetworkCategory } else { "" }

    return [pscustomobject]@{
        CapturedAt = (Get-Date).ToString("o")
        Reason = $Reason
        InterfaceIndex = $Adapter.ifIndex
        InterfaceAlias = $Adapter.Name
        InterfaceGuid = [string]$Adapter.InterfaceGuid
        Dhcp = [string]$ipInterface.Dhcp
        IPv4Addresses = $addresses
        DefaultRoutes = $routes
        IPv6Addresses = $ipv6Addresses
        IPv6DefaultRoutes = $ipv6Routes
        StaticRoutes = $staticRoutes
        DnsAutomatic = ($staticDnsServers.Count -eq 0)
        StaticDnsServers = $staticDnsServers
        EffectiveDnsServers = $effectiveDnsServers
        Environment = [pscustomobject]@{
            NetworkCategory = $networkCategory
            Proxy = Get-SystemProxySnapshot
            DefaultPrinterName = Get-DefaultPrinterName
            MappedDrives = @(Get-MappedDriveState)
        }
    }
}

function Get-SnapshotFileKey {
    param(
        [string]$InterfaceGuid,
        $InterfaceIndex
    )

    $key = (([string]$InterfaceGuid) -replace '[^A-Za-z0-9-]', '').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($key)) {
        $index = 0
        [void][int]::TryParse([string]$InterfaceIndex, [ref]$index)
        $key = "if$index"
    }
    return $key
}

function Save-NetworkSnapshotFile {
    param(
        [pscustomobject]$Snapshot,
        [string]$Directory = $script:SnapshotsPath,
        [int]$KeepCount = $script:SnapshotKeepCount
    )

    if (-not (Test-Path -LiteralPath $Directory)) {
        New-Item -Path $Directory -ItemType Directory -Force | Out-Null
    }

    # The name sorts by capture time, so the newest files per adapter are easy to keep.
    $captured = Get-Date
    $parsedTime = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Snapshot.CapturedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsedTime)) {
        $captured = $parsedTime
    }
    $key = Get-SnapshotFileKey -InterfaceGuid $Snapshot.InterfaceGuid -InterfaceIndex $Snapshot.InterfaceIndex
    $stamp = $captured.ToUniversalTime().ToString("yyyyMMddHHmmssfff")
    $filePath = Join-Path $Directory "$key.$stamp.$([guid]::NewGuid().ToString('N').Substring(0, 8)).json"
    $tempPath = "$filePath.tmp"

    try {
        $json = ConvertTo-Json -InputObject $Snapshot -Depth 8
        [System.IO.File]::WriteAllText($tempPath, $json, (New-Object System.Text.UTF8Encoding($false)))
        # A rename on the same drive, so a crash leaves either no file or a whole one.
        [System.IO.File]::Move($tempPath, $filePath)
    } finally {
        if (Test-Path -LiteralPath $tempPath) {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        }
    }

    Get-ChildItem -LiteralPath $Directory -Filter "$key.*.json" -File -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending |
        Select-Object -Skip ([Math]::Max(1, $KeepCount)) |
        Remove-Item -Force -ErrorAction SilentlyContinue

    return $filePath
}

function Read-NetworkSnapshotFile {
    param([string]$Path)

    $snapshot = Read-TextFile -Path $Path | ConvertFrom-Json
    if ($null -eq $snapshot -or $null -eq $snapshot.PSObject.Properties["InterfaceIndex"]) {
        throw "$([System.IO.Path]::GetFileName($Path)) isn't a saved network state."
    }
    return $snapshot
}

function Get-NetworkSnapshotFiles {
    param([string]$Directory = $script:SnapshotsPath)

    if ([string]::IsNullOrWhiteSpace($Directory) -or -not (Test-Path -LiteralPath $Directory)) { return @() }

    $entries = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $Directory -Filter "*.json" -File -ErrorAction SilentlyContinue)) {
        if ($file.Name -notmatch '^([a-z0-9-]+)\.(\d{17})\.[0-9a-f]+\.json$') { continue }
        $key = $Matches[1]
        $stamp = $Matches[2]
        try {
            $snapshot = Read-NetworkSnapshotFile -Path $file.FullName
        } catch {
            continue
        }
        $entries += [pscustomobject]@{ Path = $file.FullName; Key = $key; Stamp = $stamp; Snapshot = $snapshot }
    }
    return @($entries | Sort-Object Stamp -Descending)
}

function Format-NetworkSnapshotLabel {
    param($Entry)

    $when = [string]$Entry.Snapshot.CapturedAt
    $parsedTime = [datetime]::MinValue
    if ([datetime]::TryParse($when, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsedTime)) {
        $when = $parsedTime.ToLocalTime().ToString("g")
    }
    $alias = [string]$Entry.Snapshot.InterfaceAlias
    if ([string]::IsNullOrWhiteSpace($alias)) { $alias = "#$($Entry.Snapshot.InterfaceIndex)" }
    $format = Get-UiString -Key "snapshot.labelFormat" -DefaultValue "{0}, {1}, before {2}"
    return ($format -f $alias, $when, [string]$Entry.Snapshot.Reason)
}

function Show-RestoreSnapshotButtonState {
    param([string]$SelectPath = "")

    if ($script:cmbNetworkSnapshots) {
        if ([string]::IsNullOrWhiteSpace($SelectPath) -and $script:cmbNetworkSnapshots.SelectedItem) {
            $SelectPath = [string]$script:cmbNetworkSnapshots.SelectedItem.Tag
        }
        $script:cmbNetworkSnapshots.Items.Clear()
        foreach ($entry in @(Get-NetworkSnapshotFiles)) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = Format-NetworkSnapshotLabel -Entry $entry
            $item.Tag = $entry.Path
            [void]$script:cmbNetworkSnapshots.Items.Add($item)
            if ($entry.Path -eq $SelectPath) { $script:cmbNetworkSnapshots.SelectedItem = $item }
        }
        if ($null -eq $script:cmbNetworkSnapshots.SelectedItem -and $script:cmbNetworkSnapshots.Items.Count -gt 0) {
            $script:cmbNetworkSnapshots.SelectedIndex = 0
        }
    }
    if ($script:btnRestoreNetworkState) {
        $hasSaved = $script:cmbNetworkSnapshots -and $script:cmbNetworkSnapshots.Items.Count -gt 0
        $script:btnRestoreNetworkState.IsEnabled = ($null -ne $script:LastNetworkSnapshot) -or $hasSaved
    }
}

function Get-ReplaceableAddressRows {
    param(
        [int]$InterfaceIndex,
        [string]$AddressFamily
    )

    # Windows adds and drops 169.254.x.x and fe80:: addresses by itself, so NetForge leaves them alone.
    return @(Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily $AddressFamily -ErrorAction SilentlyContinue |
        Where-Object {
            if ($AddressFamily -eq "IPv6") {
                $_.PrefixOrigin -eq "Manual" -and $_.IPAddress -ne "::1" -and $_.IPAddress -notlike "fe80:*"
            } else {
                $_.IPAddress -notlike "169.254.*" -and $_.IPAddress -ne "127.0.0.1"
            }
        })
}

function Get-DefaultRouteRows {
    param(
        [int]$InterfaceIndex,
        [string]$AddressFamily
    )

    $prefix = if ($AddressFamily -eq "IPv6") { "::/0" } else { "0.0.0.0/0" }
    return @(Get-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix $prefix -ErrorAction SilentlyContinue |
        Where-Object { $AddressFamily -ne "IPv6" -or (Test-ManualRouteRow -Route $_) })
}

function Wait-WithResponsiveWindow {
    param([int]$Milliseconds)

    $dispatcher = if ($window) { $window.Dispatcher } else { $null }
    if ($null -eq $script:WindowLoop -or $null -eq $dispatcher -or -not $dispatcher.CheckAccess() -or $dispatcher.HasShutdownStarted) {
        Start-Sleep -Milliseconds $Milliseconds
        return
    }

    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds($Milliseconds)
    $timer.Tag = $frame
    $timer.Add_Tick({
        param($sender, $e)
        $sender.Stop()
        $sender.Tag.Continue = $false
    })
    $timer.Start()
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
}

function Wait-AddressCheck {
    param(
        [int]$InterfaceIndex,
        [string[]]$IPAddress,
        [int]$TimeoutMilliseconds = 5000
    )

    # Windows asks the network whether another device already has a new address. Until it knows,
    # the address is Tentative. Returns the addresses that were still unchecked at the timeout.
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $states = @{}
        foreach ($row in @(Get-NetIPAddress -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue)) {
            $states[[string]$row.IPAddress] = [string]$row.AddressState
        }

        $duplicate = @($IPAddress | Where-Object { $states[$_] -eq "Duplicate" })
        if ($duplicate.Count -gt 0) {
            throw "$($duplicate -join ', ') is already in use by another device on this network."
        }

        $unchecked = @($IPAddress | Where-Object { $states[$_] -notin @("Preferred", "Deprecated") })
        if ($unchecked.Count -eq 0 -or $stopwatch.ElapsedMilliseconds -ge $TimeoutMilliseconds) {
            return $unchecked
        }
        Wait-WithResponsiveWindow -Milliseconds 200
    }
}

function Set-AdapterStaticAddresses {
    param(
        [int]$InterfaceIndex,
        [ValidateSet("IPv4", "IPv6")]
        [string]$AddressFamily,
        [object[]]$Addresses,
        [object[]]$Gateways,
        [switch]$SkipAddressCheck,
        # DHCP stays on: its lease address and gateway are left alone, and only typed-in ones change.
        [switch]$KeepDhcp
    )

    # The new addresses go on and pass the duplicate check first. The old ones come off only after
    # that, so a failed or conflicting address leaves the adapter as it was.
    # Windows lists IPv6 addresses in their short form, so compare that form.
    $Addresses = @($Addresses | Where-Object { $null -ne $_ } | ForEach-Object {
        [pscustomobject]@{ IPAddress = [System.Net.IPAddress]::Parse($_.IPAddress).ToString(); PrefixLength = [int]$_.PrefixLength }
    })
    $Gateways = @($Gateways | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace($_.NextHop) } | ForEach-Object {
        [pscustomobject]@{ NextHop = [System.Net.IPAddress]::Parse($_.NextHop).ToString(); RouteMetric = $_.RouteMetric }
    })
    $wanted = @($Addresses | ForEach-Object { $_.IPAddress })
    $current = Get-ReplaceableAddressRows -InterfaceIndex $InterfaceIndex -AddressFamily $AddressFamily

    $added = @()
    foreach ($address in $Addresses) {
        $existing = $current | Where-Object { $_.IPAddress -eq $address.IPAddress } | Select-Object -First 1
        if ($existing -and $existing.PrefixOrigin -eq "Manual") {
            if ([int]$existing.PrefixLength -ne [int]$address.PrefixLength) {
                Set-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $address.IPAddress -PrefixLength $address.PrefixLength -ErrorAction Stop
            }
            continue
        }
        if ($existing -and $KeepDhcp) { continue }
        if ($existing) {
            # The same address from DHCP. It has to go before it can be added as a fixed one.
            Remove-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $address.IPAddress -Confirm:$false -ErrorAction SilentlyContinue
        }
        $null = New-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $address.IPAddress -PrefixLength $address.PrefixLength -ErrorAction Stop
        $added += $address.IPAddress
    }

    $unchecked = @(if ($added.Count -gt 0 -and -not $SkipAddressCheck) { Wait-AddressCheck -InterfaceIndex $InterfaceIndex -IPAddress $added })
    if ($unchecked.Count -gt 0) {
        $script:NetworkApplyNotes += "Windows hasn't checked $($unchecked -join ', ') for a conflict yet."
    }

    $currentRoutes = Get-DefaultRouteRows -InterfaceIndex $InterfaceIndex -AddressFamily $AddressFamily
    $prefix = if ($AddressFamily -eq "IPv6") { "::/0" } else { "0.0.0.0/0" }
    foreach ($gateway in $Gateways) {
        $existing = $currentRoutes | Where-Object { $_.NextHop -eq $gateway.NextHop } | Select-Object -First 1
        if ($existing -and (Test-ManualRouteRow -Route $existing)) {
            if ($null -ne $gateway.RouteMetric -and [int]$existing.RouteMetric -ne [int]$gateway.RouteMetric) {
                Set-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix $prefix -NextHop $gateway.NextHop -RouteMetric $gateway.RouteMetric -Confirm:$false -ErrorAction Stop
            }
            continue
        }
        if ($existing) {
            Remove-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix $prefix -NextHop $gateway.NextHop -Confirm:$false -ErrorAction SilentlyContinue
        }
        $routeParams = @{ InterfaceIndex = $InterfaceIndex; DestinationPrefix = $prefix; NextHop = $gateway.NextHop; ErrorAction = "Stop" }
        if ($null -ne $gateway.RouteMetric) { $routeParams.RouteMetric = $gateway.RouteMetric }
        $null = New-NetRoute @routeParams
    }

    $gatewayAddresses = @($Gateways | ForEach-Object { $_.NextHop })
    Get-DefaultRouteRows -InterfaceIndex $InterfaceIndex -AddressFamily $AddressFamily |
        Where-Object { $_.NextHop -notin $gatewayAddresses -and (-not $KeepDhcp -or (Test-ManualRouteRow -Route $_)) } |
        Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
    Get-ReplaceableAddressRows -InterfaceIndex $InterfaceIndex -AddressFamily $AddressFamily |
        Where-Object { $_.IPAddress -notin $wanted -and (-not $KeepDhcp -or $_.PrefixOrigin -eq "Manual") } |
        Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
}

function Enable-DhcpStaticCoexistence {
    param([int]$InterfaceIndex)

    # Without it, adding a fixed address turns DHCP off and drops the lease. The setting is kept
    # across restarts. Documented under "netsh interface ipv4 set interface".
    $output = netsh interface ipv4 set interface $InterfaceIndex dhcpstaticipcoexistence=enabled 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "Windows wouldn't keep a fixed address beside DHCP on this adapter. $($output.Trim())"
    }
}

function Set-AdapterStaticRoutes {
    param(
        [int]$InterfaceIndex,
        [object[]]$Routes
    )

    # Only routes a person added are touched. Default gateways are restored with the addresses.
    $Routes = @($Routes | Where-Object { $null -ne $_ })
    $current = @(Get-NetRoute -InterfaceIndex $InterfaceIndex -ErrorAction SilentlyContinue |
        Where-Object { $_.DestinationPrefix -notin @("0.0.0.0/0", "::/0") -and (Test-ManualRouteRow -Route $_) })

    foreach ($route in $Routes) {
        $existing = $current | Where-Object { $_.DestinationPrefix -eq $route.DestinationPrefix -and $_.NextHop -eq $route.NextHop } | Select-Object -First 1
        if ($existing) {
            if ($null -ne $route.RouteMetric -and [int]$existing.RouteMetric -ne [int]$route.RouteMetric) {
                Set-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix $route.DestinationPrefix -NextHop $route.NextHop -RouteMetric $route.RouteMetric -Confirm:$false -ErrorAction SilentlyContinue
            }
            continue
        }
        $routeParams = @{ InterfaceIndex = $InterfaceIndex; DestinationPrefix = $route.DestinationPrefix; NextHop = $route.NextHop; ErrorAction = "Stop" }
        if ($null -ne $route.RouteMetric) { $routeParams.RouteMetric = [int]$route.RouteMetric }
        $null = New-NetRoute @routeParams
    }

    $wanted = @($Routes | ForEach-Object { "$($_.DestinationPrefix)|$($_.NextHop)" })
    $current | Where-Object { "$($_.DestinationPrefix)|$($_.NextHop)" -notin $wanted } |
        Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
}

function Register-LastNetworkSnapshot {
    param([pscustomobject]$Snapshot)

    $script:LastNetworkSnapshot = $Snapshot
    $script:LastNetworkSnapshotPath = ""
    # On disk, so the state can still be put back after NetForge closes or the PC restarts.
    if (-not [string]::IsNullOrWhiteSpace($script:SnapshotsPath)) {
        try {
            $script:LastNetworkSnapshotPath = Save-NetworkSnapshotFile -Snapshot $Snapshot
        } catch {
            Write-OperationLog -Action "Save network snapshot" -Result "Failed" -Detail $_.Exception.Message
        }
    }
    Show-RestoreSnapshotButtonState -SelectPath $script:LastNetworkSnapshotPath
}

function Get-NetworkSnapshotRestorePlan {
    param([pscustomobject]$Snapshot)

    if ($null -eq $Snapshot) {
        return [pscustomobject]@{ IsValid = $false; Message = "No network snapshot is available." }
    }

    $interfaceIndex = 0
    if (-not [int]::TryParse([string]$Snapshot.InterfaceIndex, [ref]$interfaceIndex) -or $interfaceIndex -le 0) {
        return [pscustomobject]@{ IsValid = $false; Message = "The network snapshot does not contain a valid interface index." }
    }

    $ipv4Addresses = @()
    foreach ($address in @($Snapshot.IPv4Addresses)) {
        $prefixLength = 0
        if ((Test-ValidIPv4Address -IP $address.IPAddress) -and
            [int]::TryParse([string]$address.PrefixLength, [ref]$prefixLength) -and
            (Test-ValidIPv4PrefixLength -PrefixLength $prefixLength)) {
            $ipv4Addresses += [pscustomobject]@{
                IPAddress = [string]$address.IPAddress
                PrefixLength = $prefixLength
                # A saved row Windows marks Invalid is not in use, so it does not count.
                Manual = ([string]$address.PrefixOrigin -eq "Manual" -and [string]$address.AddressState -ne "Invalid")
            }
        }
    }

    $ipv4Routes = @()
    foreach ($route in @($Snapshot.DefaultRoutes)) {
        if (-not (Test-ValidIPv4Address -IP $route.NextHop)) { continue }
        $routeMetric = $null
        $parsedMetric = 0
        if ($null -ne $route.RouteMetric -and [int]::TryParse([string]$route.RouteMetric, [ref]$parsedMetric)) {
            $routeMetric = $parsedMetric
        }
        $ipv4Routes += [pscustomobject]@{
            NextHop = [string]$route.NextHop
            RouteMetric = $routeMetric
            Manual = [bool]$route.Manual
        }
    }

    $ipv6Addresses = @()
    foreach ($address in @($Snapshot.IPv6Addresses)) {
        $prefixLength = 0
        if ((Test-ValidIPv6Address -IP $address.IPAddress) -and
            [int]::TryParse([string]$address.PrefixLength, [ref]$prefixLength) -and
            (Test-ValidIPv6PrefixLength -PrefixLength $prefixLength)) {
            $ipv6Addresses += [pscustomobject]@{
                IPAddress = [string]$address.IPAddress
                PrefixLength = $prefixLength
            }
        }
    }

    $ipv6Routes = @()
    foreach ($route in @($Snapshot.IPv6DefaultRoutes)) {
        if (-not (Test-ValidIPv6Address -IP $route.NextHop)) { continue }
        $routeMetric = $null
        $parsedMetric = 0
        if ($null -ne $route.RouteMetric -and [int]::TryParse([string]$route.RouteMetric, [ref]$parsedMetric)) {
            $routeMetric = $parsedMetric
        }
        $ipv6Routes += [pscustomobject]@{
            NextHop = [string]$route.NextHop
            RouteMetric = $routeMetric
        }
    }

    # Snapshots taken before routes were saved don't have the list, and their routes stay as they are.
    $staticRoutes = @()
    foreach ($route in @($Snapshot.StaticRoutes | Where-Object { $null -ne $_ })) {
        $destination = ([string]$route.DestinationPrefix).Trim()
        if ($destination -notmatch '^(.+)/(\d{1,3})$') { continue }
        $destinationAddress = $Matches[1]
        $destinationLength = [int]$Matches[2]
        if ($destinationLength -eq 0) { continue }
        $nextHop = ([string]$route.NextHop).Trim()
        if ($destinationAddress.Contains(":")) {
            if (-not (Test-ValidIPv6Address -IP $destinationAddress) -or $destinationLength -gt 128 -or -not (Test-ValidIPv6Address -IP $nextHop)) { continue }
        } elseif (-not (Test-ValidIPv4Address -IP $destinationAddress) -or $destinationLength -gt 32 -or -not (Test-ValidIPv4Address -IP $nextHop)) {
            continue
        }
        $routeMetric = $null
        $parsedMetric = 0
        if ($null -ne $route.RouteMetric -and [int]::TryParse([string]$route.RouteMetric, [ref]$parsedMetric)) {
            $routeMetric = $parsedMetric
        }
        $staticRoutes += [pscustomobject]@{ DestinationPrefix = $destination; NextHop = $nextHop; RouteMetric = $routeMetric }
    }

    $dnsServers = @($Snapshot.StaticDnsServers | Where-Object { Test-ValidIP $_ } | Select-Object -Unique)
    $resetDns = [bool]$Snapshot.DnsAutomatic -or $dnsServers.Count -eq 0

    return [pscustomobject]@{
        IsValid = $true
        Message = ""
        InterfaceIndex = $interfaceIndex
        InterfaceGuid = [string]$Snapshot.InterfaceGuid
        RestoreStaticRoutes = ($null -ne $Snapshot.PSObject.Properties["StaticRoutes"])
        StaticRoutes = $staticRoutes
        DhcpEnabled = ([string]$Snapshot.Dhcp -eq "Enabled")
        IPv4Addresses = $ipv4Addresses
        IPv4DefaultRoutes = $ipv4Routes
        IPv6Addresses = $ipv6Addresses
        IPv6DefaultRoutes = $ipv6Routes
        ResetDns = $resetDns
        DnsServers = $dnsServers
        Environment = $Snapshot.Environment
    }
}

function Restore-NetworkSnapshot {
    param([pscustomobject]$Snapshot)

    $plan = Get-NetworkSnapshotRestorePlan -Snapshot $Snapshot
    if (-not $plan.IsValid) {
        return [pscustomobject]@{ Restored = $false; Message = $plan.Message }
    }

    try {
        # Windows can number an adapter differently after a restart. Its GUID stays the same.
        if (-not [string]::IsNullOrWhiteSpace($plan.InterfaceGuid)) {
            $sameAdapter = @(Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue | Where-Object { [string]$_.InterfaceGuid -eq $plan.InterfaceGuid }) | Select-Object -First 1
            if ($sameAdapter) { $plan.InterfaceIndex = [int]$sameAdapter.ifIndex }
        }
        $adapter = Get-NetAdapter -InterfaceIndex $plan.InterfaceIndex -ErrorAction Stop

        if ($plan.DhcpEnabled) {
            Set-NetIPInterface -InterfaceIndex $plan.InterfaceIndex -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
            # The lease brings its own address and gateway, so only what was typed in changes. Fixed
            # addresses that sat beside the lease go back on beside it.
            $manualAddresses = @($plan.IPv4Addresses | Where-Object { $_.Manual })
            $manualGateways = @($plan.IPv4DefaultRoutes | Where-Object { $_.Manual })
            if ($manualAddresses.Count -gt 0) {
                Enable-DhcpStaticCoexistence -InterfaceIndex $plan.InterfaceIndex
            }
            Set-AdapterStaticAddresses -InterfaceIndex $plan.InterfaceIndex -AddressFamily IPv4 -KeepDhcp -Addresses $manualAddresses -Gateways $manualGateways -SkipAddressCheck
        } else {
            Set-NetIPInterface -InterfaceIndex $plan.InterfaceIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop
            Set-AdapterStaticAddresses -InterfaceIndex $plan.InterfaceIndex -AddressFamily IPv4 -Addresses $plan.IPv4Addresses -Gateways $plan.IPv4DefaultRoutes -SkipAddressCheck
        }

        Set-AdapterStaticAddresses -InterfaceIndex $plan.InterfaceIndex -AddressFamily IPv6 -Addresses $plan.IPv6Addresses -Gateways $plan.IPv6DefaultRoutes -SkipAddressCheck
        if ($plan.RestoreStaticRoutes) {
            Set-AdapterStaticRoutes -InterfaceIndex $plan.InterfaceIndex -Routes $plan.StaticRoutes
        }

        if ($plan.ResetDns) {
            Set-DnsClientServerAddress -InterfaceIndex $plan.InterfaceIndex -ResetServerAddresses -ErrorAction Stop
        } else {
            Set-DnsClientServerAddress -InterfaceIndex $plan.InterfaceIndex -ServerAddresses $plan.DnsServers -ErrorAction Stop
        }

        if ($plan.Environment) {
            if (-not [string]::IsNullOrWhiteSpace($plan.Environment.NetworkCategory)) {
                Set-NetConnectionProfile -InterfaceIndex $plan.InterfaceIndex -NetworkCategory $plan.Environment.NetworkCategory -ErrorAction SilentlyContinue
            }
            if ($plan.Environment.Proxy) {
                Set-SystemProxyState -Enabled ([bool]$plan.Environment.Proxy.Enabled) -Server ([string]$plan.Environment.Proxy.Server) -Bypass ([string]$plan.Environment.Proxy.Bypass)
            }
            if (-not [string]::IsNullOrWhiteSpace($plan.Environment.DefaultPrinterName)) {
                Set-DefaultPrinterByName -Name $plan.Environment.DefaultPrinterName
            }
            if ($null -ne $plan.Environment.MappedDrives) {
                Set-MappedDriveState -MappedDrives $plan.Environment.MappedDrives -SkipExternalServerWarning -DisconnectOthers
            }
        }

        return [pscustomobject]@{ Restored = $true; Message = "Restored network state for $($adapter.Name)." }
    } catch {
        return [pscustomobject]@{ Restored = $false; Message = $_.Exception.Message }
    }
}

function Invoke-RestoreLastNetworkState {
    if ($script:NetworkChangeRunning) {
        Update-Status "Another network change is still running. Try the restore again in a few seconds." -Type Warning
        return
    }

    $snapshot = $script:LastNetworkSnapshot
    $selectedPath = if ($script:cmbNetworkSnapshots -and $script:cmbNetworkSnapshots.SelectedItem) { [string]$script:cmbNetworkSnapshots.SelectedItem.Tag } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($selectedPath)) {
        try {
            $snapshot = Read-NetworkSnapshotFile -Path $selectedPath
        } catch {
            Update-Status "Restore failed: $($_.Exception.Message)" -Type Error
            Show-RestoreSnapshotButtonState
            return
        }
    }

    # A countdown still running would later put back an older state over this one.
    if ($script:TimedRevertTimer -and $script:TimedRevertTimer.IsEnabled) {
        Hide-TimedRevertBar
        [void](Clear-PendingRevert)
    }

    $result = Restore-NetworkSnapshot -Snapshot $snapshot
    if ($result.Restored) {
        Update-Status $result.Message -Type Success
        Start-OneShotTimer -DelayMilliseconds 500 -Command "Update-AdapterDisplay"
    } else {
        Update-Status "Restore failed: $($result.Message)" -Type Error
        Show-MessageBox -Message "Failed to restore the last network state:`n$($result.Message)" -Title "Restore Failed" -Icon Error
    }
}

function Write-PendingRevertRecord {
    param(
        [string]$SnapshotPath,
        [datetime]$Deadline,
        [string]$PendingPath = $script:PendingRevertPath
    )

    $record = [ordered]@{
        Version = 1
        SnapshotPath = $SnapshotPath
        SnapshotSha256 = Get-FileSha256 -Path $SnapshotPath
        Deadline = $Deadline.ToUniversalTime().ToString("o")
        TaskName = $script:TimedRevertTaskName
    }
    $directory = Split-Path -Path $PendingPath -Parent
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -Path $directory -ItemType Directory -Force | Out-Null
    }
    $tempPath = "$PendingPath.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [System.IO.File]::WriteAllText($tempPath, (ConvertTo-Json -InputObject $record -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $PendingPath) {
            [System.IO.File]::Replace($tempPath, $PendingPath, [NullString]::Value)
        } else {
            [System.IO.File]::Move($tempPath, $PendingPath)
        }
    } finally {
        if (Test-Path -LiteralPath $tempPath) {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-TimedRevertTaskArgument {
    param(
        [string]$ScriptPath,
        [string]$ScriptSha256,
        [string]$PendingPath
    )

    # The task checks that NetForge.ps1 is the same file that set it up before running it elevated.
    $quotedScript = $ScriptPath.Replace("'", "''")
    $quotedPending = $PendingPath.Replace("'", "''")
    $command = 'if ((Get-FileHash -LiteralPath ''{0}'' -Algorithm SHA256).Hash -eq ''{1}'') {{ & ''{0}'' -RestoreSnapshot ''{2}'' -Silent; exit $LASTEXITCODE }} exit 3' -f $quotedScript, $ScriptSha256, $quotedPending
    return "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -Command `"$command`""
}

function Register-TimedRevertTask {
    param(
        [string]$PendingPath,
        [datetime]$Deadline,
        [string]$ScriptPath = $script:ScriptFilePath
    )

    if ([string]::IsNullOrWhiteSpace($ScriptPath) -or -not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
        throw "NetForge.ps1 wasn't found, so Windows can't undo the change once NetForge is closed."
    }
    $argument = Get-TimedRevertTaskArgument -ScriptPath $ScriptPath -ScriptSha256 (Get-FileSha256 -Path $ScriptPath) -PendingPath $PendingPath
    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argument
    $trigger = New-ScheduledTaskTrigger -Once -At $Deadline
    # The current user, so the proxy, printer and drive settings go back for the right account.
    $principal = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    $null = Register-ScheduledTask -TaskName $script:TimedRevertTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop
}

function Unregister-TimedRevertTask {
    try {
        Unregister-ScheduledTask -TaskName $script:TimedRevertTaskName -Confirm:$false -ErrorAction Stop
    } catch {
        # Already gone: kept, or removed by the run that did the revert.
        Write-OperationLog -Action "Remove timed revert task" -Result "Info" -Detail $_.Exception.Message
    }
}

function Lock-PendingRevert {
    param([string]$PendingPath = $script:PendingRevertPath)

    # A rename succeeds for only one caller, so the window and the scheduled task can't both act on it.
    $claimedPath = "$PendingPath.$PID.$([guid]::NewGuid().ToString('N')).claimed"
    try {
        [System.IO.File]::Move($PendingPath, $claimedPath)
        return $claimedPath
    } catch {
        return ""
    }
}

function Invoke-PendingRevert {
    param(
        [string]$PendingPath = $script:PendingRevertPath,
        [string]$Source = "Window"
    )

    $claimedPath = Lock-PendingRevert -PendingPath $PendingPath
    if ([string]::IsNullOrWhiteSpace($claimedPath)) {
        return [pscustomobject]@{ Claimed = $false; Restored = $false; Message = "No timed revert was waiting." }
    }

    try {
        Unregister-TimedRevertTask
        $record = Read-TextFile -Path $claimedPath | ConvertFrom-Json
        $snapshotPath = [string]$record.SnapshotPath
        if ([string]::IsNullOrWhiteSpace($snapshotPath) -or -not (Test-Path -LiteralPath $snapshotPath -PathType Leaf)) {
            throw "The saved network state for the timed revert is missing."
        }
        if ((Get-FileSha256 -Path $snapshotPath) -ne ([string]$record.SnapshotSha256).ToLowerInvariant()) {
            throw "The saved network state changed after the timed revert was set up, so it wasn't used."
        }
        $result = Restore-NetworkSnapshot -Snapshot (Read-NetworkSnapshotFile -Path $snapshotPath)
        $logResult = if ($result.Restored) { "Succeeded" } else { "Failed" }
        Write-OperationLog -Action "Timed revert" -Result $logResult -Detail "Source=$Source; $($result.Message)"
        return [pscustomobject]@{ Claimed = $true; Restored = [bool]$result.Restored; Message = $result.Message }
    } catch {
        Write-OperationLog -Action "Timed revert" -Result "Failed" -Detail "Source=$Source; $($_.Exception.Message)"
        return [pscustomobject]@{ Claimed = $true; Restored = $false; Message = $_.Exception.Message }
    } finally {
        Remove-Item -LiteralPath $claimedPath -Force -ErrorAction SilentlyContinue
    }
}

function Clear-PendingRevert {
    param([string]$PendingPath = $script:PendingRevertPath)

    $claimedPath = Lock-PendingRevert -PendingPath $PendingPath
    if ([string]::IsNullOrWhiteSpace($claimedPath)) { return $false }
    Unregister-TimedRevertTask
    Remove-Item -LiteralPath $claimedPath -Force -ErrorAction SilentlyContinue
    Write-OperationLog -Action "Timed revert" -Result "Kept" -Detail "The change was kept."
    return $true
}

function Start-TimedRevert {
    param([string]$SnapshotPath)

    if (Test-Path -LiteralPath $script:PendingRevertPath) {
        Update-Status (Get-UiString -Key "timedRevert.alreadyRunning" -DefaultValue "A revert is already counting down. It still puts back the state from before the earlier change.") -Type Warning
        return $false
    }
    if ([string]::IsNullOrWhiteSpace($SnapshotPath) -or -not (Test-Path -LiteralPath $SnapshotPath -PathType Leaf)) {
        Update-Status (Get-UiString -Key "timedRevert.noSnapshot" -DefaultValue "The change was made, but the earlier state couldn't be saved, so it won't be undone automatically.") -Type Error
        return $false
    }

    $deadline = (Get-Date).AddSeconds($script:TimedRevertSeconds)
    try {
        Write-PendingRevertRecord -SnapshotPath $SnapshotPath -Deadline $deadline
    } catch {
        Write-OperationLog -Action "Timed revert" -Result "Failed" -Detail $_.Exception.Message
        Update-Status ((Get-UiString -Key "timedRevert.noSnapshot" -DefaultValue "The change was made, but the earlier state couldn't be saved, so it won't be undone automatically.") + " $($_.Exception.Message)") -Type Error
        return $false
    }

    $script:TimedRevertDeadline = $deadline
    try {
        Register-TimedRevertTask -PendingPath $script:PendingRevertPath -Deadline $deadline
        Write-OperationLog -Action "Timed revert" -Result "Started" -Detail "Deadline=$($deadline.ToString('o')); Snapshot=$SnapshotPath"
    } catch {
        Write-OperationLog -Action "Timed revert task" -Result "Failed" -Detail $_.Exception.Message
        Update-Status ((Get-UiString -Key "timedRevert.noTask" -DefaultValue "Keep NetForge open until the countdown ends. Windows couldn't schedule the revert, so it runs only while NetForge is open or the next time it starts.") + " $($_.Exception.Message)") -Type Warning
    }
    Show-TimedRevertBar
    return $true
}

function Show-TimedRevertBar {
    if ($null -eq $script:pnlTimedRevert) { return }
    if ($null -eq $script:TimedRevertTimer) {
        $script:TimedRevertTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:TimedRevertTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:TimedRevertTimer.Add_Tick({ Update-TimedRevertCountdown })
    }
    $script:pnlTimedRevert.Visibility = [System.Windows.Visibility]::Visible
    $script:TimedRevertTimer.Start()
    Update-TimedRevertCountdown
}

function Hide-TimedRevertBar {
    if ($script:TimedRevertTimer) { $script:TimedRevertTimer.Stop() }
    if ($script:pnlTimedRevert) { $script:pnlTimedRevert.Visibility = [System.Windows.Visibility]::Collapsed }
}

function Update-TimedRevertCountdown {
    $remaining = [int][Math]::Ceiling(($script:TimedRevertDeadline - (Get-Date)).TotalSeconds)
    if ($remaining -le 0) {
        if ($script:NetworkChangeRunning) {
            # A change is checking an address right now. Try again once it's done.
            $remaining = 0
        } else {
            Invoke-TimedRevertNow
            return
        }
    }
    $format = Get-UiString -Key "timedRevert.countdownFormat" -DefaultValue "Your network change will be undone in {0} seconds unless you keep it."
    if ($script:txtTimedRevert) { $script:txtTimedRevert.Text = $format -f $remaining }
}

function Invoke-TimedRevertKeep {
    Hide-TimedRevertBar
    if (Clear-PendingRevert) {
        Update-Status (Get-UiString -Key "timedRevert.kept" -DefaultValue "Changes kept.") -Type Success
    } else {
        Update-Status (Get-UiString -Key "timedRevert.alreadyDone" -DefaultValue "The change had already been undone.") -Type Warning
        Start-OneShotTimer -DelayMilliseconds 500 -Command "Update-AdapterDisplay"
    }
}

function Invoke-TimedRevertNow {
    if ($script:NetworkChangeRunning) {
        Update-Status "Another network change is still running. Try the revert again in a few seconds." -Type Warning
        return
    }
    Hide-TimedRevertBar
    $result = Invoke-PendingRevert -Source "Window"
    if (-not $result.Claimed) {
        Update-Status (Get-UiString -Key "timedRevert.alreadyDone" -DefaultValue "The change had already been undone.") -Type Warning
    } elseif ($result.Restored) {
        Update-Status ((Get-UiString -Key "timedRevert.reverted" -DefaultValue "The change was undone.") + " $($result.Message)") -Type Success
    } else {
        Update-Status "Restore failed: $($result.Message)" -Type Error
    }
    Start-OneShotTimer -DelayMilliseconds 500 -Command "Update-AdapterDisplay"
}

function Resume-PendingRevert {
    if (-not (Test-Path -LiteralPath $script:PendingRevertPath)) { return }

    # NetForge closed or crashed during a countdown. Pick it up, and undo it now if time ran out.
    $deadline = Get-Date
    try {
        $record = Read-TextFile -Path $script:PendingRevertPath | ConvertFrom-Json
        $parsedTime = [datetime]::MinValue
        if ([datetime]::TryParse([string]$record.Deadline, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsedTime)) {
            $deadline = $parsedTime.ToLocalTime()
        }
    } catch {
        Write-OperationLog -Action "Timed revert" -Result "Warning" -Detail "pending-revert.json couldn't be read: $($_.Exception.Message)"
    }
    $script:TimedRevertDeadline = $deadline
    Show-TimedRevertBar
}

function Save-TimedRevertSelection {
    if ([bool]$script:chkTimedRevert.IsChecked -eq $script:TimedRevertEnabled) { return }
    $script:TimedRevertEnabled = [bool]$script:chkTimedRevert.IsChecked
    try {
        Save-AppSetting -Name "TimedRevert" -Value $script:TimedRevertEnabled
    } catch {
        Update-Status $_.Exception.Message -Type Error
    }
}

function Initialize-TimedRevertControls {
    if ($null -eq $script:chkTimedRevert) { return }
    $script:chkTimedRevert.IsChecked = $script:TimedRevertEnabled
    $script:chkTimedRevert.ToolTip = Get-UiString -Key "timedRevert.tooltip" -DefaultValue "Undo IP, DNS, profile and route changes made in this window after 60 seconds unless you keep them. It still runs if NetForge closes."
}

function Invoke-CliRestoreSnapshot {
    param(
        [string]$Path,
        [switch]$Quiet
    )

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
        if ([System.IO.Path]::GetFileName($fullPath) -ieq "pending-revert.json") {
            # Run by the timed revert task. The window may already have undone or kept the change.
            $result = Invoke-PendingRevert -PendingPath $fullPath -Source "ScheduledTask"
            if (-not $result.Claimed) {
                if (-not $Quiet) { Write-Host $result.Message }
                exit 0
            }
        } else {
            $result = Restore-NetworkSnapshot -Snapshot (Read-NetworkSnapshotFile -Path $fullPath)
            Write-OperationLog -Action "CLI restore snapshot" -Result $(if ($result.Restored) { "Succeeded" } else { "Failed" }) -Detail $result.Message
        }

        if ($result.Restored) {
            if (-not $Quiet) { Write-Host $result.Message }
            exit 0
        }
        Write-Error $result.Message
        exit 1
    } catch {
        $message = $_.Exception.Message
        Write-OperationLog -Action "CLI restore snapshot" -Result "Failed" -Detail $message
        Write-Error $message
        exit 1
    }
}

function Invoke-NetworkMutation {
    param(
        $Adapter,
        [string]$ActionName,
        [scriptblock]$ScriptBlock,
        [switch]$Quiet,
        [switch]$OfferTimedRevert
    )

    # The window keeps working while an address is checked, so a second change could start in between.
    if ($script:NetworkChangeRunning) {
        Update-Status "$ActionName wasn't started. Another network change is still running." -Type Warning
        return $false
    }

    $snapshot = $null
    $script:NetworkChangeRunning = $true
    $script:NetworkApplyNotes = @()

    try {
        $snapshot = Get-AdapterNetworkSnapshot -Adapter $Adapter -Reason $ActionName
        Register-LastNetworkSnapshot -Snapshot $snapshot
        Write-OperationLog -Action $ActionName -Result "Started" -Detail "Adapter=$($Adapter.Name); Snapshot=$($snapshot.CapturedAt)"
        & $ScriptBlock
        Write-OperationLog -Action $ActionName -Result "Succeeded" -Detail "Adapter=$($Adapter.Name)"
        if ($OfferTimedRevert -and $script:TimedRevertEnabled) {
            try {
                [void](Start-TimedRevert -SnapshotPath $script:LastNetworkSnapshotPath)
            } catch {
                Write-OperationLog -Action "Timed revert" -Result "Failed" -Detail $_.Exception.Message
            }
        }
        return $true
    } catch {
        $changeError = $_.Exception.Message

        if ($null -eq $snapshot) {
            Update-Status "$ActionName failed before a rollback snapshot was captured" -Type Error
            Write-OperationLog -Action $ActionName -Result "Failed" -Detail "Snapshot capture failed: $changeError"
            if (-not $Quiet) {
                Show-MessageBox -Message "$ActionName failed before a rollback snapshot was captured:`n$changeError" -Title "Network Change Failed" -Icon Error
            }
            return $false
        }

        $restoreResult = Restore-NetworkSnapshot -Snapshot $snapshot
        if ($restoreResult.Restored) {
            Update-Status "$ActionName failed; previous network state restored. $changeError" -Type Error
            Write-OperationLog -Action $ActionName -Result "RolledBack" -Detail "$changeError; $($restoreResult.Message)"
            if (-not $Quiet) {
                Show-MessageBox -Message "$ActionName failed:`n$changeError`n`nPrevious network state was restored." -Title "Network Change Rolled Back" -Icon Error
            }
        } else {
            Update-Status "$ActionName failed; restore failed" -Type Error
            Write-OperationLog -Action $ActionName -Result "RollbackFailed" -Detail "$changeError; Restore failed: $($restoreResult.Message)"
            if (-not $Quiet) {
                Show-MessageBox -Message "$ActionName failed:`n$changeError`n`nRestore failed:`n$($restoreResult.Message)" -Title "Network Change Failed" -Icon Error
            }
        }

        return $false
    } finally {
        $script:NetworkChangeRunning = $false
    }
}

function Get-IPApplyTarget {
    $configureIPv6 = ($script:chkConfigureIPv6Address -and $script:chkConfigureIPv6Address.IsChecked)
    $ipv6Target = Get-IPv6ApplyTarget `
        -ConfigureIPv6 $configureIPv6 `
        -IPv6Address $script:txtIPv6Address.Text `
        -IPv6PrefixText $script:txtIPv6Prefix.Text `
        -IPv6Gateway $script:txtIPv6Gateway.Text

    if (-not $ipv6Target.IsValid) {
        return $ipv6Target
    }

    $extraText = if ($script:txtExtraAddresses) { $script:txtExtraAddresses.Text } else { "" }
    $mainAddress = if ($script:rbDHCP.IsChecked) { "" } else { $script:txtIPAddress.Text.Trim() }
    $extras = Normalize-AdditionalAddressList -Addresses $extraText -MainAddress $mainAddress
    if (-not $extras.IsValid) {
        return Get-ApplyValidationResult -IsValid $false -Message $extras.Message
    }
    $extraNote = if ($extras.Addresses.Count -gt 0) { "extra $(@($extras.Addresses | ForEach-Object { $_.IPAddress }) -join ', ') added" } else { "" }

    $statusParts = @()
    if ($script:rbDHCP.IsChecked) {
        $statusParts += "DHCP enabled"
        if ($extraNote) { $statusParts += $extraNote }
        if ($ipv6Target.ConfigureIPv6) {
            $statusParts += "static IPv6 $($ipv6Target.IPv6Address) configured"
        }
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            UseDHCP = $true
            AdditionalAddresses = [object[]]@($extras.Addresses)
            ConfigureIPv6 = $ipv6Target.ConfigureIPv6
            IPv6Address = $ipv6Target.IPv6Address
            IPv6PrefixLength = $ipv6Target.IPv6PrefixLength
            IPv6Gateway = $ipv6Target.IPv6Gateway
            StatusMessage = ($statusParts -join "; ")
        }
    }

    $ip = $script:txtIPAddress.Text.Trim()
    $gateway = $script:txtGateway.Text.Trim()
    $prefixText = $script:txtPrefix.Text.Trim()
    $prefix = 0

    if (-not (Test-ValidIPv4Address -IP $ip)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid IPv4 address format."
    }
    if (-not [int]::TryParse($prefixText, [ref]$prefix) -or -not (Test-ValidIPv4PrefixLength -PrefixLength $prefix)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Prefix length must be a number from 1 to 32."
    }
    if (-not [string]::IsNullOrWhiteSpace($gateway) -and -not (Test-ValidIPv4Address -IP $gateway)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid default gateway IPv4 address."
    }

    $statusParts += "Static IP $ip configured"
    if ($extraNote) { $statusParts += $extraNote }
    if ($ipv6Target.ConfigureIPv6) {
        $statusParts += "static IPv6 $($ipv6Target.IPv6Address) configured"
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        UseDHCP = $false
        IPAddress = $ip
        Gateway = $gateway
        PrefixLength = $prefix
        AdditionalAddresses = [object[]]@($extras.Addresses)
        ConfigureIPv6 = $ipv6Target.ConfigureIPv6
        IPv6Address = $ipv6Target.IPv6Address
        IPv6PrefixLength = $ipv6Target.IPv6PrefixLength
        IPv6Gateway = $ipv6Target.IPv6Gateway
        StatusMessage = ($statusParts -join "; ")
    }
}

function Get-IPv6ApplyTarget {
    param(
        [bool]$ConfigureIPv6,
        [string]$IPv6Address,
        [string]$IPv6PrefixText,
        [string]$IPv6Gateway
    )

    if (-not $ConfigureIPv6) {
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            ConfigureIPv6 = $false
            IPv6Address = ""
            IPv6PrefixLength = 0
            IPv6Gateway = ""
        }
    }

    $address = ([string]$IPv6Address).Trim()
    $gateway = ([string]$IPv6Gateway).Trim()
    $prefix = 0

    if (-not (Test-ValidIPv6Address -IP $address)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid IPv6 address format."
    }

    if (-not [int]::TryParse(([string]$IPv6PrefixText).Trim(), [ref]$prefix) -or -not (Test-ValidIPv6PrefixLength -PrefixLength $prefix)) {
        return Get-ApplyValidationResult -IsValid $false -Message "IPv6 prefix length must be a number from 1 to 128."
    }

    if (-not [string]::IsNullOrWhiteSpace($gateway) -and -not (Test-ValidIPv6Address -IP $gateway)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid IPv6 default gateway address."
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        ConfigureIPv6 = $true
        IPv6Address = $address
        IPv6PrefixLength = $prefix
        IPv6Gateway = $gateway
    }
}

function Test-DohOnlyServer {
    param([string]$Server)

    # True when Windows sends lookups for this server over DoH and never falls back to plain DNS.
    if (-not (Get-Command -Name Get-DnsClientDohServerAddress -ErrorAction SilentlyContinue)) { return $false }

    $entry = Get-DnsClientDohServerAddress -ServerAddress $Server -ErrorAction SilentlyContinue | Select-Object -First 1
    return [bool]($entry -and $entry.AutoUpgrade -and -not $entry.AllowFallbackToUdp)
}

function Get-EncryptedOnlyDnsError {
    param(
        [string[]]$Servers,
        [System.Collections.IDictionary]$Presets = $script:DnsPresets
    )

    # These services don't answer plain DNS, so without DoH the adapter would have no working DNS.
    foreach ($presetName in $Presets.Keys) {
        $preset = $Presets[$presetName]
        if (@($preset.Capabilities) -notcontains "encrypted-only") { continue }

        $known = @($preset.Primary, $preset.Secondary, $preset.PrimaryV6, $preset.SecondaryV6 | Where-Object { $_ } | ForEach-Object { ([System.Net.IPAddress]$_).ToString() })
        $plainServers = @($Servers | Where-Object { $known -contains ([System.Net.IPAddress]$_).ToString() -and -not (Test-DohOnlyServer -Server $_) })
        if ($plainServers.Count -gt 0) {
            return "'$presetName' only offers encrypted DNS. On the DNS tab, select it, leave 'Allow UDP fallback' off and choose 'Register DoH', then apply it. Not registered yet: $($plainServers -join ', ')."
        }
    }
    return ""
}

function Get-RetiredDnsWarning {
    param(
        [string[]]$Servers,
        [hashtable]$RetiredServers = $script:RetiredDnsServers
    )

    $found = foreach ($server in @($Servers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $parsed = $null
        if (-not [System.Net.IPAddress]::TryParse($server.Trim(), [ref]$parsed)) { continue }
        $entry = $RetiredServers[$parsed.ToString()]
        if ($entry) { [pscustomobject]@{ Address = $server.Trim(); Name = $entry.Name; Reason = $entry.Reason } }
    }

    $lines = foreach ($group in @($found | Group-Object -Property Name)) {
        $verb = if ($group.Count -gt 1) { "are" } else { "is" }
        "$(@($group.Group.Address) -join ' and ') $verb no longer $($group.Name). $($group.Group[0].Reason) Pick another DNS server for this profile."
    }

    return ($lines -join "`n")
}

function Get-DnsPresetApplyTarget {
    param(
        [string]$PresetName,
        [object]$PresetData,
        [bool]$IncludeIPv6 = $false,
        [string]$AccountId = ""
    )

    $displayName = ([string]$PresetName).Trim()
    if ([string]::IsNullOrWhiteSpace($displayName)) {
        return Get-ApplyValidationResult -IsValid $false -Message "DNS preset name is required."
    }
    if ($null -eq $PresetData) {
        return Get-ApplyValidationResult -IsValid $false -Message "DNS preset '$displayName' has no data."
    }
    $accountPreset = Resolve-AccountDnsPreset -PresetData $PresetData -AccountId $AccountId
    if ($null -eq $accountPreset) {
        $message = Get-UiString -Key "message.nextDnsIdNeeded" -DefaultValue "{0} needs your NextDNS configuration ID. Enter it under Account-specific endpoints on the DNS tab."
        return Get-ApplyValidationResult -IsValid $false -Message ($message -f $displayName)
    }
    $PresetData = $accountPreset

    if ([string]$PresetData.Primary -eq "DHCP") {
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            UseAutomatic = $true
            Servers = @()
            StatusMessage = "DNS preset '$displayName' set to automatic"
        }
    }

    $servers = @()
    foreach ($server in @($PresetData.Primary, $PresetData.Secondary)) {
        if ([string]::IsNullOrWhiteSpace($server)) { continue }
        if (-not (Test-ValidIP -IP $server)) {
            return Get-ApplyValidationResult -IsValid $false -Message "DNS preset '$displayName' contains invalid server '$server'."
        }
        $servers += $server
    }

    if ($IncludeIPv6) {
        foreach ($server in @($PresetData.PrimaryV6, $PresetData.SecondaryV6)) {
            if ([string]::IsNullOrWhiteSpace($server)) { continue }
            if (-not (Test-ValidIP -IP $server)) {
                return Get-ApplyValidationResult -IsValid $false -Message "DNS preset '$displayName' contains invalid IPv6 server '$server'."
            }
            $servers += $server
        }
    }

    $servers = @($servers | Select-Object -Unique)
    if ($servers.Count -eq 0) {
        return Get-ApplyValidationResult -IsValid $false -Message "DNS preset '$displayName' has no usable DNS servers."
    }

    $encryptedOnlyError = Get-EncryptedOnlyDnsError -Servers $servers -Presets @{ $displayName = $PresetData }
    if ($encryptedOnlyError) {
        return Get-ApplyValidationResult -IsValid $false -Message $encryptedOnlyError
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        UseAutomatic = $false
        Servers = $servers
        StatusMessage = "DNS preset '$displayName' applied"
    }
}

function Get-DNSApplyTarget {
    if ($script:rbDnsDHCP.IsChecked) {
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            UseAutomatic = $true
            Servers = @()
            StatusMessage = "DNS set to automatic"
        }
    }

    if ($script:rbDnsPreset.IsChecked) {
        $selected = $script:lstDnsPresets.SelectedItem
        if ($null -eq $selected) {
            return Get-ApplyValidationResult -IsValid $false -Message "Please select a DNS preset."
        }

        return Get-DnsPresetApplyTarget -PresetName $selected.Tag.Name -PresetData $selected.Tag.Data -IncludeIPv6 ([bool]$script:chkIPv6Dns.IsChecked) -AccountId (Get-NextDnsConfigIdText)
    }

    $primary = $script:txtDnsPrimary.Text.Trim()
    $secondary = $script:txtDnsSecondary.Text.Trim()

    if (-not (Test-ValidIP -IP $primary)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid primary DNS address."
    }
    if (-not [string]::IsNullOrWhiteSpace($secondary) -and -not (Test-ValidIP -IP $secondary)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Invalid secondary DNS address."
    }

    $servers = @($primary)
    if (-not [string]::IsNullOrWhiteSpace($secondary)) { $servers += $secondary }

    $encryptedOnlyError = Get-EncryptedOnlyDnsError -Servers $servers
    if ($encryptedOnlyError) {
        return Get-ApplyValidationResult -IsValid $false -Message $encryptedOnlyError
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        UseAutomatic = $false
        Servers = @($servers | Select-Object -Unique)
        StatusMessage = "Custom DNS applied"
    }
}

function Get-ProfileApplyTarget {
    param([pscustomobject]$ProfileData)

    $useDhcp = [bool]$ProfileData.UseDHCP
    $useDnsAutomatic = [bool]$ProfileData.UseDHCPForDNS
    $ipAddress = if ($ProfileData.IPAddress) { ([string]$ProfileData.IPAddress).Trim() } else { "" }
    $gateway = if ($ProfileData.Gateway) { ([string]$ProfileData.Gateway).Trim() } else { "" }
    $prefixText = if ($ProfileData.PrefixLength) { ([string]$ProfileData.PrefixLength).Trim() } else { "24" }
    $prefix = 0

    if (-not $useDhcp) {
        if (-not (Test-ValidIPv4Address -IP $ipAddress)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid IPv4 address."
        }
        if (-not [int]::TryParse($prefixText, [ref]$prefix) -or -not (Test-ValidIPv4PrefixLength -PrefixLength $prefix)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid prefix length."
        }
        if (-not [string]::IsNullOrWhiteSpace($gateway) -and -not (Test-ValidIPv4Address -IP $gateway)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid gateway."
        }
    }

    $additional = Normalize-AdditionalAddressList -Addresses $ProfileData.AdditionalAddresses -MainAddress $(if ($useDhcp) { "" } else { $ipAddress })
    if (-not $additional.IsValid) {
        return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)': $($additional.Message)"
    }

    $dnsServers = @()
    if (-not $useDnsAutomatic) {
        $primary = if ($ProfileData.PrimaryDNS) { ([string]$ProfileData.PrimaryDNS).Trim() } else { "" }
        $secondary = if ($ProfileData.SecondaryDNS) { ([string]$ProfileData.SecondaryDNS).Trim() } else { "" }

        if (-not (Test-ValidIP -IP $primary)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid primary DNS server."
        }
        if (-not [string]::IsNullOrWhiteSpace($secondary) -and -not (Test-ValidIP -IP $secondary)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid secondary DNS server."
        }

        $dnsServers += $primary
        if (-not [string]::IsNullOrWhiteSpace($secondary)) { $dnsServers += $secondary }

        $encryptedOnlyError = Get-EncryptedOnlyDnsError -Servers $dnsServers
        if ($encryptedOnlyError) {
            return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' can't be applied yet. $encryptedOnlyError"
        }
    }

    $configureNetworkCategory = [bool]$ProfileData.ConfigureNetworkCategory
    $networkCategory = if ($ProfileData.NetworkCategory) { ([string]$ProfileData.NetworkCategory).Trim() } else { "" }
    if ($configureNetworkCategory -and $networkCategory -notin @("Public", "Private")) {
        return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has an invalid network category."
    }

    $configureProxy = [bool]$ProfileData.ConfigureProxy
    $proxyEnabled = [bool]$ProfileData.ProxyEnabled
    $proxyServer = if ($ProfileData.ProxyServer) { ([string]$ProfileData.ProxyServer).Trim() } else { "" }
    $proxyBypass = if ($ProfileData.ProxyBypass) { ([string]$ProfileData.ProxyBypass).Trim() } else { "" }
    if ($configureProxy -and $proxyEnabled -and [string]::IsNullOrWhiteSpace($proxyServer)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' enables proxy but has no proxy server."
    }

    $configureDefaultPrinter = [bool]$ProfileData.ConfigureDefaultPrinter
    $defaultPrinterName = if ($ProfileData.DefaultPrinterName) { ([string]$ProfileData.DefaultPrinterName).Trim() } else { "" }
    if ($configureDefaultPrinter -and [string]::IsNullOrWhiteSpace($defaultPrinterName)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Profile '$($ProfileData.Name)' has no default printer name."
    }

    $configureMappedDrives = [bool]$ProfileData.ConfigureMappedDrives
    $mappedDriveValidation = Normalize-MappedDriveList -MappedDrives $ProfileData.MappedDrives
    if ($configureMappedDrives -and -not $mappedDriveValidation.IsValid) {
        return Get-ApplyValidationResult -IsValid $false -Message $mappedDriveValidation.Message
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        UseDHCP = $useDhcp
        IPAddress = $ipAddress
        Gateway = $gateway
        PrefixLength = if ($useDhcp) { 0 } else { $prefix }
        AdditionalAddresses = [object[]]@($additional.Addresses)
        UseAutomatic = $useDnsAutomatic
        Servers = @($dnsServers | Select-Object -Unique)
        ConfigureNetworkCategory = $configureNetworkCategory
        NetworkCategory = $networkCategory
        ConfigureProxy = $configureProxy
        ProxyEnabled = $proxyEnabled
        ProxyServer = $proxyServer
        ProxyBypass = $proxyBypass
        ConfigureDefaultPrinter = $configureDefaultPrinter
        DefaultPrinterName = $defaultPrinterName
        ConfigureMappedDrives = $configureMappedDrives
        MappedDrives = [object[]]@($mappedDriveValidation.MappedDrives)
        DisconnectOtherDrives = ($configureMappedDrives -and [bool]$ProfileData.DisconnectOtherDrives)
    }
}

function Invoke-AdapterIPTarget {
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    $extras = @($Target.AdditionalAddresses | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace($_.IPAddress) })
    # An extra address gets a gateway only when one was typed in for it.
    $extraGateways = @($extras | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Gateway) } | ForEach-Object {
        [pscustomobject]@{ NextHop = $_.Gateway; RouteMetric = $null }
    })

    if ($Target.UseDHCP -and $extras.Count -gt 0) {
        Set-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
        Enable-DhcpStaticCoexistence -InterfaceIndex $Adapter.ifIndex
        Set-AdapterStaticAddresses -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -KeepDhcp -Addresses $extras -Gateways $extraGateways
        $interface = Get-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ([string]$interface.Dhcp -ne "Enabled") {
            throw "Windows turned DHCP off when the extra address went on, so this adapter can't keep a fixed address beside DHCP."
        }
    } elseif ($Target.UseDHCP) {
        Set-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -Dhcp Enabled -ErrorAction Stop
        # Turning DHCP on already makes Windows drop most of these, so one can be gone by now.
        Get-ReplaceableAddressRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 |
            Where-Object { $_.PrefixOrigin -eq "Manual" } |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        Get-DefaultRouteRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 |
            Where-Object { Test-ManualRouteRow -Route $_ } |
            Remove-NetRoute -Confirm:$false -ErrorAction Stop
        $leftover = @(Get-DhcpLeftoverList -InterfaceIndex $Adapter.ifIndex)
        if ($leftover.Count -gt 0) {
            $script:NetworkApplyNotes += "The switch to DHCP isn't complete: $($leftover -join ', ')."
        }
    } else {
        Set-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction Stop
        $addresses = @([pscustomobject]@{ IPAddress = $Target.IPAddress; PrefixLength = $Target.PrefixLength }) + $extras
        $gateways = @([pscustomobject]@{ NextHop = $Target.Gateway; RouteMetric = $null }) + $extraGateways
        Set-AdapterStaticAddresses -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -Addresses $addresses -Gateways $gateways
    }

    if ($Target.ConfigureIPv6) {
        Set-AdapterStaticAddresses -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv6 `
            -Addresses ([pscustomobject]@{ IPAddress = $Target.IPv6Address; PrefixLength = $Target.IPv6PrefixLength }) `
            -Gateways ([pscustomobject]@{ NextHop = $Target.IPv6Gateway; RouteMetric = $null })
    }
}

function Get-DhcpLeftoverList {
    param([int]$InterfaceIndex)

    $found = @()
    $interface = Get-NetIPInterface -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ([string]$interface.Dhcp -ne "Enabled") { $found += "DHCP is still off" }

    # The persistent store is what Windows uses again after a restart or when the cable is plugged back in.
    foreach ($store in "ActiveStore", "PersistentStore") {
        Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -PolicyStore $store -ErrorAction SilentlyContinue |
            Where-Object { $_.PrefixOrigin -eq "Manual" -and $_.IPAddress -notlike "169.254.*" } |
            ForEach-Object { $found += "the address $($_.IPAddress) is still set" }
        Get-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix "0.0.0.0/0" -PolicyStore $store -ErrorAction SilentlyContinue |
            Where-Object { Test-ManualRouteRow -Route $_ } |
            ForEach-Object { $found += "the gateway $($_.NextHop) is still set" }
    }

    return @($found | Select-Object -Unique)
}

function Get-AddressRemovalList {
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    $extraAddresses = @($Target.AdditionalAddresses | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.IPAddress })
    $rows = @(Get-ReplaceableAddressRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 | Where-Object {
        if ($Target.UseDHCP) { $_.PrefixOrigin -eq "Manual" -and $_.IPAddress -notin $extraAddresses } else { $_.IPAddress -ne $Target.IPAddress -and $_.IPAddress -notin $extraAddresses }
    })
    if ($Target.ConfigureIPv6) {
        $newAddress = [System.Net.IPAddress]::Parse($Target.IPv6Address).ToString()
        $rows += @(Get-ReplaceableAddressRows -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv6 | Where-Object { $_.IPAddress -ne $newAddress })
    }

    return @($rows | ForEach-Object {
        "$($_.IPAddress)/$($_.PrefixLength)$(if ($_.PrefixOrigin -eq 'Dhcp') { ' (from DHCP)' })"
    })
}

function Get-AddressRemovalText {
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    $removed = @(Get-AddressRemovalList -Adapter $Adapter -Target $Target)
    if ($removed.Count -eq 0) { return "" }
    $label = if ($removed.Count -eq 1) { "This address will be removed" } else { "These addresses will be removed" }
    return "`n`n$label`:`n$($removed -join "`n")"
}

function Invoke-AdapterDNSTarget {
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    if ($Target.UseAutomatic) {
        Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ResetServerAddresses -ErrorAction Stop
        return
    }

    $servers = @($Target.Servers | Where-Object { Test-ValidIP $_ } | Select-Object -Unique)
    if ($servers.Count -eq 0) {
        throw "No valid DNS servers were supplied."
    }

    # Setting only IPv4 servers leaves the previous IPv6 servers in place, and Windows keeps asking them.
    if (@(Get-LeftoverIPv6DnsList -Adapter $Adapter -Servers $servers).Count -gt 0) {
        Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ResetServerAddresses -ErrorAction Stop
    }
    Set-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -ServerAddresses $servers -ErrorAction Stop
}

function Get-LeftoverIPv6DnsList {
    param(
        $Adapter,
        [string[]]$Servers
    )

    if (@($Servers | Where-Object { $_ -like "*:*" }).Count -gt 0) { return @() }
    return @(Get-StaticDnsServersFromRegistry -Adapter $Adapter -AddressFamily IPv6)
}

function Test-ManualRouteRow {
    param([object]$Route)

    if ($null -eq $Route) { return $false }
    # Routes learned from DHCP or a router run out. One that a person added doesn't.
    if ($Route.PSObject.Properties["ValidLifetime"] -and $Route.ValidLifetime -is [timespan] -and $Route.ValidLifetime -lt [timespan]::MaxValue) {
        return $false
    }
    return ([string]$Route.Protocol -eq "NetMgmt")
}

function Get-RoutePrefixInfo {
    param([string]$DestinationPrefix)

    $prefixText = ([string]$DestinationPrefix).Trim()
    if ([string]::IsNullOrWhiteSpace($prefixText) -or $prefixText -notmatch '^(.+)/(\d+)$') {
        return Get-ApplyValidationResult -IsValid $false -Message "Destination prefix must use CIDR format, for example 10.10.0.0/16 or 2001:db8::/64."
    }

    $address = $Matches[1].Trim()
    $prefixLength = [int]$Matches[2]
    if (Test-ValidIPv4Address -IP $address) {
        if ($prefixLength -lt 0 -or $prefixLength -gt 32) {
            return Get-ApplyValidationResult -IsValid $false -Message "IPv4 route prefix length must be from 0 to 32."
        }
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            AddressFamily = "IPv4"
            DestinationPrefix = "$address/$prefixLength"
            PrefixLength = $prefixLength
        }
    }

    if (Test-ValidIPv6Address -IP $address) {
        if ($prefixLength -lt 0 -or $prefixLength -gt 128) {
            return Get-ApplyValidationResult -IsValid $false -Message "IPv6 route prefix length must be from 0 to 128."
        }
        return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
            AddressFamily = "IPv6"
            DestinationPrefix = "$address/$prefixLength"
            PrefixLength = $prefixLength
        }
    }

    return Get-ApplyValidationResult -IsValid $false -Message "Destination prefix must start with a valid IPv4 or IPv6 address."
}

function Get-StaticRouteTarget {
    param(
        [string]$DestinationPrefix,
        [string]$NextHop,
        [string]$MetricText
    )

    $prefix = Get-RoutePrefixInfo -DestinationPrefix $DestinationPrefix
    if (-not $prefix.IsValid) { return $prefix }

    $nextHopText = ([string]$NextHop).Trim()
    if ([string]::IsNullOrWhiteSpace($nextHopText)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Next hop is required."
    }

    if ($prefix.AddressFamily -eq "IPv4" -and -not (Test-ValidIPv4Address -IP $nextHopText)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Next hop must be a valid IPv4 address for an IPv4 route."
    }
    if ($prefix.AddressFamily -eq "IPv6" -and -not (Test-ValidIPv6Address -IP $nextHopText)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Next hop must be a valid IPv6 address for an IPv6 route."
    }

    $metric = $null
    $metricInput = ([string]$MetricText).Trim()
    if (-not [string]::IsNullOrWhiteSpace($metricInput)) {
        $metricValue = 0
        if (-not [int]::TryParse($metricInput, [ref]$metricValue) -or $metricValue -lt 0 -or $metricValue -gt 9999) {
            return Get-ApplyValidationResult -IsValid $false -Message "Route metric must be a number from 0 to 9999."
        }
        $metric = $metricValue
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        DestinationPrefix = $prefix.DestinationPrefix
        AddressFamily = $prefix.AddressFamily
        NextHop = $nextHopText
        RouteMetric = $metric
    }
}

function Format-StaticRouteRows {
    param([object[]]$Routes)

    $rows = @($Routes)
    if ($rows.Count -eq 0) {
        return "No manual static routes found for the selected adapter."
    }

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Destination prefix                 Next hop                         Metric  Family") | Out-Null
    $sb.AppendLine("----------------------------------  -------------------------------  ------  ------") | Out-Null
    foreach ($route in $rows) {
        $family = if ([string]$route.DestinationPrefix -match ':') { "IPv6" } else { "IPv4" }
        $metric = if ($null -ne $route.RouteMetric) { [string]$route.RouteMetric } else { "--" }
        $sb.AppendLine(("{0,-34}  {1,-31}  {2,6}  {3}" -f $route.DestinationPrefix, $route.NextHop, $metric, $family)) | Out-Null
    }
    return $sb.ToString()
}

function Get-HostsSectionBeginMarker {
    return "# NETFORGE HOSTS BEGIN"
}

function Get-HostsSectionEndMarker {
    return "# NETFORGE HOSTS END"
}

function Get-HostsFilePath {
    return (Join-Path $env:WinDir "System32\drivers\etc\hosts")
}

function Get-HostsFileContent {
    # Returns the text with the encoding that turns it back into the same bytes.
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ Text = ""; Encoding = (New-Object System.Text.UTF8Encoding($false)) }
    }

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 2 -and (($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) -or ($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF))) {
        throw "The hosts file is saved as UTF-16, which Windows can't use. Save it as UTF-8 or ANSI, then try again."
    }

    foreach ($encoding in (New-Object System.Text.UTF8Encoding($false)), [System.Text.Encoding]::Default, [System.Text.Encoding]::GetEncoding(28591)) {
        $text = $encoding.GetString($bytes)
        if ([System.Linq.Enumerable]::SequenceEqual([byte[]]$encoding.GetBytes($text), [byte[]]$bytes)) {
            return [pscustomobject]@{ Text = $text; Encoding = $encoding }
        }
    }
}

function Get-HostsManagedSectionLimits {
    return [pscustomobject]@{
        MaxGroups = 64
        MaxEntriesPerGroup = 256
        MaxTotalEntries = 2048
        MaxHostNamesPerEntry = 16
    }
}

function Test-HostsManagedSectionLimits {
    param([object[]]$Groups)

    $limits = Get-HostsManagedSectionLimits
    $groupList = @($Groups)
    if ($groupList.Count -gt $limits.MaxGroups) {
        return Get-ApplyValidationResult -IsValid $false -Message "Managed hosts data exceeds the maximum of $($limits.MaxGroups) groups."
    }

    $totalEntries = 0
    foreach ($group in $groupList) {
        $entries = @($group.Entries)
        if ($entries.Count -gt $limits.MaxEntriesPerGroup) {
            return Get-ApplyValidationResult -IsValid $false -Message "Hosts group '$($group.Name)' exceeds the maximum of $($limits.MaxEntriesPerGroup) entries."
        }

        $totalEntries += $entries.Count
        if ($totalEntries -gt $limits.MaxTotalEntries) {
            return Get-ApplyValidationResult -IsValid $false -Message "Managed hosts data exceeds the maximum of $($limits.MaxTotalEntries) total entries."
        }

        foreach ($entry in $entries) {
            $hostNames = @($entry.HostNames | Where-Object { $_ } | Select-Object -Unique)
            if ($hostNames.Count -gt $limits.MaxHostNamesPerEntry) {
                return Get-ApplyValidationResult -IsValid $false -Message "A hosts entry in group '$($group.Name)' exceeds the maximum of $($limits.MaxHostNamesPerEntry) hostnames."
            }
        }
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        GroupCount = $groupList.Count
        TotalEntryCount = $totalEntries
    }
}

function Test-HostsGroupName {
    param([string]$Name)

    $value = ([string]$Name).Trim()
    return (-not [string]::IsNullOrWhiteSpace($value) -and $value.Length -le 64 -and $value -notmatch '[|#\r\n]')
}

function Test-HostsEntryHostName {
    param([string]$HostName)

    $value = ([string]$HostName).Trim()
    if ([string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 253) { return $false }
    foreach ($label in @($value -split '\.')) {
        if ([string]::IsNullOrWhiteSpace($label) -or $label.Length -gt 63) { return $false }
        if ($label -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$') { return $false }
    }
    return $true
}

function ConvertTo-HostsEntryHostNames {
    param([string]$HostNames)

    return @(([string]$HostNames -split '[,\s]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique))
}

function Get-HostsEntryTarget {
    param(
        [string]$GroupName,
        [string]$Address,
        [string]$HostNames
    )

    $group = ([string]$GroupName).Trim()
    $addressValue = ([string]$Address).Trim()
    $hostList = @(ConvertTo-HostsEntryHostNames -HostNames $HostNames)

    if (-not (Test-HostsGroupName -Name $group)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Hosts group name is required and cannot contain # or |."
    }
    if (-not (Test-ValidIP -IP $addressValue)) {
        return Get-ApplyValidationResult -IsValid $false -Message "Hosts entry address must be a valid IPv4 or IPv6 address."
    }
    if ($hostList.Count -eq 0) {
        return Get-ApplyValidationResult -IsValid $false -Message "Enter at least one hostname."
    }
    $limits = Get-HostsManagedSectionLimits
    if ($hostList.Count -gt $limits.MaxHostNamesPerEntry) {
        return Get-ApplyValidationResult -IsValid $false -Message "A hosts entry can contain at most $($limits.MaxHostNamesPerEntry) hostnames."
    }
    foreach ($hostName in $hostList) {
        if (-not (Test-HostsEntryHostName -HostName $hostName)) {
            return Get-ApplyValidationResult -IsValid $false -Message "Invalid hostname '$hostName'."
        }
    }

    return Get-ApplyValidationResult -IsValid $true -Message "" -Data @{
        GroupName = $group
        Address = $addressValue
        HostNames = $hostList
    }
}

function ConvertFrom-HostsManagedSection {
    param([string]$Text)

    $begin = Get-HostsSectionBeginMarker
    $end = Get-HostsSectionEndMarker
    $groups = @()
    $current = $null
    $inside = $false

    foreach ($rawLine in @(([string]$Text) -split "`r?`n")) {
        $line = [string]$rawLine
        if ($line.Trim() -eq $begin) {
            $inside = $true
            continue
        }
        if ($line.Trim() -eq $end) {
            break
        }
        if (-not $inside) { continue }

        if ($line -match '^\s*#\s*NetForge group:\s*(.+?)\s*\|\s*(enabled|disabled)\s*$') {
            if ($current) { $groups += [pscustomobject]$current }
            $current = [ordered]@{
                Name = $Matches[1].Trim()
                Enabled = ($Matches[2].ToLowerInvariant() -eq "enabled")
                Entries = @()
            }
            continue
        }

        if ($null -eq $current) { continue }
        $entryLine = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($entryLine)) { continue }
        if ($entryLine.StartsWith("#")) { $entryLine = $entryLine.Substring(1).Trim() }
        if ([string]::IsNullOrWhiteSpace($entryLine) -or $entryLine.StartsWith("#")) { continue }
        if ($entryLine -match '^(\S+)\s+(.+)$') {
            $address = $Matches[1].Trim()
            $hostText = ($Matches[2] -split '\s+#', 2)[0].Trim()
            $hostList = @(ConvertTo-HostsEntryHostNames -HostNames $hostText)
            if ((Test-ValidIP -IP $address) -and $hostList.Count -gt 0) {
                $current.Entries += [pscustomobject]@{
                    Address = $address
                    HostNames = $hostList
                }
            }
        }
    }

    if ($current) { $groups += [pscustomobject]$current }
    $limitResult = Test-HostsManagedSectionLimits -Groups $groups
    if (-not $limitResult.IsValid) { throw $limitResult.Message }
    return ,@($groups)
}

function ConvertTo-HostsManagedSection {
    param([object[]]$Groups)

    $limitResult = Test-HostsManagedSectionLimits -Groups $Groups
    if (-not $limitResult.IsValid) { throw $limitResult.Message }

    $lines = @((Get-HostsSectionBeginMarker))
    foreach ($group in @($Groups)) {
        $name = ([string]$group.Name).Trim() -replace '[\r\n]', ' '
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $state = if ([bool]$group.Enabled) { "enabled" } else { "disabled" }
        $lines += "# NetForge group: $name | $state"
        foreach ($entry in @($group.Entries)) {
            $address = ([string]$entry.Address).Trim()
            $hostText = (@($entry.HostNames) | Where-Object { $_ } | Select-Object -Unique) -join " "
            if ([string]::IsNullOrWhiteSpace($address) -or [string]::IsNullOrWhiteSpace($hostText)) { continue }
            $entryLine = "$address $hostText"
            if (-not [bool]$group.Enabled) { $entryLine = "# $entryLine" }
            $lines += $entryLine
        }
        $lines += ""
    }
    $lines += (Get-HostsSectionEndMarker)
    return ($lines -join "`r`n")
}

function Update-HostsManagedSection {
    # Replaces the NetForge block, or adds one at the end. The rest of the text stays as it is.
    param(
        [string]$CurrentText,
        [object[]]$Groups
    )

    $begin = [regex]::Escape((Get-HostsSectionBeginMarker))
    $end = [regex]::Escape((Get-HostsSectionEndMarker))
    $newLine = if ($CurrentText.Contains("`n") -and -not $CurrentText.Contains("`r`n")) { "`n" } else { "`r`n" }
    $section = (ConvertTo-HostsManagedSection -Groups $Groups) -replace "`r`n", $newLine

    # The lookahead keeps a stray begin marker higher up from swallowing the lines after it.
    $block = [regex]::Match($CurrentText, "(?ims)(?:^|(?<=\A\uFEFF))[ \t]*$begin[ \t]*\r?\n(?:(?!^[ \t]*$begin).)*?^[ \t]*$end[ \t]*(?=\r?$)")
    if ($block.Success) {
        return $CurrentText.Substring(0, $block.Index) + $section + $CurrentText.Substring($block.Index + $block.Length)
    }

    $separator = if ($CurrentText.Trim([char]0xFEFF).Length -eq 0 -or $CurrentText.EndsWith("`n")) { "" } else { $newLine }
    return $CurrentText + $separator + $section + $newLine
}

function Format-HostsGroupRows {
    param([object[]]$Groups)

    $rows = @($Groups)
    if ($rows.Count -eq 0) {
        return "No NetForge-managed hosts groups found."
    }

    $sb = New-Object System.Text.StringBuilder
    foreach ($group in $rows) {
        $state = if ([bool]$group.Enabled) { "enabled" } else { "disabled" }
        $entries = @($group.Entries)
        $entryWord = if ($entries.Count -eq 1) { "entry" } else { "entries" }
        $sb.AppendLine("[$state] $($group.Name) ($($entries.Count) $entryWord)") | Out-Null
        foreach ($entry in $entries) {
            $sb.AppendLine(("  {0,-39} {1}" -f $entry.Address, ((@($entry.HostNames) -join " ")))) | Out-Null
        }
    }
    return $sb.ToString()
}

function Invoke-ProfileEnvironmentTarget {
    param(
        $Adapter,
        [pscustomobject]$Target
    )

    if ($Target.ConfigureNetworkCategory) {
        Set-NetConnectionProfile -InterfaceIndex $Adapter.ifIndex -NetworkCategory $Target.NetworkCategory -ErrorAction Stop
    }

    if ($Target.ConfigureProxy) {
        Set-SystemProxyState -Enabled ([bool]$Target.ProxyEnabled) -Server $Target.ProxyServer -Bypass $Target.ProxyBypass
    }

    if ($Target.ConfigureDefaultPrinter) {
        Set-DefaultPrinterByName -Name $Target.DefaultPrinterName
    }

    if ($Target.ConfigureMappedDrives) {
        Set-MappedDriveState -MappedDrives $Target.MappedDrives -NonInteractive:$Silent -DisconnectOthers:([bool]$Target.DisconnectOtherDrives)
    }
}

function ConvertTo-CleanMacAddress {
    param([string]$MacAddress)

    if ([string]::IsNullOrWhiteSpace($MacAddress)) { return "" }
    return ($MacAddress -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
}

function Test-ValidMacAddress {
    param([string]$MacAddress)

    $clean = ConvertTo-CleanMacAddress -MacAddress $MacAddress
    if ($clean.Length -ne 12) { return $false }
    if ($clean -notmatch '^[0-9A-F]{12}$') { return $false }
    if ($clean -match '^(00){6}$' -or $clean -match '^(FF){6}$') { return $false }

    $firstOctet = [Convert]::ToInt32($clean.Substring(0, 2), 16)
    return (($firstOctet -band 1) -eq 0)
}

function Get-RandomMacAddress {
    $bytes = New-Object byte[] 6
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }

    $bytes[0] = [byte](($bytes[0] -bor 0x02) -band 0xFE)
    return (($bytes | ForEach-Object { $_.ToString("X2") }) -join "")
}

function Get-AdapterRegistryPath {
    param($Adapter)

    if ($null -eq $Adapter) { return $null }

    $adapterGuid = $Adapter.InterfaceGuid
    if (-not $adapterGuid) {
        $cimAdapter = Get-CimInstance -ClassName Win32_NetworkAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceIndex -eq $Adapter.ifIndex } | Select-Object -First 1
        if ($cimAdapter) {
            $adapterGuid = $cimAdapter.GUID
        }
    }

    if (-not $adapterGuid) { return $null }

    $classPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}"
    $registryKey = Get-ChildItem -LiteralPath $classPath -ErrorAction SilentlyContinue | Where-Object {
        $properties = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
        $properties.NetCfgInstanceId -eq $adapterGuid
    } | Select-Object -First 1

    if ($registryKey) { return $registryKey.PSPath }
    return $null
}

function Get-MacOverride {
    param($Adapter)

    $registryPath = Get-AdapterRegistryPath -Adapter $Adapter
    if (-not $registryPath) { return $null }

    $properties = Get-ItemProperty -LiteralPath $registryPath -Name NetworkAddress -ErrorAction SilentlyContinue
    if ($properties -and $properties.NetworkAddress) {
        return $properties.NetworkAddress
    }

    return $null
}

function Show-MacOverrideDisplay {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        $script:txtMacOverrideCurrent.Text = "--"
        $script:txtMacOverrideStatus.Text = "No adapter selected"
        $script:txtMacOverride.Text = ""
        return
    }

    $script:txtMacOverrideCurrent.Text = if ($adapter.MacAddress) { $adapter.MacAddress } else { "--" }
    $override = Get-MacOverride -Adapter $adapter
    if ($override) {
        $script:txtMacOverrideStatus.Text = "Override active: $override"
        $script:txtMacOverrideStatus.Foreground = $window.Resources["AccentOrangeBrush"]
        $script:txtMacOverride.Text = $override
    } else {
        $script:txtMacOverrideStatus.Text = "No override"
        $script:txtMacOverrideStatus.Foreground = $window.Resources["TextPrimaryBrush"]
        $script:txtMacOverride.Text = ""
    }
}

function Get-AdapterRestartPlan {
    param($Adapter)

    if ($null -eq $Adapter) {
        return [pscustomobject]@{
            IsValid = $false
            ShouldRestart = $false
            AdapterName = ""
            Message = "No adapter selected."
        }
    }

    if ($Adapter.Status -ne "Up") {
        return [pscustomobject]@{
            IsValid = $true
            ShouldRestart = $false
            AdapterName = [string]$Adapter.Name
            Message = "Adapter is not active; change applies next time it is enabled."
        }
    }

    return [pscustomobject]@{
        IsValid = $true
        ShouldRestart = $true
        AdapterName = [string]$Adapter.Name
        Message = ""
    }
}

function Set-MacRestartControlState {
    param([bool]$Running)

    if ($script:btnApplyMac) { $script:btnApplyMac.IsEnabled = -not $Running }
    if ($script:btnRevertMac) { $script:btnRevertMac.IsEnabled = -not $Running }
}

function Complete-MacAdapterRestart {
    param(
        [bool]$Success,
        [string]$Message,
        [hashtable]$State
    )

    if ($Success) {
        Update-Status "$($State.DoneText) $Message" -Type Success
        Refresh-AdapterList
        return
    }

    Update-Status "$($State.FailedText): $Message" -Type Error
    Show-MessageBox -Message "$($State.DialogText):`n$Message" -Title $State.DialogTitle -Icon Error
}

function Complete-MacRestartWork {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:MacRestartRunning = $false
    Set-MacRestartControlState -Running $false

    $outcome = @($Result)[0]
    if (-not $ErrorMessage -and -not $outcome) { $ErrorMessage = "Adapter restart returned no result." }
    if ($ErrorMessage) {
        Complete-MacAdapterRestart -Success $false -Message $ErrorMessage -State $State
    } else {
        Complete-MacAdapterRestart -Success $outcome.Success -Message $outcome.Message -State $State
    }
}

function Invoke-AdapterRestartForMac {
    param(
        $Adapter,
        [hashtable]$State
    )

    $plan = Get-AdapterRestartPlan -Adapter $Adapter
    if (-not $plan.IsValid) {
        [void](Complete-MacAdapterRestart -Success $false -Message $plan.Message -State $State)
        return $false
    }
    if (-not $plan.ShouldRestart) {
        [void](Complete-MacAdapterRestart -Success $true -Message $plan.Message -State $State)
        return $true
    }
    if ($script:MacRestartRunning) {
        [void](Complete-MacAdapterRestart -Success $false -Message "An adapter restart is already in progress." -State $State)
        return $false
    }

    $script:MacRestartRunning = $true
    Set-MacRestartControlState -Running $true

    $ps = [PowerShell]::Create()
    $ps.AddScript({
        param([string]$AdapterName)

        $adapterDisabled = $false
        try {
            Disable-NetAdapter -Name $AdapterName -Confirm:$false -ErrorAction Stop | Out-Null
            $adapterDisabled = $true
            Start-Sleep -Milliseconds 1200
            Enable-NetAdapter -Name $AdapterName -Confirm:$false -ErrorAction Stop | Out-Null
            $adapterDisabled = $false
            Start-Sleep -Milliseconds 1200
            return [pscustomobject]@{ Success = $true; Message = "Adapter restarted." }
        } catch {
            $message = $_.Exception.Message
            if ($adapterDisabled) {
                try {
                    Enable-NetAdapter -Name $AdapterName -Confirm:$false -ErrorAction Stop | Out-Null
                    $message = "$message The adapter was re-enabled during recovery."
                } catch {
                    $message = "$message The adapter could not be re-enabled: $($_.Exception.Message)"
                }
            }
            return [pscustomobject]@{ Success = $false; Message = $message }
        }
    }).AddArgument($plan.AdapterName) | Out-Null

    try {
        Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-MacRestartWork' -State $State -IntervalMilliseconds 200 -FinishOnCloseSeconds 120
        return $true
    } catch {
        $ps.Dispose()
        $script:MacRestartRunning = $false
        Set-MacRestartControlState -Running $false
        [void](Complete-MacAdapterRestart -Success $false -Message $_.Exception.Message -State $State)
        return $false
    }
}

function Invoke-GenerateMacAddress {
    $script:txtMacOverride.Text = Get-RandomMacAddress
    Update-Status "Generated locally administered unicast MAC address"
}

function Invoke-MacOverride {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $cleanMac = ConvertTo-CleanMacAddress -MacAddress $script:txtMacOverride.Text
    if (-not (Test-ValidMacAddress -MacAddress $cleanMac)) {
        Show-MessageBox -Message "Enter a valid 12-character unicast MAC address." -Title "Invalid MAC Address" -Icon Error
        return
    }

    $registryPath = Get-AdapterRegistryPath -Adapter $adapter
    if (-not $registryPath) {
        Show-MessageBox -Message "Could not locate the Windows registry key for '$($adapter.Name)'." -Title "MAC Override Failed" -Icon Error
        return
    }

    Update-Status "Applying MAC override to $($adapter.Name)..."
    try {
        New-ItemProperty -LiteralPath $registryPath -Name NetworkAddress -Value $cleanMac -PropertyType String -Force -ErrorAction Stop | Out-Null
        [void](Invoke-AdapterRestartForMac -Adapter $adapter -State @{
            DoneText = "MAC override $cleanMac applied."
            FailedText = "MAC override failed"
            DialogText = "Failed to apply MAC override"
            DialogTitle = "MAC Override Failed"
        })
    } catch {
        Update-Status "MAC override failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Failed to apply MAC override:`n$($_.Exception.Message)" -Title "MAC Override Failed" -Icon Error
    }
}

function Invoke-MacRevert {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $registryPath = Get-AdapterRegistryPath -Adapter $adapter
    if (-not $registryPath) {
        Show-MessageBox -Message "Could not locate the Windows registry key for '$($adapter.Name)'." -Title "MAC Revert Failed" -Icon Error
        return
    }

    Update-Status "Reverting MAC override on $($adapter.Name)..."
    try {
        Remove-ItemProperty -LiteralPath $registryPath -Name NetworkAddress -ErrorAction SilentlyContinue
        [void](Invoke-AdapterRestartForMac -Adapter $adapter -State @{
            DoneText = "MAC override removed."
            FailedText = "MAC revert failed"
            DialogText = "Failed to revert MAC override"
            DialogTitle = "MAC Revert Failed"
        })
    } catch {
        Update-Status "MAC revert failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Failed to revert MAC override:`n$($_.Exception.Message)" -Title "MAC Revert Failed" -Icon Error
    }
}

function Get-InterfaceMetricSummary {
    param(
        $Adapter,
        [string]$AddressFamily
    )

    if ($null -eq $Adapter) { return "--" }

    $ipInterface = Get-NetIPInterface -InterfaceIndex $Adapter.ifIndex -AddressFamily $AddressFamily -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $ipInterface) { return "--" }

    $mode = if ($ipInterface.AutomaticMetric -eq "Enabled") { "Auto" } else { "Manual" }
    return "$($ipInterface.InterfaceMetric) ($mode)"
}

function Show-InterfaceMetricDisplay {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        $script:txtMetricIPv4Current.Text = "--"
        $script:txtMetricIPv6Current.Text = "--"
        $script:txtInterfaceMetric.Text = "25"
        return
    }

    $script:txtMetricIPv4Current.Text = Get-InterfaceMetricSummary -Adapter $adapter -AddressFamily IPv4
    $script:txtMetricIPv6Current.Text = Get-InterfaceMetricSummary -Adapter $adapter -AddressFamily IPv6

    $ipv4 = Get-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ipv4 -and $ipv4.InterfaceMetric) {
        $script:txtInterfaceMetric.Text = $ipv4.InterfaceMetric.ToString()
    }
}

function Test-ValidInterfaceMetric {
    param([string]$Metric)

    $value = 0
    if (-not [int]::TryParse($Metric, [ref]$value)) { return $false }
    return ($value -ge 1 -and $value -le 9999)
}

function Get-AdapterBindingPriorityPlan {
    param([string]$Mode)

    switch ($Mode) {
        "IPv4First" {
            return [pscustomobject]@{
                Mode = "IPv4First"
                IPv4Metric = 10
                IPv6Metric = 50
                Description = "IPv4 first"
            }
        }
        "IPv6First" {
            return [pscustomobject]@{
                Mode = "IPv6First"
                IPv4Metric = 50
                IPv6Metric = 10
                Description = "IPv6 first"
            }
        }
        default {
            throw "Unknown binding priority mode '$Mode'."
        }
    }
}

function Invoke-AdapterBindingPriority {
    param([string]$Mode)

    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    try {
        $plan = Get-AdapterBindingPriorityPlan -Mode $Mode
        Update-Status "Applying $($plan.Description) binding priority to $($adapter.Name)..."
        Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -AutomaticMetric Disabled -InterfaceMetric $plan.IPv4Metric -ErrorAction Stop
        Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv6 -AutomaticMetric Disabled -InterfaceMetric $plan.IPv6Metric -ErrorAction Stop
        Show-InterfaceMetricDisplay
        Update-AdapterDetails
        Write-OperationLog -Action "Adapter binding priority" -Result "Succeeded" -Detail "Adapter=$($adapter.Name); Mode=$($plan.Mode); IPv4=$($plan.IPv4Metric); IPv6=$($plan.IPv6Metric)"
        Update-Status "$($plan.Description) binding priority applied to $($adapter.Name)" -Type Success
    } catch {
        Update-Status "Binding priority update failed: $($_.Exception.Message)" -Type Error
        Write-OperationLog -Action "Adapter binding priority" -Result "Failed" -Detail $_.Exception.Message
        Show-MessageBox -Message "Failed to apply adapter binding priority:`n$($_.Exception.Message)" -Title "Binding Priority Failed" -Icon Error
    }
}

function Invoke-ApplyInterfaceMetric {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $metricText = $script:txtInterfaceMetric.Text.Trim()
    if (-not (Test-ValidInterfaceMetric -Metric $metricText)) {
        Show-MessageBox -Message "Enter a metric from 1 to 9999. Lower metrics take priority." -Title "Invalid Metric" -Icon Error
        return
    }

    if (-not $script:chkMetricIPv4.IsChecked -and -not $script:chkMetricIPv6.IsChecked) {
        Show-MessageBox -Message "Choose IPv4, IPv6, or both before applying a metric." -Title "No Address Family Selected" -Icon Warning
        return
    }

    $metric = [int]$metricText
    Update-Status "Applying interface metric $metric to $($adapter.Name)..."

    try {
        if ($script:chkMetricIPv4.IsChecked) {
            Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -AutomaticMetric Disabled -InterfaceMetric $metric -ErrorAction Stop
        }
        if ($script:chkMetricIPv6.IsChecked) {
            Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv6 -AutomaticMetric Disabled -InterfaceMetric $metric -ErrorAction Stop
        }

        Show-InterfaceMetricDisplay
        Update-AdapterDetails
        Update-Status "Interface metric $metric applied to $($adapter.Name)" -Type Success
    } catch {
        Update-Status "Metric update failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Failed to apply interface metric:`n$($_.Exception.Message)" -Title "Metric Update Failed" -Icon Error
    }
}

function Invoke-AutomaticInterfaceMetric {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    if (-not $script:chkMetricIPv4.IsChecked -and -not $script:chkMetricIPv6.IsChecked) {
        Show-MessageBox -Message "Choose IPv4, IPv6, or both before restoring automatic metrics." -Title "No Address Family Selected" -Icon Warning
        return
    }

    Update-Status "Restoring automatic interface metric on $($adapter.Name)..."

    try {
        if ($script:chkMetricIPv4.IsChecked) {
            Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -AutomaticMetric Enabled -ErrorAction Stop
        }
        if ($script:chkMetricIPv6.IsChecked) {
            Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv6 -AutomaticMetric Enabled -ErrorAction Stop
        }

        Show-InterfaceMetricDisplay
        Update-AdapterDetails
        Update-Status "Automatic interface metric restored on $($adapter.Name)" -Type Success
    } catch {
        Update-Status "Automatic metric restore failed: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message "Failed to restore automatic metric:`n$($_.Exception.Message)" -Title "Metric Restore Failed" -Icon Error
    }
}

function Get-SubnetFromPrefix {
    param([int]$Prefix)
    $mask = [uint32]([math]::Pow(2, 32) - [math]::Pow(2, 32 - $Prefix))
    $bytes = [BitConverter]::GetBytes($mask)
    [Array]::Reverse($bytes)
    return "{0}.{1}.{2}.{3}" -f $bytes[0], $bytes[1], $bytes[2], $bytes[3]
}


