# ============================================================================
# PING / LATENCY MONITOR FUNCTIONS
# ============================================================================
function Complete-DiagPingTest {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:btnDiagPing.IsEnabled = $true
    $info = @($Result)[0]
    if ($ErrorMessage -or -not $info) {
        $script:txtPingLog.Text = "Error running ping test. $ErrorMessage"
        Update-Status "Ping test failed" -Type Error
        return
    }

    $allResults = $info.Results
    $lost = $info.Lost
    $successful = $allResults | Where-Object { $_ -ge 0 }

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Ping results for $($State.Target) (10 pings):") | Out-Null
    $sb.AppendLine("=" * 40) | Out-Null
    $seq = 0
    foreach ($r in $allResults) {
        $seq++
        if ($r -ge 0) {
            $sb.AppendLine("  Seq $seq : ${r}ms") | Out-Null
        } else {
            $sb.AppendLine("  Seq $seq : Request timed out") | Out-Null
        }
    }
    $script:txtPingLog.Text = $sb.ToString()

    $script:pnlPingStats.Visibility = "Visible"
    if ($successful -and @($successful).Count -gt 0) {
        $successArr = @($successful)
        $minVal = ($successArr | Measure-Object -Minimum).Minimum
        $maxVal = ($successArr | Measure-Object -Maximum).Maximum
        $avgVal = [math]::Round(($successArr | Measure-Object -Average).Average, 1)
        $script:txtPingMin.Text = $minVal.ToString()
        $script:txtPingAvg.Text = $avgVal.ToString()
        $script:txtPingMax.Text = $maxVal.ToString()
    } else {
        $script:txtPingMin.Text = "--"
        $script:txtPingAvg.Text = "--"
        $script:txtPingMax.Text = "--"
    }
    $lossPercent = [math]::Round(($lost / 10) * 100, 0)
    $script:txtPingLoss.Text = $lossPercent.ToString()
    Update-Status "Ping test complete"
}

function Invoke-DiagPingTest {
    $target = $script:txtDiagPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    $script:btnDiagPing.IsEnabled = $false
    $script:txtPingLog.Text = "Pinging $target with 10 requests...`n"
    $script:pnlPingStats.Visibility = "Collapsed"
    Update-Status "Running ping test to $target..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($t)
        $results = @()
        $lost = 0
        for ($i = 0; $i -lt 10; $i++) {
            try {
                $ping = New-Object System.Net.NetworkInformation.Ping
                $reply = $ping.Send($t, 3000)
                if ($reply.Status -eq 'Success') {
                    $results += $reply.RoundtripTime
                } else {
                    $lost++
                    $results += -1
                }
                $ping.Dispose()
            } catch {
                $lost++
                $results += -1
            }
        }
        return @{
            Results = $results
            Lost = $lost
        }
    }).AddArgument($target)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-DiagPingTest' -State @{ Target = $target } -IntervalMilliseconds 500
}

function Resolve-LatencyHistogramDuration {
    param(
        [string]$Value,
        [int]$DefaultSeconds = 30,
        [int]$MinSeconds = 5,
        [int]$MaxSeconds = 300
    )

    $seconds = 0
    if (-not [int]::TryParse(([string]$Value).Trim(), [ref]$seconds)) {
        return [pscustomobject]@{
            IsValid = $false
            Seconds = $DefaultSeconds
            Message = "Enter a duration between $MinSeconds and $MaxSeconds seconds."
        }
    }

    if ($seconds -lt $MinSeconds -or $seconds -gt $MaxSeconds) {
        return [pscustomobject]@{
            IsValid = $false
            Seconds = $DefaultSeconds
            Message = "Duration must be between $MinSeconds and $MaxSeconds seconds."
        }
    }

    return [pscustomobject]@{
        IsValid = $true
        Seconds = $seconds
        Message = ""
    }
}

function Get-LatencyPercentile {
    param(
        [int[]]$Values,
        [double]$Percentile
    )

    $items = @($Values | Where-Object { $_ -ge 0 } | Sort-Object)
    if ($items.Count -eq 0) { return $null }

    $rank = [int][Math]::Ceiling(($Percentile / 100) * $items.Count)
    $index = [Math]::Max(0, [Math]::Min(($items.Count - 1), ($rank - 1)))
    return [int]$items[$index]
}

