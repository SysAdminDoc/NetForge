# ============================================================================
# APPLY FUNCTIONS
# ============================================================================
function Apply-IPConfiguration {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $target = Get-IPApplyTarget
    if (-not $target.IsValid) {
        Show-MessageBox -Message $target.Message -Title "Validation Error" -Icon Error
        Update-Status $target.Message -Type Error
        return
    }

    $result = Show-MessageBox -Message "Apply IP configuration to '$($adapter.Name)'?$(Get-AddressRemovalText -Adapter $adapter -Target $target)" -Title "Confirm" -Buttons YesNo -Icon Question
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Applying IP configuration..."

    $success = Invoke-NetworkMutation -Adapter $adapter -ActionName "Apply IP configuration" -OfferTimedRevert -ScriptBlock {
        Invoke-AdapterIPTarget -Adapter $adapter -Target $target
    }

    if ($success) {
        if ($script:NetworkApplyNotes.Count -gt 0) {
            Update-Status "$($target.StatusMessage) on $($adapter.Name). $($script:NetworkApplyNotes -join ' ')" -Type Warning
        } else {
            Update-Status "$($target.StatusMessage) on $($adapter.Name)" -Type Success
        }
        Start-OneShotTimer -DelayMilliseconds 500 -Command "Update-AdapterDisplay"
    }
}

function Apply-DNSConfiguration {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $target = Get-DNSApplyTarget
    if (-not $target.IsValid) {
        Show-MessageBox -Message $target.Message -Title "Validation Error" -Icon Error
        Update-Status $target.Message -Type Error
        return
    }
    if ($script:DnsApplyPreviewRunning) { return }

    try {
        $plan = Get-DnsApplyPreviewPlan -Adapter $adapter -Target $target
    } catch {
        $plan = [pscustomobject]@{ Lines = @("DNS apply preview failed: $($_.Exception.Message)"); Servers = @() }
    }
    if (@($plan.Servers).Count -eq 0) {
        Confirm-DnsApply -Adapter $adapter -Target $target -PreviewLines @($plan.Lines)
        return
    }

    # Each resolver that doesn't answer costs up to 900 ms, so the check runs in a worker.
    $script:DnsApplyPreviewRunning = $true
    $script:btnApplyDns.IsEnabled = $false
    Update-Status "Checking the DNS servers before applying..."
    $workerScript = $script:WorkerPrelude + "`n" + (Get-WorkerFunctionScript -Name @('Test-ValidIP', 'New-DnsQueryMessage', 'Invoke-DnsUdpProbe', 'Get-DnsResolverLatencyRows'))
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($workerScript)
    [void]$ps.AddStatement().AddCommand('Get-DnsResolverLatencyRows').AddParameter('Servers', [string[]]@($plan.Servers)).AddParameter('TimeoutMs', 900)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-DnsApplyPreview' -TimeoutSeconds 30 -State @{ Adapter = $adapter; Target = $target; Lines = @($plan.Lines) }
}

function Complete-DnsApplyPreview {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:DnsApplyPreviewRunning = $false
    $script:btnApplyDns.IsEnabled = $true
    $lines = if ($ErrorMessage) {
        @($State.Lines) + @("DNS apply preview failed: $ErrorMessage")
    } else {
        Add-DnsApplyLatencyLines -Lines $State.Lines -LatencyRows @($Result)
    }
    Confirm-DnsApply -Adapter $State.Adapter -Target $State.Target -PreviewLines @($lines)
}

function Confirm-DnsApply {
    param($Adapter, [pscustomobject]$Target, [string[]]$PreviewLines)

    Update-DnsHealthOutput -Lines $PreviewLines -Header "DNS apply preview"
    $previewText = ($PreviewLines | Select-Object -First 10) -join "`n"
    if ($PreviewLines.Count -gt 10) {
        $previewText += "`n..."
    }

    $result = Show-MessageBox -Message "Apply DNS configuration to '$($Adapter.Name)'?`n`n$previewText" -Title "Confirm" -Buttons YesNo -Icon Question
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Applying DNS configuration..."

    $success = Invoke-NetworkMutation -Adapter $Adapter -ActionName "Apply DNS configuration" -OfferTimedRevert -ScriptBlock {
        Invoke-AdapterDNSTarget -Adapter $Adapter -Target $Target
    }

    if ($success) {
        Update-Status "$($Target.StatusMessage) to $($Adapter.Name)" -Type Success
        Update-AdapterDetails
    }
}

function Apply-Profile {
    $adapter = Get-SelectedAdapter
    $selected = $script:lstProfiles.SelectedItem

    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    if ($null -eq $selected) {
        Show-MessageBox -Message "Please select a profile to apply." -Title "No Profile Selected" -Icon Warning
        return
    }

    $profile = $selected.Tag
    $target = Get-ProfileApplyTarget -ProfileData $profile
    $removalText = if ($target.IsValid) { Get-AddressRemovalText -Adapter $adapter -Target $target } else { "" }
    $result = Show-MessageBox -Message "Apply profile '$($profile.Name)' to adapter '$($adapter.Name)'?$removalText" -Title "Confirm" -Buttons YesNo -Icon Question
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    [void](Invoke-ApplyProfileObject -ProfileData $profile -Adapter $adapter -Source "Manual")
}

function Resolve-CliProfile {
    param(
        [string]$ProfileName,
        [object[]]$Profiles = $null
    )

    $name = ([string]$ProfileName).Trim()
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw "Use -ApplyProfile with a saved profile name."
    }

    if ($null -eq $Profiles) {
        $Profiles = @(Get-Profiles)
    }

    $matches = @($Profiles | Where-Object { $_.Name -ieq $name })
    if ($matches.Count -eq 1) {
        return $matches[0]
    }

    if ($matches.Count -gt 1) {
        throw "Profile '$name' is ambiguous; remove duplicate profile files before using CLI apply."
    }

    $available = @($Profiles | ForEach-Object { $_.Name } | Sort-Object)
    $availableText = if ($available.Count -gt 0) { $available -join ", " } else { "none" }
    throw "Profile '$name' was not found in $script:ProfilesPath. Available profiles: $availableText."
}

function Resolve-CliAdapter {
    param(
        [string]$AdapterName = "",
        [object[]]$Adapters = $null
    )

    $selector = ([string]$AdapterName).Trim()
    if ($null -eq $Adapters) {
        if ([string]::IsNullOrWhiteSpace($selector)) {
            $Adapters = @(Get-NetworkAdapters)
        } else {
            $Adapters = @(Get-CachedNetAdapterList)
        }
    }

    if ([string]::IsNullOrWhiteSpace($selector)) {
        $active = @($Adapters | Where-Object { $_.Status -eq "Up" })
        if ($active.Count -gt 0) { return $active[0] }
        if ($Adapters.Count -gt 0) { return $Adapters[0] }
        throw "No network adapters are available."
    }

    $matches = @($Adapters | Where-Object {
        $_.Name -ieq $selector -or
        [string]$_.ifIndex -eq $selector -or
        $_.InterfaceDescription -ieq $selector
    })

    if ($matches.Count -eq 0) {
        $matches = @($Adapters | Where-Object {
            $_.Name -like "*$selector*" -or $_.InterfaceDescription -like "*$selector*"
        })
    }

    if ($matches.Count -eq 1) {
        return $matches[0]
    }

    if ($matches.Count -gt 1) {
        $matchText = @($matches | ForEach-Object { "$($_.Name) [$($_.ifIndex)]" }) -join ", "
        throw "Adapter '$selector' is ambiguous: $matchText."
    }

    $available = @($Adapters | ForEach-Object { "$($_.Name) [$($_.ifIndex)]" })
    $availableText = if ($available.Count -gt 0) { $available -join ", " } else { "none" }
    throw "Adapter '$selector' was not found. Available adapters: $availableText."
}

function Invoke-CliApplyProfile {
    param(
        [string]$ProfileName,
        [string]$AdapterSelector = "",
        [switch]$Quiet
    )

    if ($Quiet) { $WarningPreference = "SilentlyContinue" }
    try {
        $profile = Resolve-CliProfile -ProfileName $ProfileName
        $adapter = Resolve-CliAdapter -AdapterName $AdapterSelector
        $success = Invoke-ApplyProfileObject -ProfileData $profile -Adapter $adapter -Source "Cli"

        if (-not $success) {
            Write-OperationLog -Action "CLI apply profile" -Result "Failed" -Detail "Profile=$($profile.Name); Adapter=$($adapter.Name)"
            exit 1
        }

        Write-OperationLog -Action "CLI apply profile" -Result "Succeeded" -Detail "Profile=$($profile.Name); Adapter=$($adapter.Name)"
        if (-not $Quiet) {
            Write-Host "Applied profile '$($profile.Name)' to adapter '$($adapter.Name)'."
        }
        exit 0
    } catch {
        $message = $_.Exception.Message
        Write-OperationLog -Action "CLI apply profile" -Result "Failed" -Detail $message
        Write-Error $message
        exit 1
    }
}

function Get-RdpLaunchPlan {
    param([string]$Target)

    $text = ([string]$Target).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return [pscustomobject]@{
            IsValid = $false
            Message = "Enter a Remote Desktop host or .rdp file path."
            FilePath = "mstsc.exe"
            ArgumentList = ""
            DisplayTarget = ""
        }
    }

    $expanded = [Environment]::ExpandEnvironmentVariables($text)
    if ($expanded.EndsWith(".rdp", [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not (Test-Path -LiteralPath $expanded -PathType Leaf)) {
            return [pscustomobject]@{
                IsValid = $false
                Message = "RDP file was not found: $expanded"
                FilePath = "mstsc.exe"
                ArgumentList = ""
                DisplayTarget = $expanded
            }
        }

        $fullPath = [System.IO.Path]::GetFullPath($expanded)
        return [pscustomobject]@{
            IsValid = $true
            Message = ""
            FilePath = "mstsc.exe"
            ArgumentList = '"' + (($fullPath -replace '(\\+)$', '$1$1') -replace '"', '\"') + '"'
            DisplayTarget = $fullPath
        }
    }

    if ($text -notmatch '^[A-Za-z0-9._:\-\[\]]+$') {
        return [pscustomobject]@{
            IsValid = $false
            Message = "RDP host may contain only letters, numbers, dots, dashes, underscores, colons, and brackets. Use a saved .rdp file for advanced options."
            FilePath = "mstsc.exe"
            ArgumentList = ""
            DisplayTarget = $text
        }
    }

    return [pscustomobject]@{
        IsValid = $true
        Message = ""
        FilePath = "mstsc.exe"
        ArgumentList = "/v:$text"
        DisplayTarget = $text
    }
}

function Set-RdpLaunchStatus {
    param(
        [string]$Message,
        [string]$Type = "Info"
    )

    if ($script:txtRdpStatus) {
        $script:txtRdpStatus.Text = $Message
        switch ($Type) {
            "Success" { $script:txtRdpStatus.Foreground = $window.Resources["AccentGreenBrush"] }
            "Error"   { $script:txtRdpStatus.Foreground = $window.Resources["AccentRedBrush"] }
            "Warning" { $script:txtRdpStatus.Foreground = $window.Resources["AccentOrangeBrush"] }
            default   { $script:txtRdpStatus.Foreground = $window.Resources["TextSecondaryBrush"] }
        }
    }

    Update-Status $Message -Type $Type
}

function Update-RdpProfileControls {
    if ($script:btnRevertRdpProfile) {
        $script:btnRevertRdpProfile.IsEnabled = ($null -ne $script:RdpRestoreSnapshot)
    }
}

function Get-RdpProfileNameSelection {
    if ($script:txtRdpProfileName -and -not [string]::IsNullOrWhiteSpace($script:txtRdpProfileName.Text)) {
        return $script:txtRdpProfileName.Text.Trim()
    }

    if ($script:lstProfiles -and $script:lstProfiles.SelectedItem -and $script:lstProfiles.SelectedItem.Tag) {
        return [string]$script:lstProfiles.SelectedItem.Tag.Name
    }

    return ""
}

function Get-RdpAdapterSelection {
    $selector = if ($script:txtRdpAdapterName) { $script:txtRdpAdapterName.Text.Trim() } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($selector)) {
        return Resolve-CliAdapter -AdapterName $selector
    }

    $selected = Get-SelectedAdapter
    if ($selected) { return $selected }

    return Resolve-CliAdapter
}

function Stop-RdpMonitor {
    if ($script:RdpMonitorTimer) {
        $script:RdpMonitorTimer.Stop()
    }
}