function Get-LatencyHistogramBucketDefinitions {
    return @(
        [pscustomobject]@{ Label = "0-19 ms"; Min = 0; Max = 19 },
        [pscustomobject]@{ Label = "20-49 ms"; Min = 20; Max = 49 },
        [pscustomobject]@{ Label = "50-99 ms"; Min = 50; Max = 99 },
        [pscustomobject]@{ Label = "100-199 ms"; Min = 100; Max = 199 },
        [pscustomobject]@{ Label = "200-499 ms"; Min = 200; Max = 499 },
        [pscustomobject]@{ Label = "500+ ms"; Min = 500; Max = [int]::MaxValue }
    )
}

function New-LatencyHistogramBucket {
    param(
        [string]$Label,
        [int]$Count,
        [int]$Total
    )

    $percent = 0
    if ($Total -gt 0) {
        $percent = [math]::Round(($Count / $Total) * 100, 1)
    }

    $barLength = 0
    if ($Count -gt 0) {
        $barLength = [Math]::Max(1, [Math]::Min(24, [int][Math]::Round($percent / 4)))
    }

    return [pscustomobject]@{
        Label = $Label
        Count = $Count
        Percent = $percent
        Bar = ("#" * $barLength)
    }
}

function Get-LatencyHistogramSummary {
    param(
        [object[]]$Samples,
        [string]$Target = "",
        [int]$DurationSeconds = 0
    )

    $sampleList = @($Samples)
    $latencies = New-Object System.Collections.Generic.List[int]
    $lossCount = 0

    foreach ($sample in $sampleList) {
        $success = $false
        if ($sample -and $sample.PSObject.Properties["Success"]) {
            $success = [bool]$sample.Success
        }

        $latency = -1
        if ($sample -and $sample.PSObject.Properties["LatencyMs"]) {
            [void][int]::TryParse(([string]$sample.LatencyMs), [ref]$latency)
        }

        if ($success -and $latency -ge 0) {
            [void]$latencies.Add($latency)
        } else {
            $lossCount++
        }
    }

    $total = $sampleList.Count
    $successCount = $latencies.Count
    $lossPercent = 0
    if ($total -gt 0) {
        $lossPercent = [math]::Round(($lossCount / $total) * 100, 1)
    }

    $latencyValues = @($latencies.ToArray())
    $minMs = $null
    $avgMs = $null
    $maxMs = $null
    if ($successCount -gt 0) {
        $minMs = [int](($latencyValues | Measure-Object -Minimum).Minimum)
        $maxMs = [int](($latencyValues | Measure-Object -Maximum).Maximum)
        $avgMs = [math]::Round((($latencyValues | Measure-Object -Average).Average), 1)
    }

    $buckets = @()
    foreach ($definition in Get-LatencyHistogramBucketDefinitions) {
        $count = @($latencyValues | Where-Object { $_ -ge $definition.Min -and $_ -le $definition.Max }).Count
        $buckets += New-LatencyHistogramBucket -Label $definition.Label -Count $count -Total $total
    }
    $buckets += New-LatencyHistogramBucket -Label "Timeout/loss" -Count $lossCount -Total $total

    return [pscustomobject]@{
        Target = $Target
        DurationSeconds = $DurationSeconds
        SampleCount = $total
        SuccessCount = $successCount
        LossCount = $lossCount
        LossPercent = $lossPercent
        MinMs = $minMs
        AvgMs = $avgMs
        MaxMs = $maxMs
        P50Ms = Get-LatencyPercentile -Values $latencyValues -Percentile 50
        P95Ms = Get-LatencyPercentile -Values $latencyValues -Percentile 95
        Buckets = $buckets
    }
}

function Format-LatencyHistogramValue {
    param([object]$Value)

    if ($null -eq $Value) { return "--" }
    return "$Value ms"
}