function Invoke-RdpProfileRevert {
    param([string]$Reason = "Manual")

    if ($null -eq $script:RdpRestoreSnapshot) {
        Set-RdpLaunchStatus -Message "No RDP profile snapshot is available to revert." -Type Warning
        return $false
    }

    $snapshot = $script:RdpRestoreSnapshot
    $target = $script:RdpLaunchTarget
    $script:RdpRestoreSnapshot = $null
    $script:RdpProcess = $null
    $script:RdpLaunchTarget = ""
    Stop-RdpMonitor
    Update-RdpProfileControls

    $result = Restore-NetworkSnapshot -Snapshot $snapshot
    if ($result.Restored) {
        Write-OperationLog -Action "RDP profile revert" -Result "Succeeded" -Detail "Reason=$Reason; Target=$target; $($result.Message)"
        Set-RdpLaunchStatus -Message "RDP profile reverted after $Reason. $($result.Message)" -Type Success
        return $true
    }

    Write-OperationLog -Action "RDP profile revert" -Result "Failed" -Detail "Reason=$Reason; Target=$target; $($result.Message)"
    Set-RdpLaunchStatus -Message "RDP profile revert failed: $($result.Message)" -Type Error
    return $false
}

function Watch-RdpProcess {
    if ($null -eq $script:RdpProcess) {
        Stop-RdpMonitor
        return
    }

    try {
        if ($script:RdpProcess.HasExited) {
            [void](Invoke-RdpProfileRevert -Reason "disconnect")
        }
    } catch {
        Write-OperationLog -Action "RDP process monitor" -Result "Failed" -Detail $_.Exception.Message
        [void](Invoke-RdpProfileRevert -Reason "monitor failure")
    }
}

function Start-RdpMonitor {
    if ($null -eq $script:RdpMonitorTimer) {
        $script:RdpMonitorTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:RdpMonitorTimer.Interval = [TimeSpan]::FromSeconds(5)
        $script:RdpMonitorTimer.Add_Tick({ Watch-RdpProcess })
    }

    $script:RdpMonitorTimer.Start()
}

function Invoke-RdpProfileLaunch {
    if ($script:RdpProcess -and -not $script:RdpProcess.HasExited) {
        Set-RdpLaunchStatus -Message "An RDP profile launch is already being monitored for $script:RdpLaunchTarget." -Type Warning
        return
    }

    $plan = Get-RdpLaunchPlan -Target $script:txtRdpTarget.Text
    if (-not $plan.IsValid) {
        Set-RdpLaunchStatus -Message $plan.Message -Type Error
        return
    }

    $profileName = Get-RdpProfileNameSelection
    if ([string]::IsNullOrWhiteSpace($profileName)) {
        Set-RdpLaunchStatus -Message "Enter a profile name or select a saved profile before launching RDP." -Type Error
        return
    }

    try {
        $profile = Resolve-CliProfile -ProfileName $profileName
        $adapter = Get-RdpAdapterSelection
        $applied = Invoke-ApplyProfileObject -ProfileData $profile -Adapter $adapter -Source "Rdp"
        if (-not $applied) {
            Set-RdpLaunchStatus -Message "RDP launch stopped because profile '$($profile.Name)' could not be applied." -Type Error
            return
        }

        $script:RdpRestoreSnapshot = $script:LastNetworkSnapshot
        if ($null -eq $script:RdpRestoreSnapshot) {
            throw "No rollback snapshot was captured for the RDP profile apply."
        }

        $script:RdpLaunchTarget = $plan.DisplayTarget
        $script:RdpProcess = Start-Process -FilePath $plan.FilePath -ArgumentList $plan.ArgumentList -PassThru
        Start-RdpMonitor
        Update-RdpProfileControls
        Write-OperationLog -Action "RDP profile launch" -Result "Succeeded" -Detail "Target=$($plan.DisplayTarget); Profile=$($profile.Name); Adapter=$($adapter.Name); ProcessId=$($script:RdpProcess.Id)"
        Set-RdpLaunchStatus -Message "Launched RDP to $($plan.DisplayTarget) with profile '$($profile.Name)'. Network state will revert when RDP exits." -Type Success
    } catch {
        $message = $_.Exception.Message
        if ($script:RdpRestoreSnapshot) {
            $restoreResult = Restore-NetworkSnapshot -Snapshot $script:RdpRestoreSnapshot
            $script:RdpRestoreSnapshot = $null
            Update-RdpProfileControls
            $message = "$message Previous network restore: $($restoreResult.Message)"
        }
        $script:RdpProcess = $null
        $script:RdpLaunchTarget = ""
        Stop-RdpMonitor
        Write-OperationLog -Action "RDP profile launch" -Result "Failed" -Detail $message
        Set-RdpLaunchStatus -Message "RDP launch failed: $message" -Type Error
    }
}

function ConvertTo-AppRoutingSafeRuleText {
    param(
        $Value,
        [int]$MaxLength = 96
    )

    if ($MaxLength -lt 8) { $MaxLength = 8 }
    $text = if ($null -eq $Value) { "" } else { ([string]$Value).Trim() }
    if ([string]::IsNullOrWhiteSpace($text)) { return "App interface guard" }

    $text = [regex]::Replace($text, '[\x00-\x1F\x7F]', ' ')
    $text = [regex]::Replace($text, '\s+', ' ').Trim()
    if ($text.Length -le $MaxLength) { return $text }

    return ($text.Substring(0, $MaxLength - 3) + "...")
}

function Get-AppRoutingFirewallRuleName {
    param(
        [string]$ProgramPath,
        [string]$InterfaceAlias
    )

    $seed = "$ProgramPath|$InterfaceAlias"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($seed)
        $hash = ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace "-", "").Substring(0, 16).ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }

    $safeAlias = ([string]$InterfaceAlias -replace '[^A-Za-z0-9_-]', '_')
    if ($safeAlias.Length -gt 28) { $safeAlias = $safeAlias.Substring(0, 28) }
    return "NetForge-AppRoute-$hash-$safeAlias"
}

function Get-AppRoutingPolicyPlan {
    param(
        [string]$ProgramPath,
        [string]$InterfaceAlias,
        [string]$RuleName = "",
        [object[]]$Adapters = @()
    )

    $messages = New-Object System.Collections.Generic.List[string]
    $resolvedProgram = ""
    $programText = ([string]$ProgramPath).Trim()
    if ([string]::IsNullOrWhiteSpace($programText)) {
        $messages.Add("Program path is required.")
    } else {
        try {
            $expanded = [Environment]::ExpandEnvironmentVariables($programText)
            if (-not [System.IO.Path]::IsPathRooted($expanded)) {
                $messages.Add("Program path must be a rooted path to an executable.")
            } else {
                $resolvedProgram = [System.IO.Path]::GetFullPath($expanded)
                if (-not (Test-Path -LiteralPath $resolvedProgram -PathType Leaf)) {
                    $messages.Add("Program path was not found.")
                } elseif ([System.IO.Path]::GetExtension($resolvedProgram) -ine ".exe") {
                    $messages.Add("Program path must point to an .exe file.")
                }
            }
        } catch {
            $messages.Add("Program path is not valid: $($_.Exception.Message)")
        }
    }

    $interfaceText = ([string]$InterfaceAlias).Trim()
    if ([string]::IsNullOrWhiteSpace($interfaceText)) {
        $messages.Add("Allowed interface is required.")
    }

    $adapterList = @($Adapters | Where-Object { $_ -and $_.PSObject.Properties["Name"] })
    if ($adapterList.Count -eq 0) {
        try {
            $adapterList = @(Get-CachedNetAdapterList)
        } catch {
            $messages.Add("Could not enumerate network adapters: $($_.Exception.Message)")
        }
    }

    $matchedAdapter = $null
    if (-not [string]::IsNullOrWhiteSpace($interfaceText) -and $adapterList.Count -gt 0) {
        $matchedAdapter = @($adapterList | Where-Object { [string]$_.Name -ieq $interfaceText } | Select-Object -First 1)
        if ($matchedAdapter.Count -gt 0) {
            $matchedAdapter = $matchedAdapter[0]
            $interfaceText = [string]$matchedAdapter.Name
        } else {
            $messages.Add("Allowed interface '$interfaceText' was not found.")
        }
    }

    $blockedAliases = @()
    if ($matchedAdapter) {
        $blockedAliases = @(
            $adapterList |
                Where-Object { $_.Name -and ([string]$_.Name -ine $interfaceText) } |
                ForEach-Object { [string]$_.Name } |
                Select-Object -Unique
        )
    }

    $programLeaf = if ([string]::IsNullOrWhiteSpace($resolvedProgram)) { "app" } else { [System.IO.Path]::GetFileNameWithoutExtension($resolvedProgram) }
    $displayName = if ([string]::IsNullOrWhiteSpace($RuleName)) {
        "$programLeaf via $interfaceText"
    } else {
        [string]$RuleName
    }
    $displayName = ConvertTo-AppRoutingSafeRuleText -Value $displayName -MaxLength 96

    return [pscustomobject]@{
        IsValid = ($messages.Count -eq 0)
        Message = ($messages -join " ")
        ProgramPath = $resolvedProgram
        InterfaceAlias = $interfaceText
        RuleName = $displayName
        RuleGroup = $script:AppRoutingRuleGroup
        BlockedAliases = @($blockedAliases)
    }
}

function New-AppRoutingPolicyRecord {
    param(
        $Plan,
        $ExistingPolicy = $null,
        [datetime]$Now = (Get-Date)
    )

    $createdAt = $Now.ToString("o")
    if ($ExistingPolicy -and $ExistingPolicy.PSObject.Properties["CreatedAt"] -and -not [string]::IsNullOrWhiteSpace([string]$ExistingPolicy.CreatedAt)) {
        $createdAt = [string]$ExistingPolicy.CreatedAt
    }

    return [pscustomobject]@{
        SchemaVersion = 1
        ProgramPath = [string]$Plan.ProgramPath
        InterfaceAlias = [string]$Plan.InterfaceAlias
        CreatedAt = $createdAt
        UpdatedAt = $Now.ToString("o")
    }
}

function Get-AppRoutingPolicies {
    param([switch]$ForSave)

    $settings = Get-AppSettings -ForSave:$ForSave
    $policies = @()
    if ($null -eq $settings -or -not $settings.Contains($script:AppRoutingPolicySettingName)) {
        return @($policies)
    }

    foreach ($policy in @($settings[$script:AppRoutingPolicySettingName])) {
        if ($null -eq $policy) { continue }
        $programPath = if ($policy.PSObject.Properties["ProgramPath"]) { ([string]$policy.ProgramPath).Trim() } else { "" }
        $interfaceAlias = if ($policy.PSObject.Properties["InterfaceAlias"]) { ([string]$policy.InterfaceAlias).Trim() } else { "" }
        if ([string]::IsNullOrWhiteSpace($programPath) -or [string]::IsNullOrWhiteSpace($interfaceAlias)) { continue }

        $policies += [pscustomobject]@{
            SchemaVersion = if ($policy.PSObject.Properties["SchemaVersion"]) { [int]$policy.SchemaVersion } else { 1 }
            ProgramPath = $programPath
            InterfaceAlias = $interfaceAlias
            CreatedAt = if ($policy.PSObject.Properties["CreatedAt"]) { [string]$policy.CreatedAt } else { "" }
            UpdatedAt = if ($policy.PSObject.Properties["UpdatedAt"]) { [string]$policy.UpdatedAt } else { "" }
        }
    }

    return @($policies)
}

function Save-AppRoutingPolicies {
    param([object[]]$Policies)

    $records = @($Policies | Where-Object { $_ -and $_.ProgramPath -and $_.InterfaceAlias })
    Save-AppSetting -Name $script:AppRoutingPolicySettingName -Value @($records)
}

function Save-AppRoutingPolicyRecord {
    param($Plan)

    $policies = @(Get-AppRoutingPolicies -ForSave)
    $existing = @($policies | Where-Object { [string]$_.ProgramPath -ieq [string]$Plan.ProgramPath } | Select-Object -First 1)
    $remaining = @($policies | Where-Object { [string]$_.ProgramPath -ine [string]$Plan.ProgramPath })
    $existingPolicy = if ($existing.Count -gt 0) { $existing[0] } else { $null }
    $remaining += New-AppRoutingPolicyRecord -Plan $Plan -ExistingPolicy $existingPolicy
    Save-AppRoutingPolicies -Policies $remaining
}

function Remove-AppRoutingStoredPolicy {
    param([string]$ProgramPath)

    $programText = ([string]$ProgramPath).Trim()
    if ([string]::IsNullOrWhiteSpace($programText)) { return 0 }

    try {
        $programText = [System.IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($programText))
    } catch {
        $programText = ([string]$ProgramPath).Trim()
    }

    $policies = @(Get-AppRoutingPolicies -ForSave)
    $remaining = @($policies | Where-Object { [string]$_.ProgramPath -ine $programText })
    $removed = $policies.Count - $remaining.Count
    if ($removed -gt 0) {
        Save-AppRoutingPolicies -Policies $remaining
    }

    return $removed
}

function Get-AppRoutingRuleSpec {
    param(
        $Plan,
        [string]$BlockedAlias
    )

    $ruleName = Get-AppRoutingFirewallRuleName -ProgramPath $Plan.ProgramPath -InterfaceAlias $BlockedAlias
    $displayName = "$($Plan.RuleName) - block $BlockedAlias"
    $description = "NetForge app interface guard: allows $($Plan.ProgramPath) only on $($Plan.InterfaceAlias) by blocking outbound traffic on $BlockedAlias."

    return [pscustomobject]@{
        RuleName = $ruleName
        DisplayName = $displayName
        RuleGroup = $script:AppRoutingRuleGroup
        Description = $description
        ProgramPath = [string]$Plan.ProgramPath
        AllowedInterfaceAlias = [string]$Plan.InterfaceAlias
        InterfaceAlias = [string]$BlockedAlias
    }
}