function Format-LatencyHistogramReport {
    param([object]$Summary)

    if ($null -eq $Summary) {
        return "No latency histogram data available."
    }

    $target = if ([string]::IsNullOrWhiteSpace([string]$Summary.Target)) { "target" } else { [string]$Summary.Target }
    $duration = [int]$Summary.DurationSeconds
    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Latency histogram for $target over ${duration}s") | Out-Null
    $sb.AppendLine("=" * 56) | Out-Null
    $sb.AppendLine(("Samples: {0} | Replies: {1} | Loss: {2} ({3}%)" -f $Summary.SampleCount, $Summary.SuccessCount, $Summary.LossCount, $Summary.LossPercent)) | Out-Null
    $sb.AppendLine(("Min/Avg/Max: {0} / {1} / {2}" -f (Format-LatencyHistogramValue $Summary.MinMs), (Format-LatencyHistogramValue $Summary.AvgMs), (Format-LatencyHistogramValue $Summary.MaxMs))) | Out-Null
    $sb.AppendLine(("P50/P95: {0} / {1}" -f (Format-LatencyHistogramValue $Summary.P50Ms), (Format-LatencyHistogramValue $Summary.P95Ms))) | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("Bucket        Count   Percent  Distribution") | Out-Null
    $sb.AppendLine("------------  ------  -------  ------------------------") | Out-Null
    foreach ($bucket in @($Summary.Buckets)) {
        $sb.AppendLine(("{0,-12}  {1,6}  {2,6}%  {3}" -f $bucket.Label, $bucket.Count, $bucket.Percent, $bucket.Bar)) | Out-Null
    }

    return $sb.ToString()
}

function Complete-LatencyHistogram {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:LatencyHistogramRunning = $false
    $script:btnLatencyHistogram.IsEnabled = $true
    $script:btnLatencyHistogram.Content = Get-UiString -Key "button.latencyHistogram.idle" -DefaultValue "Latency Histogram"

    if ($ErrorMessage) {
        $script:txtPingLog.Text = "Error running latency histogram: $ErrorMessage"
        Write-OperationLog -Action "LatencyHistogram" -Result "Error" -Detail $ErrorMessage
        Update-Status "Latency histogram failed" -Type Error
        return
    }

    $summary = Get-LatencyHistogramSummary -Samples $Result -Target $State.Target -DurationSeconds $State.Seconds
    $script:txtPingLog.Text = Format-LatencyHistogramReport -Summary $summary
    $script:pnlPingStats.Visibility = "Visible"
    $script:txtPingMin.Text = if ($null -ne $summary.MinMs) { $summary.MinMs.ToString() } else { "--" }
    $script:txtPingAvg.Text = if ($null -ne $summary.AvgMs) { $summary.AvgMs.ToString() } else { "--" }
    $script:txtPingMax.Text = if ($null -ne $summary.MaxMs) { $summary.MaxMs.ToString() } else { "--" }
    $script:txtPingLoss.Text = $summary.LossPercent.ToString()
    $script:svPingLog.ScrollToEnd()
    Write-OperationLog -Action "LatencyHistogram" -Result "Complete" -Detail "Target=$($State.Target); Duration=$($State.Seconds); Samples=$($summary.SampleCount); Loss=$($summary.LossPercent)%"
    Update-Status "Latency histogram complete for $($State.Target)" -Type Success
}

function Invoke-LatencyHistogram {
    if ($script:LatencyHistogramRunning) { return }

    $target = $script:txtDiagPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }

    $duration = Resolve-LatencyHistogramDuration -Value $script:txtLatencyHistogramSeconds.Text
    if (-not $duration.IsValid) {
        Show-MessageBox -Message $duration.Message -Title "Invalid Duration" -Icon Warning
        Update-Status $duration.Message -Type Warning
        return
    }

    if ($script:ContinuousPingRunning) {
        Toggle-ContinuousPing
    }

    $script:LatencyHistogramRunning = $true
    $script:btnLatencyHistogram.IsEnabled = $false
    $script:btnLatencyHistogram.Content = Get-UiString -Key "button.latencyHistogram.running" -DefaultValue "Running..."
    $script:pnlPingStats.Visibility = "Collapsed"
    $script:txtPingLog.Inlines.Clear()
    $script:txtPingLog.Text = "Building latency histogram for $target over $($duration.Seconds) seconds..."
    Update-Status "Running latency histogram to $target for $($duration.Seconds) seconds..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param(
            [string]$Target,
            [int]$Seconds
        )

        $samples = @()
        for ($i = 1; $i -le $Seconds; $i++) {
            $ping = $null
            $started = Get-Date
            try {
                $ping = New-Object System.Net.NetworkInformation.Ping
                $reply = $ping.Send($Target, 1000)
                if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                    $samples += [pscustomobject]@{
                        Sequence = $i
                        Success = $true
                        LatencyMs = [int]$reply.RoundtripTime
                        Status = $reply.Status.ToString()
                    }
                } else {
                    $samples += [pscustomobject]@{
                        Sequence = $i
                        Success = $false
                        LatencyMs = -1
                        Status = $reply.Status.ToString()
                    }
                }
            } catch {
                $samples += [pscustomobject]@{
                    Sequence = $i
                    Success = $false
                    LatencyMs = -1
                    Status = $_.Exception.Message
                }
            } finally {
                if ($ping) { $ping.Dispose() }
            }

            $elapsed = [int]((Get-Date) - $started).TotalMilliseconds
            $remainingMs = 1000 - $elapsed
            if ($i -lt $Seconds -and $remainingMs -gt 0) {
                Start-Sleep -Milliseconds $remainingMs
            }
        }

        return $samples
    }).AddArgument($target).AddArgument($duration.Seconds)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-LatencyHistogram' -State @{ Target = $target; Seconds = $duration.Seconds } -IntervalMilliseconds 500
}