function Test-AppRoutingFirewallRuleMatchesSpec {
    param(
        $Rule,
        $Spec
    )

    if ($null -eq $Rule -or $null -eq $Spec) { return $false }
    if ([string]$Rule.RuleName -ine [string]$Spec.RuleName) { return $false }
    if ([string]$Rule.Program -ine [string]$Spec.ProgramPath) { return $false }
    if ([string]$Rule.InterfaceAlias -ine [string]$Spec.InterfaceAlias) { return $false }
    if ($Rule.PSObject.Properties["Action"] -and -not [string]::IsNullOrWhiteSpace([string]$Rule.Action) -and [string]$Rule.Action -ine "Block") { return $false }
    if ($Rule.PSObject.Properties["Direction"] -and -not [string]::IsNullOrWhiteSpace([string]$Rule.Direction) -and [string]$Rule.Direction -ine "Outbound") { return $false }
    if ($Rule.PSObject.Properties["Enabled"] -and -not [string]::IsNullOrWhiteSpace([string]$Rule.Enabled) -and [string]$Rule.Enabled -notmatch '^(True|Enabled)$') { return $false }

    return $true
}

function Get-AppRoutingPolicyRepairPlan {
    param(
        [object[]]$Policies,
        [object[]]$ExistingRules = @(),
        [object[]]$Adapters = @()
    )

    $rulesToCreate = @()
    $rulesToRemove = @()
    $desiredRules = @()
    $skippedPolicies = @()
    $existingRuleList = @($ExistingRules | Where-Object { $_ })

    foreach ($policy in @($Policies | Where-Object { $_ })) {
        $programPath = if ($policy.PSObject.Properties["ProgramPath"]) { [string]$policy.ProgramPath } else { "" }
        $interfaceAlias = if ($policy.PSObject.Properties["InterfaceAlias"]) { [string]$policy.InterfaceAlias } else { "" }
        $plan = Get-AppRoutingPolicyPlan -ProgramPath $programPath -InterfaceAlias $interfaceAlias -Adapters $Adapters
        if (-not $plan.IsValid) {
            $skippedPolicies += [pscustomobject]@{
                ProgramPath = $programPath
                InterfaceAlias = $interfaceAlias
                Message = $plan.Message
            }
            continue
        }

        $ownedRules = @($existingRuleList | Where-Object { [string]$_.Program -ieq [string]$plan.ProgramPath })
        $policyDesiredRules = @()
        foreach ($blockedAlias in @($plan.BlockedAliases)) {
            $policyDesiredRules += Get-AppRoutingRuleSpec -Plan $plan -BlockedAlias $blockedAlias
        }
        $desiredRules += $policyDesiredRules

        foreach ($rule in $ownedRules) {
            $matchingSpec = @($policyDesiredRules | Where-Object { [string]$_.RuleName -ieq [string]$rule.RuleName } | Select-Object -First 1)
            if ($matchingSpec.Count -eq 0 -or -not (Test-AppRoutingFirewallRuleMatchesSpec -Rule $rule -Spec $matchingSpec[0])) {
                $rulesToRemove += $rule
            }
        }

        foreach ($spec in $policyDesiredRules) {
            $matchingRule = @($ownedRules | Where-Object { [string]$_.RuleName -ieq [string]$spec.RuleName } | Select-Object -First 1)
            if ($matchingRule.Count -eq 0 -or -not (Test-AppRoutingFirewallRuleMatchesSpec -Rule $matchingRule[0] -Spec $spec)) {
                $rulesToCreate += $spec
            }
        }
    }

    return [pscustomobject]@{
        PoliciesEvaluated = @($Policies).Count
        DesiredRules = @($desiredRules)
        RulesToCreate = @($rulesToCreate)
        RulesToRemove = @($rulesToRemove | Sort-Object RuleName -Unique)
        SkippedPolicies = @($skippedPolicies)
        HasChanges = (($rulesToCreate.Count + $rulesToRemove.Count) -gt 0)
    }
}

function Get-AppRoutingFirewallRules {
    $results = @()
    try {
        $rules = @(Get-NetFirewallRule -Group $script:AppRoutingRuleGroup -ErrorAction SilentlyContinue | Sort-Object DisplayName)
        foreach ($rule in $rules) {
            $appFilter = $rule | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue | Select-Object -First 1
            $interfaceFilter = $rule | Get-NetFirewallInterfaceFilter -ErrorAction SilentlyContinue | Select-Object -First 1
            $results += [pscustomobject]@{
                RuleName = [string]$rule.Name
                DisplayName = [string]$rule.DisplayName
                Program = if ($appFilter) { [string]$appFilter.Program } else { "" }
                InterfaceAlias = if ($interfaceFilter -and $interfaceFilter.InterfaceAlias) { (@($interfaceFilter.InterfaceAlias) -join ", ") } else { "" }
                Enabled = [string]$rule.Enabled
                Action = [string]$rule.Action
                Direction = [string]$rule.Direction
            }
        }
    } catch {
        Write-OperationLog -Action "App interface guard" -Result "RefreshFailed" -Detail $_.Exception.Message
    }

    return @($results)
}