function Invoke-ContinuousPingProbe {
    if (-not $script:ContinuousPingTimer) { return }
    $session = $script:ContinuousPingTimer.Tag
    if ($session.Busy) { return }
    $session.Busy = $true

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($target)
        try {
            $ping = New-Object System.Net.NetworkInformation.Ping
            $reply = $ping.Send($target, 3000)
            $ping.Dispose()
            if ($reply.Status -eq 'Success') {
                return @{ Time = $reply.RoundtripTime; Status = "OK" }
            } else {
                return @{ Time = -1; Status = $reply.Status.ToString() }
            }
        } catch {
            return @{ Time = -1; Status = "Error" }
        }
    }).AddArgument($session.Target)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-ContinuousPingProbe' -State @{ Session = $session } -IntervalMilliseconds 200
}

function Complete-ContinuousPingProbe {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $session = $State.Session
    $session.Busy = $false
    if (-not $script:ContinuousPingTimer -or -not [object]::ReferenceEquals($script:ContinuousPingTimer.Tag, $session)) { return }

    $info = @($Result)[0]
    if (-not $info) { $info = @{ Time = -1; Status = "Error" } }
    $session.Count++
    $ts = Get-Date -Format "HH:mm:ss"

    $run = New-Object System.Windows.Documents.Run
    if ($info.Time -ge 0) {
        $ms = $info.Time
        $run.Text = "[$ts] #$($session.Count) Reply from $($session.Target) : ${ms}ms`n"
        $run.Foreground = $window.Resources["AccentGreenBrush"]
        if ($ms -gt 100) { $run.Foreground = $window.Resources["AccentRedBrush"] }
        elseif ($ms -gt 50) { $run.Foreground = $window.Resources["AccentOrangeBrush"] }
    } else {
        $run.Text = "[$ts] #$($session.Count) Request timed out ($($info.Status))`n"
        $run.Foreground = $window.Resources["AccentRedBrush"]
    }
    $script:txtPingLog.Inlines.Add($run)

    # Keep only last 100 lines
    while ($script:txtPingLog.Inlines.Count -gt 100) {
        [void]$script:txtPingLog.Inlines.Remove($script:txtPingLog.Inlines.FirstInline)
    }
    $script:svPingLog.ScrollToEnd()
}

function Toggle-ContinuousPing {
    if ($script:ContinuousPingRunning) {
        # Stop continuous ping
        $script:ContinuousPingRunning = $false
        $script:btnContinuousPing.Content = Get-UiString -Key "button.continuousPing.start" -DefaultValue "Start Continuous Ping"
        if ($script:ContinuousPingTimer) {
            $script:ContinuousPingTimer.Stop()
            $script:ContinuousPingTimer = $null
        }
        Update-Status "Continuous ping stopped"
        return
    }

    $target = $script:txtDiagPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    $script:ContinuousPingRunning = $true
    $script:btnContinuousPing.Content = Get-UiString -Key "button.continuousPing.stop" -DefaultValue "Stop Continuous Ping"
    $script:txtPingLog.Text = "Continuous ping to $target started...`n"
    $script:txtPingLog.Inlines.Clear()
    Update-Status "Continuous ping running to $target..."

    # Tag holds this run's state, so a reply that arrives after Stop or a restart is dropped.
    $script:ContinuousPingTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ContinuousPingTimer.Interval = [TimeSpan]::FromSeconds(2)
    $script:ContinuousPingTimer.Tag = @{ Target = $target; Count = 0; Busy = $false }
    $script:ContinuousPingTimer.Add_Tick({ Invoke-ContinuousPingProbe })
    $script:ContinuousPingTimer.Start()
}