function Invoke-AppRoutingPolicyRepair {
    param([string]$Trigger = "Manual")

    $policies = @(Get-AppRoutingPolicies)
    if ($policies.Count -eq 0) {
        return [pscustomobject]@{
            Succeeded = $true
            RulesCreated = 0
            RulesRemoved = 0
            SkippedPolicies = @()
            Message = "No persisted app interface guard policies."
        }
    }

    try {
        $existingRules = @(Get-AppRoutingFirewallRules)
        $repairPlan = Get-AppRoutingPolicyRepairPlan -Policies $policies -ExistingRules $existingRules
        $removed = 0
        $created = 0

        foreach ($rule in @($repairPlan.RulesToRemove)) {
            Remove-NetFirewallRule -Name $rule.RuleName -Confirm:$false -ErrorAction Stop
            $removed++
            Write-OperationLog -Action "App interface guard repair" -Result "RemovedStale" -Detail "Trigger=$Trigger; Program=$($rule.Program); Blocked=$($rule.InterfaceAlias); Rule=$($rule.RuleName)"
        }

        foreach ($spec in @($repairPlan.RulesToCreate)) {
            New-NetFirewallRule -Name $spec.RuleName -DisplayName $spec.DisplayName -Group $spec.RuleGroup -Description $spec.Description -Enabled True -Profile Any -Direction Outbound -Action Block -Program $spec.ProgramPath -InterfaceAlias $spec.InterfaceAlias -ErrorAction Stop | Out-Null
            $created++
            Write-OperationLog -Action "App interface guard repair" -Result "CreatedMissing" -Detail "Trigger=$Trigger; Program=$($spec.ProgramPath); Allowed=$($spec.AllowedInterfaceAlias); Blocked=$($spec.InterfaceAlias); Rule=$($spec.RuleName)"
        }

        foreach ($skipped in @($repairPlan.SkippedPolicies)) {
            Write-OperationLog -Action "App interface guard repair" -Result "SkippedPolicy" -Detail "Trigger=$Trigger; Program=$($skipped.ProgramPath); Allowed=$($skipped.InterfaceAlias); $($skipped.Message)"
        }

        if ($created -gt 0 -or $removed -gt 0 -or @($repairPlan.SkippedPolicies).Count -gt 0) {
            Refresh-AppRoutingRuleList
        }

        $message = "App interface guards reconciled: created $created, removed $removed"
        if (@($repairPlan.SkippedPolicies).Count -gt 0) {
            $message += ", skipped $(@($repairPlan.SkippedPolicies).Count)"
        }
        Write-OperationLog -Action "App interface guard repair" -Result "Completed" -Detail "Trigger=$Trigger; $message"

        return [pscustomobject]@{
            Succeeded = $true
            RulesCreated = $created
            RulesRemoved = $removed
            SkippedPolicies = @($repairPlan.SkippedPolicies)
            Message = $message
        }
    } catch {
        $message = "App interface guard repair failed: $($_.Exception.Message)"
        Write-OperationLog -Action "App interface guard repair" -Result "Failed" -Detail "Trigger=$Trigger; $message"
        Set-AppRoutingStatus -Message $message -Type Error
        return [pscustomobject]@{
            Succeeded = $false
            RulesCreated = 0
            RulesRemoved = 0
            SkippedPolicies = @()
            Message = $message
        }
    }
}

function Set-AppRoutingStatus {
    param(
        [string]$Message,
        [string]$Type = "Info"
    )

    if ($script:txtAppRoutingStatus) {
        $script:txtAppRoutingStatus.Text = $Message
    }
    if ($Type -ne "Info") {
        Update-Status $Message -Type $Type
    }
}

function Refresh-AppRoutingInterfaceList {
    if (-not $script:cmbAppRoutingInterface) { return }

    # The list's Tag keeps the last choice, so an adapter that is gone can be chosen again when it returns.
    if ($script:cmbAppRoutingInterface.SelectedItem -and $script:cmbAppRoutingInterface.SelectedItem.Tag) {
        $script:cmbAppRoutingInterface.Tag = [string]$script:cmbAppRoutingInterface.SelectedItem.Tag
    }
    $selectedAlias = [string]$script:cmbAppRoutingInterface.Tag
    $firstFill = -not $selectedAlias
    if ($firstFill) { $selectedAlias = [string](Get-SelectedAdapter).Name }

    $script:cmbAppRoutingInterface.Items.Clear()
    try {
        foreach ($adapter in @(Get-CachedNetAdapterList)) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = "$($adapter.Name) ($($adapter.Status))"
            $item.Tag = [string]$adapter.Name
            [void]$script:cmbAppRoutingInterface.Items.Add($item)
            if (-not [string]::IsNullOrWhiteSpace($selectedAlias) -and [string]$adapter.Name -ieq $selectedAlias) {
                $script:cmbAppRoutingInterface.SelectedItem = $item
            }
        }
        if ($firstFill -and -not $script:cmbAppRoutingInterface.SelectedItem -and $script:cmbAppRoutingInterface.Items.Count -gt 0) {
            $script:cmbAppRoutingInterface.SelectedIndex = 0
        }
    } catch {
        Set-AppRoutingStatus -Message "Could not enumerate adapters for app interface guard: $($_.Exception.Message)" -Type Warning
    }
}

function Refresh-AppRoutingRuleList {
    if ($script:lstAppRoutingRules) {
        $script:lstAppRoutingRules.Items.Clear()
    }

    $rules = @(Get-AppRoutingFirewallRules)
    if ($script:lstAppRoutingRules) {
        foreach ($rule in $rules) {
            $item = New-Object System.Windows.Controls.ListBoxItem
            $programLeaf = if ($rule.Program) { [System.IO.Path]::GetFileName($rule.Program) } else { "Any program" }
            $item.Content = "$programLeaf blocked on $($rule.InterfaceAlias)"
            $item.Tag = $rule
            [void]$script:lstAppRoutingRules.Items.Add($item)
        }
    }

    if ($rules.Count -eq 0) {
        Set-AppRoutingStatus -Message "No NetForge app interface guards are installed."
    } else {
        Set-AppRoutingStatus -Message "$($rules.Count) NetForge app interface guard rule(s) installed."
    }
}

function Initialize-AppRoutingControls {
    Refresh-AppRoutingInterfaceList
    [void](Invoke-AppRoutingPolicyRepair -Trigger "Startup")
    Refresh-AppRoutingRuleList
}

function Get-SelectedAppRoutingInterfaceAlias {
    if ($script:cmbAppRoutingInterface -and $script:cmbAppRoutingInterface.SelectedItem -and $script:cmbAppRoutingInterface.SelectedItem.Tag) {
        return [string]$script:cmbAppRoutingInterface.SelectedItem.Tag
    }
    return ""
}

function Browse-AppRoutingProgram {
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = "Executable Files (*.exe)|*.exe|All Files (*.*)|*.*"
    $dialog.Title = "Select application executable"
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:txtAppRoutingProgram.Text = $dialog.FileName
    }
}

function Remove-AppRoutingPolicyByProgram {
    param([string]$ProgramPath)

    $resolvedProgram = ""
    if (-not [string]::IsNullOrWhiteSpace($ProgramPath)) {
        try {
            $resolvedProgram = [System.IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables(([string]$ProgramPath).Trim()))
        } catch {
            $resolvedProgram = ([string]$ProgramPath).Trim()
        }
    }

    $removed = 0
    foreach ($rule in @(Get-AppRoutingFirewallRules | Where-Object { [string]$_.Program -ieq $resolvedProgram })) {
        Remove-NetFirewallRule -Name $rule.RuleName -Confirm:$false -ErrorAction Stop
        $removed++
    }

    return $removed
}

function Apply-AppRoutingPolicy {
    $programPath = if ($script:txtAppRoutingProgram) { [string]$script:txtAppRoutingProgram.Text } else { "" }
    $interfaceAlias = Get-SelectedAppRoutingInterfaceAlias
    $plan = Get-AppRoutingPolicyPlan -ProgramPath $programPath -InterfaceAlias $interfaceAlias
    if (-not $plan.IsValid) {
        Set-AppRoutingStatus -Message $plan.Message -Type Error
        return
    }

    try {
        Save-AppRoutingPolicyRecord -Plan $plan
        $repair = Invoke-AppRoutingPolicyRepair -Trigger "ManualApply"
        if (-not $repair.Succeeded) {
            return
        }
        Refresh-AppRoutingRuleList
        $created = [int]$repair.RulesCreated
        $removed = [int]$repair.RulesRemoved
        $message = "App interface guard applied for $([System.IO.Path]::GetFileName($plan.ProgramPath)): allowed on $($plan.InterfaceAlias), repaired $created missing and $removed stale firewall rule(s)."
        if ($plan.BlockedAliases.Count -eq 0) {
            $message = "App interface guard saved no firewall rules because no other current adapters were found."
        }
        Write-OperationLog -Action "App interface guard" -Result "Applied" -Detail "Program=$($plan.ProgramPath); Allowed=$($plan.InterfaceAlias); Created=$created; Removed=$removed; Persisted=True"
        Set-AppRoutingStatus -Message $message -Type Success
    } catch {
        $message = "App interface guard failed: $($_.Exception.Message)"
        Write-OperationLog -Action "App interface guard" -Result "Failed" -Detail $message
        Set-AppRoutingStatus -Message $message -Type Error
    }
}

function Remove-SelectedAppRoutingPolicy {
    $programPath = ""
    if ($script:lstAppRoutingRules -and $script:lstAppRoutingRules.SelectedItem -and $script:lstAppRoutingRules.SelectedItem.Tag) {
        $programPath = [string]$script:lstAppRoutingRules.SelectedItem.Tag.Program
    } elseif ($script:txtAppRoutingProgram) {
        $programPath = [string]$script:txtAppRoutingProgram.Text
    }

    if ([string]::IsNullOrWhiteSpace($programPath)) {
        Set-AppRoutingStatus -Message "Select an app interface guard rule or enter a program path to remove." -Type Warning
        return
    }

    $confirm = Show-MessageBox -Message "Remove app interface guard rules for $([System.IO.Path]::GetFileName($programPath))?" -Title "Confirm Guard Removal" -Buttons YesNo -Icon Question
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    try {
        $storedRemoved = Remove-AppRoutingStoredPolicy -ProgramPath $programPath
        $removed = Remove-AppRoutingPolicyByProgram -ProgramPath $programPath
        Refresh-AppRoutingRuleList
        Write-OperationLog -Action "App interface guard" -Result "Removed" -Detail "Program=$programPath; Removed=$removed; StoredPoliciesRemoved=$storedRemoved"
        Set-AppRoutingStatus -Message "Removed $removed app interface guard rule(s) and $storedRemoved stored policy record(s) for $([System.IO.Path]::GetFileName($programPath))." -Type Success
    } catch {
        $message = "App interface guard removal failed: $($_.Exception.Message)"
        Write-OperationLog -Action "App interface guard" -Result "RemoveFailed" -Detail $message
        Set-AppRoutingStatus -Message $message -Type Error
    }
}

function Invoke-TrayCommand {
    param(
        [string]$Command,
        [hashtable]$Arguments = @{}
    )

    try {
        & $Command @Arguments
    } catch {
        $message = $_.Exception.Message
        Write-OperationLog -Action "System tray action" -Result "Failed" -Detail $message
        Update-Status "System tray action failed: $message" -Type Error
        Show-TrayBalloon -Title "NetForge action failed" -Message $message -Icon Error
    }
}

function New-TrayMenuItem {
    param(
        [string]$Text,
        [string]$Command = "",
        [hashtable]$Arguments = @{},
        [bool]$Enabled = $true
    )

    $item = New-Object System.Windows.Forms.ToolStripMenuItem
    $item.Text = $Text
    $item.Enabled = $Enabled

    if ($Command) {
        $item.Tag = @{ Command = $Command; Arguments = $Arguments }
        $item.Add_Click({
            param($source, $eventInfo)
            $clicked = $source.Tag
            Invoke-TrayCommand -Command $clicked.Command -Arguments $clicked.Arguments
        })
    }

    return $item
}

function Show-TrayBalloon {
    param(
        [string]$Title,
        [string]$Message,
        [System.Windows.Forms.ToolTipIcon]$Icon = [System.Windows.Forms.ToolTipIcon]::Info
    )

    if ($null -eq $script:TrayIcon) { return }

    try {
        $script:TrayIcon.BalloonTipTitle = $Title
        $script:TrayIcon.BalloonTipText = $Message
        $script:TrayIcon.BalloonTipIcon = $Icon
        $script:TrayIcon.ShowBalloonTip(4000)
    } catch {
        Write-OperationLog -Action "System tray balloon" -Result "Failed" -Detail $_.Exception.Message
    }
}

function Show-MainWindowFromTray {
    # Show() first: a hidden window's state change is lost and it comes back minimized.
    $window.Show()
    if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
        $window.WindowState = [System.Windows.WindowState]::Normal
    }
    [void]$window.Activate()
    Update-Status "NetForge restored from system tray" -Type Info
}

function Close-MainWindow {
    $window.Close()
}

function Set-MainWindowTrayHidden {
    if ($null -eq $script:TrayIcon) { return }

    $window.Hide()
    Update-Status "NetForge hidden to system tray" -Type Info
    Show-TrayBalloon -Title "NetForge" -Message "NetForge is running in the system tray. Double-click the icon to reopen it." -Icon Info
}

function Get-TrayApplyAdapter {
    $selected = Get-SelectedAdapter
    if ($null -ne $selected) { return $selected }

    $adapters = @(Get-NetworkAdapters)
    $active = $adapters | Where-Object { $_.Status -eq "Up" } | Select-Object -First 1
    if ($null -ne $active) { return $active }

    return ($adapters | Select-Object -First 1)
}

function Invoke-TrayDnsPreset {
    param(
        [string]$PresetName,
        [object]$PresetData
    )

    $adapter = Get-TrayApplyAdapter
    if ($null -eq $adapter) {
        Update-Status "Tray DNS apply skipped: no adapter available" -Type Warning
        Show-TrayBalloon -Title "NetForge DNS" -Message "No network adapter is available." -Icon Warning
        return
    }

    $includeIPv6 = $false
    if ($script:chkIPv6Dns -and $script:chkIPv6Dns.IsChecked) {
        $includeIPv6 = $true
    }

    $target = Get-DnsPresetApplyTarget -PresetName $PresetName -PresetData $PresetData -IncludeIPv6 $includeIPv6 -AccountId (Get-NextDnsConfigIdText)
    if (-not $target.IsValid) {
        Update-Status $target.Message -Type Error
        Show-TrayBalloon -Title "NetForge DNS" -Message $target.Message -Icon Error
        return
    }

    Update-Status "Applying tray DNS preset '$PresetName'..."
    $success = Invoke-NetworkMutation -Adapter $adapter -ActionName "Tray DNS preset '$PresetName'" -Quiet -ScriptBlock {
        Invoke-AdapterDNSTarget -Adapter $adapter -Target $target
    }

    if ($success) {
        Update-AdapterDetails
        $message = "$($target.StatusMessage) to $($adapter.Name)"
        Update-Status $message -Type Success
        Show-TrayBalloon -Title "NetForge DNS applied" -Message $message -Icon Info
    } else {
        Show-TrayBalloon -Title "NetForge DNS failed" -Message "Could not apply '$PresetName' to $($adapter.Name). Previous state was restored when possible." -Icon Error
    }
}

function Invoke-TrayProfile {
    param([pscustomobject]$ProfileData)

    $adapter = Get-TrayApplyAdapter
    if ($null -eq $adapter) {
        Update-Status "Tray profile apply skipped: no adapter available" -Type Warning
        Show-TrayBalloon -Title "NetForge profile" -Message "No network adapter is available." -Icon Warning
        return
    }

    if ($null -eq $ProfileData) {
        Update-Status "Tray profile apply skipped: no profile selected" -Type Warning
        Show-TrayBalloon -Title "NetForge profile" -Message "No profile data is available." -Icon Warning
        return
    }

    $applied = Invoke-ApplyProfileObject -ProfileData $ProfileData -Adapter $adapter -Source "Tray"
    if ($applied) {
        Show-TrayBalloon -Title "NetForge profile applied" -Message "$($adapter.Name): $($script:txtStatusBar.Text)" -Icon Info
    } else {
        Show-TrayBalloon -Title "NetForge profile failed" -Message "Could not apply profile '$($ProfileData.Name)' to $($adapter.Name)." -Icon Error
    }
}

function Update-TrayMenu {
    if ($null -eq $script:TrayIcon) { return }

    $oldMenu = $script:TrayContextMenu
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false

    [void]$menu.Items.Add((New-TrayMenuItem -Text "Open NetForge" -Command 'Show-MainWindowFromTray'))
    [void]$menu.Items.Add((New-TrayMenuItem -Text "Hide Window" -Command 'Set-MainWindowTrayHidden'))
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $dnsRoot = New-TrayMenuItem -Text "Quick DNS"
    $dnsEntries = @($script:DnsPresets.GetEnumerator() | Sort-Object @{ Expression = { if ($_.Value.Category) { [string]$_.Value.Category } else { "Other" } } }, @{ Expression = { [string]$_.Key } })
    if ($dnsEntries.Count -eq 0) {
        [void]$dnsRoot.DropDownItems.Add((New-TrayMenuItem -Text "No DNS presets available" -Enabled $false))
    } else {
        $categoryMenus = [ordered]@{}
        foreach ($entry in $dnsEntries) {
            $category = if ($entry.Value.Category) { [string]$entry.Value.Category } else { "Other" }
            if (-not $categoryMenus.Contains($category)) {
                $categoryItem = New-TrayMenuItem -Text $category
                $categoryMenus[$category] = $categoryItem
                [void]$dnsRoot.DropDownItems.Add($categoryItem)
            }

            $presetName = [string]$entry.Key
            [void]$categoryMenus[$category].DropDownItems.Add((New-TrayMenuItem -Text $presetName -Command 'Invoke-TrayDnsPreset' -Arguments @{ PresetName = $presetName; PresetData = $entry.Value }))
        }
    }
    [void]$menu.Items.Add($dnsRoot)

    $profileRoot = New-TrayMenuItem -Text "Profiles"
    $profiles = @(Get-Profiles | Sort-Object Name)
    if ($profiles.Count -eq 0) {
        [void]$profileRoot.DropDownItems.Add((New-TrayMenuItem -Text "No saved profiles" -Enabled $false))
    } else {
        foreach ($profile in $profiles) {
            [void]$profileRoot.DropDownItems.Add((New-TrayMenuItem -Text $profile.Name -Command 'Invoke-TrayProfile' -Arguments @{ ProfileData = $profile }))
        }
    }
    [void]$menu.Items.Add($profileRoot)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$menu.Items.Add((New-TrayMenuItem -Text "Refresh Menu" -Command 'Update-TrayMenu'))
    [void]$menu.Items.Add((New-TrayMenuItem -Text "Exit NetForge" -Command 'Close-MainWindow'))

    $script:TrayContextMenu = $menu
    $script:TrayIcon.ContextMenuStrip = $menu

    if ($oldMenu) {
        $oldMenu.Dispose()
    }
}

function Initialize-SystemTray {
    if ($script:TrayIcon) { return }

    $icon = [System.Drawing.SystemIcons]::Application
    $iconPath = Join-Path $script:ScriptRoot "icon.ico"
    if (Test-Path -LiteralPath $iconPath) {
        try {
            $icon = New-Object System.Drawing.Icon($iconPath)
        } catch {
            Write-OperationLog -Action "System tray icon" -Result "Fallback" -Detail $_.Exception.Message
        }
    }

    $script:TrayIcon = New-Object System.Windows.Forms.NotifyIcon
    $script:TrayIcon.Icon = $icon
    $script:TrayIcon.Text = "NetForge v$script:AppVersion"
    $script:TrayIcon.Visible = $true
    $script:TrayIcon.Add_DoubleClick({
        Invoke-TrayCommand -Command 'Show-MainWindowFromTray'
    })

    $window.Add_StateChanged({
        if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
            Set-MainWindowTrayHidden
        }
    })

    Update-TrayMenu
    Write-OperationLog -Action "System tray" -Result "Started" -Detail "Quick DNS/profile menu initialized"
}

function Remove-SystemTray {
    if ($script:TrayIcon) {
        try {
            $script:TrayIcon.Visible = $false
            $script:TrayIcon.Dispose()
        } catch {
            Write-OperationLog -Action "System tray" -Result "DisposeFailed" -Detail $_.Exception.Message
        }
        $script:TrayIcon = $null
    }

    if ($script:TrayContextMenu) {
        $script:TrayContextMenu.Dispose()
        $script:TrayContextMenu = $null
    }
}

