# ============================================================================
# NETWORK TOOLS FUNCTIONS
# ============================================================================
function Set-DiagOutput {
    param([string]$Text)

    # A tool that is still running compares this number, so its late result can't replace newer output.
    $script:DiagOutputRun++
    $script:DiagOutputFooter = ""
    $script:txtDiagOutput.Text = $Text
}

function Set-DiagResult {
    # For a tool's result: the same run number, and what was added below in the meantime stays.
    param([string]$Text)
    $script:txtDiagOutput.Text = "$Text$script:DiagOutputFooter"
}

function Get-WorkerFunctionScript {
    # A worker runspace starts without NetForge's functions; this copies the named ones in.
    param([string[]]$Name)

    $definitions = foreach ($functionName in $Name) {
        $body = (Get-Command -Name $functionName -CommandType Function -ErrorAction Stop).ScriptBlock.ToString()
        "function $functionName {`n$body`n}"
    }
    return ($definitions -join "`n`n")
}

function Start-CommandWork {
    # Runs a slow command in a worker so the window keeps responding, then reports through
    # Complete-CommandWork with the command's output and exit code.
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Command,
        [object[]]$ArgumentList = @(),
        [Parameter(Mandatory = $true)][hashtable]$State,
        [int]$TimeoutSeconds = 120
    )

    foreach ($button in @($State.Buttons)) { if ($null -ne $button) { $button.IsEnabled = $false } }
    if ($State.RunningText) {
        Set-DiagOutput $State.RunningText
        $State.Run = $script:DiagOutputRun
    }

    $ps = [PowerShell]::Create()
    if (-not [string]::IsNullOrWhiteSpace($script:WorkerPrelude)) {
        [void]$ps.AddScript($script:WorkerPrelude)
        [void]$ps.AddStatement()
    }
    [void]$ps.AddScript({
        param([string]$CommandText, [object[]]$Arguments)
        $global:LASTEXITCODE = 0
        $output = & ([scriptblock]::Create($CommandText)) @Arguments 2>&1 | Out-String
        [pscustomobject]@{ Output = $output; ExitCode = [int]$LASTEXITCODE }
    })
    [void]$ps.AddArgument($Command.ToString())
    [void]$ps.AddArgument([object[]]$ArgumentList)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-CommandWork' -TimeoutSeconds $TimeoutSeconds -State $State
}

function Complete-CommandWork {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    foreach ($button in @($State.Buttons)) { if ($null -ne $button) { $button.IsEnabled = $true } }

    $run = @($Result | Where-Object { $null -ne $_ -and $_.PSObject.Properties['ExitCode'] }) | Select-Object -Last 1
    $output = if ($run) { ([string]$run.Output).TrimEnd() } else { "" }
    $failure = $ErrorMessage
    if (-not $failure -and $State.CheckExitCode -and $run -and $run.ExitCode -ne 0) {
        # ipconfig and netsh say what went wrong on their last line and exit non-zero.
        $lastLine = @($output -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -Last 1
        $failure = if ($lastLine) { $lastLine.Trim() } else { "exit code $($run.ExitCode)" }
    }

    if ($null -ne $State.Run -and $State.Run -eq $script:DiagOutputRun) {
        $shown = if ($output) { $output } elseif ($failure) { $failure } else { "" }
        if ($shown) { Set-DiagResult $shown }
    }

    if ($failure) {
        Update-Status ($State.ErrorFormat -f $failure) -Type Error
        return
    }

    Update-Status $State.SuccessMessage -Type $(if ($State.SuccessType) { $State.SuccessType } else { "Info" })
    switch ([string]$State.Refresh) {
        "Adapter" { Update-AdapterDisplay }
        "AdapterList" { Refresh-AdapterList }
    }
}

function Invoke-FlushDns {
    Update-Status "Flushing DNS cache..."
    Start-CommandWork -Command { ipconfig /flushdns } -State @{
        Buttons = @($script:btnFlushDns)
        RunningText = "Flushing DNS cache...`n"
        CheckExitCode = $true
        SuccessMessage = "DNS cache flushed successfully"
        SuccessType = "Success"
        ErrorFormat = "Error flushing DNS: {0}"
    }
}

function Invoke-ReleaseIP {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    Update-Status "Releasing IP address..."
    Start-CommandWork -Command { param($adapterName) ipconfig /release $adapterName } -ArgumentList @([string]$adapter.Name) -State @{
        Buttons = @($script:btnReleaseIP, $script:btnRenewIP)
        RunningText = "Releasing IP address...`n"
        CheckExitCode = $true
        SuccessMessage = "IP released on $($adapter.Name)"
        SuccessType = "Success"
        ErrorFormat = "Error releasing IP: {0}"
        Refresh = "Adapter"
    }
}

function Invoke-RenewIP {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    Update-Status "Renewing IP address..."
    # Windows waits about a minute for a DHCP server that doesn't answer.
    Start-CommandWork -Command { param($adapterName) ipconfig /renew $adapterName } -ArgumentList @([string]$adapter.Name) -TimeoutSeconds 180 -State @{
        Buttons = @($script:btnReleaseIP, $script:btnRenewIP)
        RunningText = "Renewing IP address...`n"
        CheckExitCode = $true
        SuccessMessage = "IP renewed on $($adapter.Name)"
        SuccessType = "Success"
        ErrorFormat = "Error renewing IP: {0}"
        Refresh = "Adapter"
    }
}

function Invoke-ResetWinsock {
    $result = Show-MessageBox -Message "This will reset Winsock catalog. A restart may be required.`n`nContinue?" -Title "Confirm Winsock Reset" -Buttons YesNo -Icon Warning
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Resetting Winsock..."
    Start-CommandWork -Command { netsh winsock reset } -State @{
        Buttons = Get-ResetButtons
        RunningText = "Resetting Winsock...`n"
        CheckExitCode = $true
        SuccessMessage = "Winsock reset complete - restart may be required"
        SuccessType = "Warning"
        ErrorFormat = "Error resetting Winsock: {0}"
    }
}

function Invoke-ResetTCP {
    $result = Show-MessageBox -Message "This will reset TCP/IP stack. A restart may be required.`n`nContinue?" -Title "Confirm TCP/IP Reset" -Buttons YesNo -Icon Warning
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Resetting TCP/IP stack..."
    Start-CommandWork -Command { netsh int ip reset } -State @{
        Buttons = Get-ResetButtons
        RunningText = "Resetting TCP/IP stack...`n"
        CheckExitCode = $true
        SuccessMessage = "TCP/IP stack reset complete - restart may be required"
        SuccessType = "Warning"
        ErrorFormat = "Error resetting TCP/IP: {0}"
    }
}

function Get-ResetButtons {
    # One reset at a time: these buttons stay off while any of them runs.
    return @($script:btnResetWinsock, $script:btnResetTCP, $script:btnNetworkReset, $script:btnRestoreFirewallBackup)
}

function Get-FirewallBackupFolder {
    return Join-Path $script:ConfigPath "FirewallBackups"
}

function Backup-FirewallPolicy {
    param([string]$Folder = (Get-FirewallBackupFolder))

    $null = New-Item -Path $Folder -ItemType Directory -Force -ErrorAction Stop
    $path = Join-Path $Folder "firewall-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff').wfw"

    $output = netsh advfirewall export $path 2>&1 | Out-String
    $exitCode = $LASTEXITCODE
    $file = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
    if ($exitCode -ne 0 -or -not $file -or $file.Length -eq 0) {
        throw "Windows couldn't save the firewall rules to $path. $($output.Trim())"
    }
    return $path
}

function Start-FirewallWork {
    # Runs a firewall step function in a worker; the export and import can take a few seconds.
    param(
        [string]$StepFunction,
        [hashtable]$Parameters,
        [string]$OnCompleted,
        [string]$RunningText
    )

    foreach ($button in Get-ResetButtons) { if ($null -ne $button) { $button.IsEnabled = $false } }
    Set-DiagOutput $RunningText

    $workerScript = $script:WorkerPrelude + "`n" + (Get-WorkerFunctionScript -Name @('Backup-FirewallPolicy', $StepFunction))
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($workerScript)
    [void]$ps.AddStatement().AddCommand($StepFunction)
    foreach ($key in $Parameters.Keys) { [void]$ps.AddParameter($key, $Parameters[$key]) }
    Start-BackgroundWork -PowerShell $ps -OnCompleted $OnCompleted -TimeoutSeconds 300 -State @{ Run = $script:DiagOutputRun }
}

function Invoke-FirewallRestoreSteps {
    # Runs in a worker. The rules in place now are saved before the chosen file replaces them.
    param([string]$Path, [string]$BackupFolder)

    $currentRules = Backup-FirewallPolicy -Folder $BackupFolder
    $output = netsh advfirewall import $Path 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "Windows couldn't read $Path. $($output.Trim())" }
    return [pscustomobject]@{ Path = $Path; CurrentRules = $currentRules }
}

function Complete-FirewallRestore {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    foreach ($button in Get-ResetButtons) { if ($null -ne $button) { $button.IsEnabled = $true } }
    $restore = @($Result | Where-Object { $null -ne $_ -and $_.PSObject.Properties['CurrentRules'] }) | Select-Object -Last 1
    if ($ErrorMessage -or -not $restore) {
        $reason = if ($ErrorMessage) { $ErrorMessage } else { "No result came back." }
        if ($null -ne $State.Run -and $State.Run -eq $script:DiagOutputRun) { Set-DiagResult "Firewall rules not restored. $reason" }
        Write-OperationLog -Action "Restore firewall backup" -Result "Failure" -Detail $reason
        Update-Status "Firewall rules not restored. $reason" -Type Error
        return
    }

    if ($null -ne $State.Run -and $State.Run -eq $script:DiagOutputRun) {
        Set-DiagResult "Firewall rules restored from $($restore.Path)`r`nThe rules they replaced are in $($restore.CurrentRules)"
    }
    Write-OperationLog -Action "Restore firewall backup" -Result "Success" -Detail $restore.Path
    Update-Status "Firewall rules restored from $($restore.Path)" -Type Success
}

function Restore-FirewallBackup {
    param([string]$Path)

    Update-Status "Restoring firewall rules..."
    Start-FirewallWork -StepFunction 'Invoke-FirewallRestoreSteps' -Parameters @{ Path = $Path; BackupFolder = (Get-FirewallBackupFolder) } -OnCompleted 'Complete-FirewallRestore' -RunningText "Restoring firewall rules...`n"
}

function Select-FirewallBackup {
    $openDialog = New-Object System.Windows.Forms.OpenFileDialog
    $openDialog.Title = "Restore Firewall Backup"
    $openDialog.Filter = "Firewall backups (*.wfw)|*.wfw"
    $folder = Get-FirewallBackupFolder
    if (Test-Path -LiteralPath $folder) { $openDialog.InitialDirectory = $folder }
    if ($openDialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Restore-FirewallBackup -Path $openDialog.FileName
    }
}

function Invoke-NetworkResetSteps {
    # Runs in a worker. The firewall rules are saved first, and nothing is reset if that fails.
    param([string]$BackupFolder)

    try {
        $firewallBackup = Backup-FirewallPolicy -Folder $BackupFolder
    } catch {
        return [pscustomobject]@{ Completed = $false; Message = $_.Exception.Message; Output = ""; Backup = "" }
    }

    $output = @()
    $output += "=== Winsock Reset ==="
    $output += netsh winsock reset 2>&1
    $output += "`n=== TCP/IP Reset ==="
    $output += netsh int ip reset 2>&1
    $output += "`n=== Firewall Reset ==="
    $output += netsh advfirewall reset 2>&1
    $output += "The firewall rules from before the reset are in $firewallBackup"
    return [pscustomobject]@{ Completed = $true; Message = ""; Output = ($output | Out-String); Backup = $firewallBackup }
}

function Invoke-NetworkReset {
    $result = Show-MessageBox -Message "This will perform a full network reset including:`n- Winsock reset`n- TCP/IP reset`n- Firewall reset (your current rules are saved first)`n`nA restart WILL be required.`n`nContinue?" -Title "Full Network Reset" -Buttons YesNo -Icon Warning
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Performing full network reset..."
    Start-FirewallWork -StepFunction 'Invoke-NetworkResetSteps' -Parameters @{ BackupFolder = (Get-FirewallBackupFolder) } -OnCompleted 'Complete-NetworkReset' -RunningText "Performing full network reset...`n"
}

function Complete-NetworkReset {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    foreach ($button in Get-ResetButtons) { if ($null -ne $button) { $button.IsEnabled = $true } }
    $reset = @($Result | Where-Object { $null -ne $_ -and $_.PSObject.Properties['Completed'] }) | Select-Object -Last 1
    if ($ErrorMessage -or -not $reset) {
        $reason = if ($ErrorMessage) { $ErrorMessage } else { "No result came back." }
        Update-Status "Error during network reset: $reason" -Type Error
        return
    }
    if (-not $reset.Completed) {
        Update-Status "Full network reset stopped before changing anything. $($reset.Message)" -Type Error
        return
    }

    if ($null -ne $State.Run -and $State.Run -eq $script:DiagOutputRun) { Set-DiagResult $reset.Output }
    Update-Status "Full network reset complete - RESTART REQUIRED. Old firewall rules: $($reset.Backup)" -Type Warning
    Show-MessageBox -Message "Network reset complete.`n`nPlease restart your computer for changes to take effect." -Title "Restart Required" -Icon Information
}

function Complete-Ping {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    if ($State.Run -ne $script:DiagOutputRun) { return }
    if ($ErrorMessage) {
        Set-DiagResult "Ping failed: $ErrorMessage"
        Update-Status "Ping failed" -Type Warning
        return
    }

    Set-DiagResult $(if (@($Result).Count -gt 0) { $Result | Out-String } else { "Ping returned no output." })
    Update-Status "Ping complete"
}

function Invoke-Ping {
    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    Update-Status "Pinging $target..."
    Set-DiagOutput "Pinging $target...`n"

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($t)
        ping -n 4 $t 2>&1
    }).AddArgument($target)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-Ping' -State @{ Run = $script:DiagOutputRun } -IntervalMilliseconds 500 -TimeoutSeconds 60
}

function Complete-Traceroute {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    if ($State.Run -ne $script:DiagOutputRun) { return }
    if ($ErrorMessage) {
        Set-DiagResult "Traceroute failed: $ErrorMessage"
        Update-Status "Traceroute failed" -Type Warning
        return
    }

    Set-DiagResult $(if (@($Result).Count -gt 0) { $Result | Out-String } else { "Traceroute returned no output." })
    Update-Status "Traceroute complete"
}

function Invoke-Traceroute {
    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    Update-Status "Running traceroute to $target..."
    Set-DiagOutput "Tracing route to $target...`n(This may take a moment)`n"

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($t)
        tracert -d -h 15 $t 2>&1
    }).AddArgument($target)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-Traceroute' -State @{ Run = $script:DiagOutputRun } -IntervalMilliseconds 500 -TimeoutSeconds 120
}

function New-MtrHopRecord {
    param([int]$Hop)

    return [pscustomobject]@{
        Hop = $Hop
        Address = ""
        Sent = 0
        Received = 0
        LossPercent = 100
        LastMs = -1
        BestMs = -1
        AvgMs = -1
        WorstMs = -1
        TotalMs = 0
        LastStatus = ""
        IsDestination = $false
    }
}

function Update-MtrHopHistory {
    param(
        [hashtable]$History,
        [object[]]$ProbeResults
    )

    if ($null -eq $History) { $History = @{} }

    foreach ($probe in @($ProbeResults)) {
        if ($null -eq $probe) { continue }
        $hop = [int]$probe.Hop
        if ($hop -le 0) { continue }

        if (-not $History.ContainsKey($hop)) {
            $History[$hop] = New-MtrHopRecord -Hop $hop
        }

        $record = $History[$hop]
        $record.Sent = [int]$record.Sent + 1
        $record.LastStatus = [string]$probe.Status
        $record.IsDestination = [bool]$probe.IsDestination
        if (-not [string]::IsNullOrWhiteSpace([string]$probe.Address)) {
            $record.Address = [string]$probe.Address
        }

        $latency = [int]$probe.LatencyMs
        if ($latency -ge 0) {
            $record.Received = [int]$record.Received + 1
            $record.LastMs = $latency
            $record.TotalMs = [int]$record.TotalMs + $latency
            if ($record.BestMs -lt 0 -or $latency -lt $record.BestMs) { $record.BestMs = $latency }
            if ($record.WorstMs -lt 0 -or $latency -gt $record.WorstMs) { $record.WorstMs = $latency }
            $record.AvgMs = [math]::Round(([double]$record.TotalMs / [double]$record.Received), 1)
        } else {
            $record.LastMs = -1
        }

        if ($record.Sent -gt 0) {
            $record.LossPercent = [math]::Round((([double]($record.Sent - $record.Received) / [double]$record.Sent) * 100), 0)
        }
    }

    return $History
}

function Format-MtrLatency {
    param($Value)

    if ($null -eq $Value -or [double]$Value -lt 0) { return "*" }
    return ([string]$Value)
}

function Format-MtrHistoryRows {
    param(
        [hashtable]$History,
        [string]$Target,
        [int]$Cycle = 0
    )

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("MTR-style trace to $Target") | Out-Null
    $sb.AppendLine("Cycle: $Cycle    Updated: $((Get-Date).ToString('HH:mm:ss'))") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("Hop  Address             Sent Recv Loss  Last  Best  Avg   Worst Status") | Out-Null
    $sb.AppendLine("---  ------------------  ---- ---- ----- ----- ----- ----- ----- ------") | Out-Null

    foreach ($hop in @($History.Keys | Sort-Object {[int]$_})) {
        $record = $History[$hop]
        $address = if ([string]::IsNullOrWhiteSpace($record.Address)) { "*" } else { $record.Address }
        if ($address.Length -gt 18) { $address = $address.Substring(0, 18) }
        $status = if ($record.IsDestination) { "dest" } elseif ([string]::IsNullOrWhiteSpace($record.LastStatus)) { "--" } else { $record.LastStatus }
        if ($status.Length -gt 6) { $status = $status.Substring(0, 6) }

        $line = "{0,3}  {1,-18}  {2,4} {3,4} {4,4}% {5,5} {6,5} {7,5} {8,5} {9}" -f `
            $record.Hop,
            $address,
            $record.Sent,
            $record.Received,
            $record.LossPercent,
            (Format-MtrLatency -Value $record.LastMs),
            (Format-MtrLatency -Value $record.BestMs),
            (Format-MtrLatency -Value $record.AvgMs),
            (Format-MtrLatency -Value $record.WorstMs),
            $status
        $sb.AppendLine($line) | Out-Null
    }

    return $sb.ToString()
}

function Complete-MtrProbeCycle {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    # Stopped or restarted while this cycle ran.
    if (-not [object]::ReferenceEquals($script:MtrPowerShell, $State.PowerShell)) { return }

    $script:MtrPowerShell = $null
    $script:MtrProbeRunning = $false
    if ($ErrorMessage) {
        Write-OperationLog -Action "MTR trace" -Result "Warning" -Detail $ErrorMessage
        $script:MtrOutput = "MTR trace failed: $ErrorMessage"
    } else {
        $script:MtrHistory = Update-MtrHopHistory -History $script:MtrHistory -ProbeResults $Result
        $script:MtrOutput = Format-MtrHistoryRows -History $script:MtrHistory -Target $State.Target -Cycle $State.Cycle
    }
    # Another tool may be using the output box by now. Stop-MtrTrace brings the table back.
    if ($script:MtrOutputRun -eq $script:DiagOutputRun) { $script:txtDiagOutput.Text = $script:MtrOutput }
}

function Invoke-MtrProbeCycle {
    if (-not $script:MtrRunning -or $script:MtrProbeRunning) { return }

    $target = $script:MtrTarget
    if ([string]::IsNullOrWhiteSpace($target)) { return }

    $script:MtrProbeRunning = $true
    $script:MtrCycle++

    $ps = [PowerShell]::Create()
    $script:MtrPowerShell = $ps
    $ps.AddScript({
        param($targetHost, $maxHops, $timeoutMs)

        $results = @()
        $buffer = New-Object byte[] 32

        for ($ttl = 1; $ttl -le $maxHops; $ttl++) {
            $ping = New-Object System.Net.NetworkInformation.Ping
            $options = New-Object System.Net.NetworkInformation.PingOptions
            $options.Ttl = $ttl
            $options.DontFragment = $true

            try {
                $reply = $ping.Send($targetHost, $timeoutMs, $buffer, $options)
                $status = $reply.Status.ToString()
                $address = if ($reply.Address) { $reply.Address.ToString() } else { "" }
                $latency = if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success -or $reply.Status -eq [System.Net.NetworkInformation.IPStatus]::TtlExpired) {
                    [int]$reply.RoundtripTime
                } else {
                    -1
                }
                $isDestination = ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
                $results += [pscustomobject]@{
                    Hop = $ttl
                    Address = $address
                    LatencyMs = $latency
                    Status = $status
                    IsDestination = $isDestination
                }
                if ($isDestination) { break }
            } catch {
                $results += [pscustomobject]@{
                    Hop = $ttl
                    Address = ""
                    LatencyMs = -1
                    Status = "Error"
                    IsDestination = $false
                }
            } finally {
                $ping.Dispose()
            }
        }

        return $results
    }).AddArgument($target).AddArgument(15).AddArgument(1000) | Out-Null

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-MtrProbeCycle' -State @{ Target = $target; Cycle = $script:MtrCycle }
}

function Stop-MtrTrace {
    if (-not $script:MtrRunning) { return }

    $script:MtrRunning = $false
    $script:MtrProbeRunning = $false
    if ($script:MtrTimer) {
        $script:MtrTimer.Stop()
        $script:MtrTimer = $null
    }
    if ($script:MtrPowerShell) {
        # Complete-BackgroundWork disposes it once the current ping returns.
        [void]$script:MtrPowerShell.BeginStop($null, $null)
        $script:MtrPowerShell = $null
    }

    $script:btnMtrTrace.Content = Get-UiString -Key "button.mtr.start" -DefaultValue "Start MTR"
    if ($script:MtrOutput -and $script:MtrOutputRun -ne $script:DiagOutputRun) {
        # Below what's there and without a new run number, so a tool that's still running can show its result.
        $script:DiagOutputFooter = "`n`n$script:MtrOutput"
        Set-DiagResult $script:txtDiagOutput.Text.TrimEnd()
    }
    Update-Status "MTR trace stopped"
}

function Toggle-MtrTrace {
    if ($script:MtrRunning) {
        Stop-MtrTrace
        return
    }

    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    $script:MtrTarget = $target
    $script:MtrHistory = @{}
    $script:MtrCycle = 0
    $script:MtrRunning = $true
    $script:MtrProbeRunning = $false
    $script:btnMtrTrace.Content = Get-UiString -Key "button.mtr.stop" -DefaultValue "Stop MTR"
    Set-DiagOutput "Starting MTR-style trace to $target..."
    $script:MtrOutput = ""
    $script:MtrOutputRun = $script:DiagOutputRun
    Update-Status "MTR trace running to $target..."
    Write-OperationLog -Action "MTR trace" -Result "Started" -Detail "Target=$target"

    $script:MtrTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:MtrTimer.Interval = [TimeSpan]::FromSeconds(5)
    $script:MtrTimer.Add_Tick({
        Invoke-MtrProbeCycle
    })
    $script:MtrTimer.Start()
    Invoke-MtrProbeCycle
}

function ConvertTo-UInt32IPv4 {
    param([string]$Address)

    $ip = [System.Net.IPAddress]::Parse($Address)
    $bytes = $ip.GetAddressBytes()
    if ($bytes.Length -ne 4) {
        throw "Only IPv4 targets are supported for CIDR port scans."
    }
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($bytes) }
    return [BitConverter]::ToUInt32($bytes, 0)
}

function ConvertFrom-UInt32IPv4 {
    param([uint32]$Value)

    $bytes = [BitConverter]::GetBytes($Value)
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($bytes) }
    return ([System.Net.IPAddress]::new($bytes)).ToString()
}

function Get-FreeAddressScanPlan {
    param(
        [string]$RangeText,
        [string]$LocalAddress,
        [int]$LocalPrefix,
        [int]$MaxCount = 256
    )

    if (-not (Test-ValidIPv4Address -IP $LocalAddress) -or $LocalPrefix -lt 1 -or $LocalPrefix -gt 30) {
        throw (Get-UiString -Key "freeScan.needsAddress" -DefaultValue "The selected adapter needs an IPv4 address on the network before NetForge can look for a free one.")
    }

    $localValue = [uint64](ConvertTo-UInt32IPv4 -Address $LocalAddress)
    $size = [uint64][math]::Pow(2, (32 - $LocalPrefix))
    $network = [uint64]([math]::Floor([double]($localValue / $size)) * $size)
    $lowest = $network + 1
    $highest = $network + $size - 2
    $networkText = "$(ConvertFrom-UInt32IPv4 -Value ([uint32]$network))/$LocalPrefix"

    # Empty means the whole subnet. A range can end in a full address or only its last number.
    $text = ([string]$RangeText).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        $first = $lowest
        $last = $highest
    } elseif ($text -match '^(\d{1,3}(?:\.\d{1,3}){3})(?:\s*-\s*(\d{1,3}(?:\.\d{1,3}){3}|\d{1,3}))?$') {
        $startText = $Matches[1]
        $endText = if ($Matches[2]) { $Matches[2] } else { $startText }
        if ($endText -notmatch '\.') { $endText = ($startText -replace '\d{1,3}$', $endText) }
        if (-not (Test-ValidIPv4Address -IP $startText) -or -not (Test-ValidIPv4Address -IP $endText)) {
            throw "The range '$text' has an address that isn't valid."
        }
        $first = [uint64](ConvertTo-UInt32IPv4 -Address $startText)
        $last = [uint64](ConvertTo-UInt32IPv4 -Address $endText)
        if ($first -gt $last) { $first, $last = $last, $first }
    } else {
        throw "Type a range like 192.168.1.100-192.168.1.150 or 192.168.1.100-150, or leave it empty for the whole subnet."
    }

    # ARP reaches only this adapter's own network.
    if ($first -lt $lowest -or $last -gt $highest) {
        throw "The range has to be inside this adapter's network, $networkText."
    }
    $count = $last - $first + 1
    if ($count -gt $MaxCount) {
        throw "That's $count addresses. Pick a range of $MaxCount or fewer, since each one is asked in turn."
    }

    $addresses = @()
    for ($value = $first; $value -le $last; $value++) {
        $address = ConvertFrom-UInt32IPv4 -Value ([uint32]$value)
        if ($address -ne $LocalAddress) { $addresses += $address }
    }

    return [pscustomobject]@{ Addresses = $addresses; Network = $networkText }
}

function Get-ArpProbeScript {
    # Runs in a background runspace. -Sender stands in for SendARP in tests.
    return {
        param([string[]]$Addresses, [string]$SourceAddress, [int]$DelayMilliseconds, [scriptblock]$Sender, [int]$StopAfterSilent = 0)

        if ($null -eq $Sender) {
            if (-not ('NetForge.ArpProbe' -as [type])) {
                Add-Type -Namespace NetForge -Name ArpProbe -MemberDefinition '[DllImport("iphlpapi.dll", ExactSpelling = true)] public static extern int SendARP(uint destIp, uint srcIp, byte[] macAddress, ref uint macAddressLength);'
            }
            $Sender = {
                param([string]$Destination, [string]$Source)
                $macBytes = New-Object byte[] 6
                $macLength = [uint32]6
                $destinationValue = [BitConverter]::ToUInt32([System.Net.IPAddress]::Parse($Destination).GetAddressBytes(), 0)
                $sourceValue = if ($Source) { [BitConverter]::ToUInt32([System.Net.IPAddress]::Parse($Source).GetAddressBytes(), 0) } else { [uint32]0 }
                $code = [NetForge.ArpProbe]::SendARP($destinationValue, $sourceValue, $macBytes, [ref]$macLength)
                if ($code -ne 0 -or $macLength -eq 0) { return "" }
                return (@($macBytes[0..([int]$macLength - 1)] | ForEach-Object { $_.ToString("X2") }) -join "-")
            }
        }

        # One ARP request at a time, with a pause between them, so the network isn't flooded.
        $answered = @()
        $silent = @()
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $lastReplyAt = $null
        for ($index = 0; $index -lt $Addresses.Count; $index++) {
            # Start-Sleep can wake a few milliseconds early, so wait on the stopwatch.
            while ($null -ne $lastReplyAt -and ($watch.Elapsed - $lastReplyAt).TotalMilliseconds -lt $DelayMilliseconds) {
                Start-Sleep -Milliseconds ([math]::Max(1, [int][math]::Ceiling($DelayMilliseconds - ($watch.Elapsed - $lastReplyAt).TotalMilliseconds)))
            }
            $macText = [string](& $Sender $Addresses[$index] $SourceAddress)
            $lastReplyAt = $watch.Elapsed
            if ($macText) {
                $answered += [pscustomobject]@{ IPAddress = $Addresses[$index]; MacAddress = $macText }
            } else {
                $silent += $Addresses[$index]
                if ($StopAfterSilent -gt 0 -and $silent.Count -ge $StopAfterSilent) { break }
            }
        }

        $stoppedEarly = ($answered.Count + $silent.Count) -lt $Addresses.Count
        return [pscustomobject]@{ Answered = $answered; Silent = $silent; ElapsedMs = [int]$watch.ElapsedMilliseconds; StoppedEarly = $stoppedEarly }
    }
}

function Format-FreeAddressScanResult {
    param(
        $Scan,
        [string]$Network,
        [string]$Gateway,
        [string]$Suggestion
    )

    $answered = @($Scan.Answered | Where-Object { $_ })
    $checked = $answered.Count + @($Scan.Silent | Where-Object { $_ }).Count
    $lines = @((Get-UiString -Key "freeScan.summaryFormat" -DefaultValue "Checked {0} addresses on {1} in {2} seconds.") -f $checked, $Network, [math]::Round($Scan.ElapsedMs / 1000, 1))
    if ($Scan.StoppedEarly) {
        $lines += (Get-UiString -Key "freeScan.stoppedEarlyFormat" -DefaultValue "Stopped once {0} addresses didn't answer. Type a range to check more of the subnet.") -f @($Scan.Silent | Where-Object { $_ }).Count
    }
    if ($answered.Count -gt 0) {
        $lines += Get-UiString -Key "freeScan.answeredHeader" -DefaultValue "In use (these answered):"
        foreach ($device in $answered) {
            $note = if ($device.IPAddress -eq $Gateway) { "  " + (Get-UiString -Key "freeScan.gatewayNote" -DefaultValue "(gateway)") } else { "" }
            $lines += "  {0,-15}  {1}{2}" -f $device.IPAddress, $device.MacAddress, $note
        }
    } else {
        $lines += Get-UiString -Key "freeScan.noneAnswered" -DefaultValue "No address in the range answered."
    }
    if ($Suggestion) {
        $lines += (Get-UiString -Key "freeScan.suggestionFormat" -DefaultValue "Suggested free address: {0}") -f $Suggestion
    } else {
        $lines += Get-UiString -Key "freeScan.allAnswered" -DefaultValue "Every address in the range answered, so none of them is free."
    }
    $lines += Get-UiString -Key "freeScan.caveat" -DefaultValue "A device that's switched off or asleep doesn't answer, so it can still own an address that looks free. Check the router's DHCP leases and reservations before you use it."
    return ($lines -join "`n")
}

function Invoke-FreeAddressScan {
    if ($script:FreeAddressScanRunning) { return }

    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $local = Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike "169.254.*" -and $_.AddressState -eq "Preferred" } |
        Select-Object -First 1
    $gatewayRoute = Get-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Select-Object -First 1
    $gateway = if ($gatewayRoute) { [string]$gatewayRoute.NextHop } else { "" }

    try {
        $localAddress = if ($local) { [string]$local.IPAddress } else { "" }
        $localPrefix = if ($local) { [int]$local.PrefixLength } else { 0 }
        $plan = Get-FreeAddressScanPlan -RangeText $script:txtFreeAddressRange.Text -LocalAddress $localAddress -LocalPrefix $localPrefix
    } catch {
        $script:txtFreeAddressResult.Text = $_.Exception.Message
        Update-Status $_.Exception.Message -Type Warning
        return
    }

    $script:FreeAddressScanRunning = $true
    $script:FreeAddressSuggestion = ""
    $script:btnUseFreeAddress.IsEnabled = $false
    $script:btnFindFreeAddress.IsEnabled = $false
    $script:btnFindFreeAddress.Content = Get-UiString -Key "button.findFreeAddress.running" -DefaultValue "Checking..."
    $script:txtFreeAddressResult.Text = (Get-UiString -Key "freeScan.checkingFormat" -DefaultValue "Checking {0} addresses on {1}, one at a time...") -f $plan.Addresses.Count, $plan.Network
    Write-OperationLog -Action "Free address scan" -Result "Started" -Detail "Adapter=$($adapter.Name); Network=$($plan.Network); Count=$($plan.Addresses.Count)"

    $ps = [PowerShell]::Create()
    $ps.AddScript((Get-ArpProbeScript)).AddArgument([string[]]$plan.Addresses).AddArgument($localAddress).AddArgument($script:FreeAddressScanDelayMs) | Out-Null
    if ([string]::IsNullOrWhiteSpace($script:txtFreeAddressRange.Text)) {
        $ps.AddParameter('StopAfterSilent', $script:FreeAddressStopAfterSilent) | Out-Null
    }
    # SendARP waits up to about 3 seconds for an address that doesn't answer.
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-FreeAddressScan' -TimeoutSeconds (30 + 4 * $plan.Addresses.Count) -State @{ Network = $plan.Network; Gateway = $gateway; Adapter = $adapter.Name }
}

function Complete-FreeAddressScan {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:FreeAddressScanRunning = $false
    $script:btnFindFreeAddress.IsEnabled = $true
    $script:btnFindFreeAddress.Content = Get-UiString -Key "button.findFreeAddress" -DefaultValue "Find Free Address"

    if ($ErrorMessage) {
        $script:txtFreeAddressResult.Text = "Free address scan failed: $ErrorMessage"
        Write-OperationLog -Action "Free address scan" -Result "Failed" -Detail $ErrorMessage
        Update-Status "Free address scan failed: $ErrorMessage" -Type Error
        return
    }

    $scan = @($Result)[0]
    $suggestion = [string](@($scan.Silent | Where-Object { $_ -and $_ -ne $State.Gateway }) | Select-Object -First 1)
    $script:FreeAddressSuggestion = $suggestion
    $script:btnUseFreeAddress.IsEnabled = -not [string]::IsNullOrWhiteSpace($suggestion)
    $script:txtFreeAddressResult.Text = Format-FreeAddressScanResult -Scan $scan -Network $State.Network -Gateway $State.Gateway -Suggestion $suggestion
    Write-OperationLog -Action "Free address scan" -Result "Succeeded" -Detail "Adapter=$($State.Adapter); Answered=$(@($scan.Answered).Count); Suggested=$suggestion"
    $message = if ($suggestion) { (Get-UiString -Key "freeScan.suggestionFormat" -DefaultValue "Suggested free address: {0}") -f $suggestion } else { Get-UiString -Key "freeScan.allAnswered" -DefaultValue "Every address in the range answered, so none of them is free." }
    Update-Status $message -Type $(if ($suggestion) { "Success" } else { "Warning" })
}

function Use-FreeAddressSuggestion {
    if ([string]::IsNullOrWhiteSpace($script:FreeAddressSuggestion)) { return }
    $script:rbStatic.IsChecked = $true
    $script:txtIPAddress.Text = $script:FreeAddressSuggestion
}

function Get-PortScanTargetList {
    param([string]$Target)

    $text = ([string]$Target).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw "Port scan target is required."
    }

    if ($text -notmatch '/') {
        return @($text)
    }

    if ($text -notmatch '^(.+)/(\d{1,2})$') {
        throw "CIDR target must look like 192.168.1.0/24."
    }

    $baseAddress = $Matches[1].Trim()
    $prefix = [int]$Matches[2]
    if ($prefix -lt 24 -or $prefix -gt 32) {
        throw "CIDR port scans are limited to /24 through /32."
    }

    $baseInt = [uint64](ConvertTo-UInt32IPv4 -Address $baseAddress)
    $size = [uint64][math]::Pow(2, (32 - $prefix))
    $network = [uint64]([math]::Floor([double]($baseInt / $size)) * $size)
    $first = $network
    $last = $network + $size - 1
    if ($prefix -le 30) {
        $first++
        $last--
    }

    $targets = @()
    for ($value = $first; $value -le $last; $value++) {
        $targets += (ConvertFrom-UInt32IPv4 -Value ([uint32]$value))
    }

    return @($targets)
}

function Get-DefaultPortScanPorts {
    param([int]$TargetCount = 1)

    if ($TargetCount -gt 1) {
        return @(80, 443, 445, 3389)
    }

    return @(22, 53, 80, 135, 139, 443, 445, 3389, 5985, 5986, 8080, 8443)
}

function Get-PortServiceName {
    param([int]$Port)

    $services = @{
        22 = "SSH"
        53 = "DNS"
        80 = "HTTP"
        135 = "RPC"
        139 = "NetBIOS"
        443 = "HTTPS"
        445 = "SMB"
        3389 = "RDP"
        5985 = "WinRM"
        5986 = "WinRM TLS"
        8080 = "HTTP alt"
        8443 = "HTTPS alt"
    }

    if ($services.ContainsKey($Port)) { return $services[$Port] }
    return "tcp/$Port"
}

function Format-PortScanRows {
    param(
        [object[]]$Results,
        [string]$Target,
        [int]$TargetCount,
        [int[]]$Ports,
        [int]$ElapsedMs
    )

    $openResults = @($Results | Where-Object { $_.Status -eq "Open" } | Sort-Object Target, Port)
    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Port scan for $Target") | Out-Null
    $sb.AppendLine("Targets: $TargetCount    Ports: $($Ports -join ', ')    Duration: $ElapsedMs ms") | Out-Null
    $sb.AppendLine("") | Out-Null

    if ($openResults.Count -eq 0) {
        $sb.AppendLine("No open ports found in the scanned set.") | Out-Null
        return $sb.ToString()
    }

    $sb.AppendLine("Target              Port  Service     Latency") | Out-Null
    $sb.AppendLine("------------------  ----  ----------  -------") | Out-Null
    foreach ($item in $openResults) {
        $service = Get-PortServiceName -Port ([int]$item.Port)
        $line = "{0,-18}  {1,4}  {2,-10}  {3,5}ms" -f $item.Target, $item.Port, $service, $item.LatencyMs
        $sb.AppendLine($line) | Out-Null
    }

    return $sb.ToString()
}

function Resolve-ReachabilityTarget {
    param([string]$Target)

    $text = ([string]$Target).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return [pscustomobject]@{ IsValid = $false; Message = "Enter a host, IP address, URL, or host:port target."; Original = ""; Host = ""; Port = 0; Scheme = ""; DisplayTarget = "" }
    }

    $targetHost = ""
    $port = 0
    $scheme = ""

    if ($text -match '^[a-zA-Z][a-zA-Z0-9+\-.]*://') {
        $uri = $null
        if (-not [System.Uri]::TryCreate($text, [System.UriKind]::Absolute, [ref]$uri) -or [string]::IsNullOrWhiteSpace($uri.Host)) {
            return [pscustomobject]@{ IsValid = $false; Message = "Target URL is not valid."; Original = $text; Host = ""; Port = 0; Scheme = ""; DisplayTarget = $text }
        }

        $targetHost = $uri.Host
        $scheme = $uri.Scheme
        if (-not $uri.IsDefaultPort) {
            $port = [int]$uri.Port
        } elseif ($scheme -eq "https") {
            $port = 443
        } elseif ($scheme -eq "http") {
            $port = 80
        } elseif ($scheme -eq "rdp") {
            $port = 3389
        }
    } elseif ($text -match '^\[(.+)\]:(\d{1,5})$') {
        $targetHost = $Matches[1]
        $port = [int]$Matches[2]
    } elseif (($text -split ':').Count -eq 2 -and $text -match '^(.+):(\d{1,5})$') {
        $targetHost = $Matches[1]
        $port = [int]$Matches[2]
    } else {
        $targetHost = $text
    }

    $targetHost = ([string]$targetHost).Trim()
    if ([string]::IsNullOrWhiteSpace($targetHost)) {
        return [pscustomobject]@{ IsValid = $false; Message = "Target host is empty."; Original = $text; Host = ""; Port = 0; Scheme = $scheme; DisplayTarget = $text }
    }

    if ($targetHost -match '[\\/\s]') {
        return [pscustomobject]@{ IsValid = $false; Message = "Target host cannot contain spaces, slashes, or backslashes. Use only a host, IP address, URL, or host:port."; Original = $text; Host = $targetHost; Port = $port; Scheme = $scheme; DisplayTarget = $text }
    }

    if ($port -lt 0 -or $port -gt 65535) {
        return [pscustomobject]@{ IsValid = $false; Message = "Target port must be from 1 to 65535."; Original = $text; Host = $host; Port = $port; Scheme = $scheme; DisplayTarget = $text }
    }

    $display = if ($port -gt 0 -and $text -notmatch '^[a-zA-Z][a-zA-Z0-9+\-.]*://') { "$targetHost`:$port" } else { $text }
    return [pscustomobject]@{
        IsValid = $true
        Message = ""
        Original = $text
        Host = $targetHost
        Port = $port
        Scheme = $scheme
        DisplayTarget = $display
        IsIpAddress = (Test-ValidIP -IP $targetHost)
    }
}

function Format-ReachabilityProbeReport {
    param([pscustomobject]$Result)

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Reachability wizard for $($Result.DisplayTarget)") | Out-Null
    $sb.AppendLine("Checked: $($Result.CheckedAt)") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("1. DNS") | Out-Null
    $sb.AppendLine("   $($Result.DnsStatus): $($Result.DnsMessage)") | Out-Null
    if ($Result.Addresses -and @($Result.Addresses).Count -gt 0) {
        $sb.AppendLine("   Addresses: $((@($Result.Addresses) | Select-Object -First 8) -join ', ')") | Out-Null
    }
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("2. Gateway") | Out-Null
    $sb.AppendLine("   $($Result.GatewayStatus): $($Result.GatewayMessage)") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("3. Route") | Out-Null
    $sb.AppendLine("   $($Result.RouteStatus): $($Result.RouteMessage)") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("4. Firewall / Port") | Out-Null
    $sb.AppendLine("   $($Result.PortStatus): $($Result.PortMessage)") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("5. MTU") | Out-Null
    $sb.AppendLine("   $($Result.MtuStatus): $($Result.MtuMessage)") | Out-Null
    $sb.AppendLine("") | Out-Null
    $sb.AppendLine("Summary") | Out-Null
    foreach ($line in @($Result.Summary)) {
        $sb.AppendLine(" - $line") | Out-Null
    }

    return $sb.ToString()
}

function Complete-ReachabilityWizard {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:ReachabilityWizardRunning = $false
    $script:btnReachabilityWizard.IsEnabled = $true
    $script:btnReachabilityWizard.Content = Get-UiString -Key "button.reachabilityWizard.idle" -DefaultValue "Why Can't I Reach X?"

    $isCurrent = $State.Run -eq $script:DiagOutputRun
    if ($ErrorMessage) {
        if ($isCurrent) { Set-DiagResult "Reachability wizard failed: $ErrorMessage" }
        Write-OperationLog -Action "Reachability wizard" -Result "Failed" -Detail $ErrorMessage
        Update-Status "Reachability wizard failed: $ErrorMessage" -Type Error
        return
    }

    $probe = @($Result)[0]
    if ($isCurrent) { Set-DiagResult (Format-ReachabilityProbeReport -Result $probe) }
    Write-OperationLog -Action "Reachability wizard" -Result "Succeeded" -Detail "Target=$($probe.DisplayTarget); DNS=$($probe.DnsStatus); Gateway=$($probe.GatewayStatus); Route=$($probe.RouteStatus); Port=$($probe.PortStatus); MTU=$($probe.MtuStatus)"
    Update-Status "Reachability wizard complete" -Type Success
}

function Invoke-ReachabilityWizard {
    if ($script:ReachabilityWizardRunning) { return }

    $targetText = $script:txtPingTarget.Text.Trim()
    $targetInfo = Resolve-ReachabilityTarget -Target $targetText
    if (-not $targetInfo.IsValid) {
        Update-Status "Reachability wizard rejected target: $($targetInfo.Message)" -Type Error
        Show-MessageBox -Message $targetInfo.Message -Title "Reachability Wizard" -Icon Warning
        return
    }

    $script:ReachabilityWizardRunning = $true
    $script:btnReachabilityWizard.IsEnabled = $false
    $script:btnReachabilityWizard.Content = Get-UiString -Key "button.reachabilityWizard.running" -DefaultValue "Checking..."
    Set-DiagOutput "Checking reachability for $($targetInfo.DisplayTarget)..."
    Update-Status "Running reachability wizard..."
    Write-OperationLog -Action "Reachability wizard" -Result "Started" -Detail "Target=$($targetInfo.DisplayTarget); Host=$($targetInfo.Host); Port=$($targetInfo.Port)"

    $ps = [PowerShell]::Create()
    $ps.AddScript({
        param($target)

        function Test-IpText {
            param([string]$Value)
            $address = $null
            return [System.Net.IPAddress]::TryParse(([string]$Value), [ref]$address)
        }

        function Invoke-PingProbe {
            param(
                [string]$HostName,
                [int]$TimeoutMs = 1200,
                [int]$PayloadBytes = 32,
                [bool]$DontFragment = $false
            )

            $ping = New-Object System.Net.NetworkInformation.Ping
            try {
                $buffer = New-Object byte[] $PayloadBytes
                $options = New-Object System.Net.NetworkInformation.PingOptions
                $options.DontFragment = $DontFragment
                $reply = $ping.Send($HostName, $TimeoutMs, $buffer, $options)
                return [pscustomobject]@{
                    Status = $reply.Status.ToString()
                    Success = ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
                    Address = if ($reply.Address) { $reply.Address.ToString() } else { "" }
                    LatencyMs = [int]$reply.RoundtripTime
                }
            } catch {
                return [pscustomobject]@{
                    Status = "Error"
                    Success = $false
                    Address = ""
                    LatencyMs = -1
                    Error = $_.Exception.Message
                }
            } finally {
                $ping.Dispose()
            }
        }

        function Test-TcpPortProbe {
            param(
                [string]$HostName,
                [int]$Port,
                [int]$TimeoutMs = 1800
            )

            $client = New-Object System.Net.Sockets.TcpClient
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $async = $client.BeginConnect($HostName, $Port, $null, $null)
                if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
                    return [pscustomobject]@{ Success = $false; LatencyMs = [int]$watch.ElapsedMilliseconds; Message = "TCP $Port timed out after $TimeoutMs ms." }
                }
                $client.EndConnect($async)
                return [pscustomobject]@{ Success = $true; LatencyMs = [int]$watch.ElapsedMilliseconds; Message = "TCP $Port connected in $([int]$watch.ElapsedMilliseconds) ms." }
            } catch {
                return [pscustomobject]@{ Success = $false; LatencyMs = [int]$watch.ElapsedMilliseconds; Message = "TCP $Port failed: $($_.Exception.Message)" }
            } finally {
                $client.Close()
                $watch.Stop()
            }
        }

        $addresses = @()
        $dnsStatus = "OK"
        $dnsMessage = ""
        if ([bool]$target.IsIpAddress -or (Test-IpText -Value $target.Host)) {
            $addresses = @([string]$target.Host)
            $dnsStatus = "SKIP"
            $dnsMessage = "Target is already an IP address."
        } else {
            try {
                $addresses = @([System.Net.Dns]::GetHostAddresses([string]$target.Host) | ForEach-Object { $_.ToString() } | Select-Object -Unique)
                if ($addresses.Count -gt 0) {
                    $dnsMessage = "$($target.Host) resolved to $($addresses.Count) address(es)."
                } else {
                    $dnsStatus = "FAIL"
                    $dnsMessage = "DNS returned no addresses for $($target.Host)."
                }
            } catch {
                $dnsStatus = "FAIL"
                $dnsMessage = $_.Exception.Message
            }
        }

        $gatewayStatus = "WARN"
        $gatewayMessage = "No IPv4 default gateway was found."
        try {
            $route = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
                Where-Object { $_.NextHop -and $_.NextHop -ne "0.0.0.0" } |
                Sort-Object RouteMetric, InterfaceMetric |
                Select-Object -First 1
            if ($route) {
                $gateway = [string]$route.NextHop
                $gatewayPing = Invoke-PingProbe -HostName $gateway -TimeoutMs 900
                if ($gatewayPing.Success) {
                    $gatewayStatus = "OK"
                    $gatewayMessage = "Default gateway $gateway answered in $($gatewayPing.LatencyMs) ms on interface $($route.InterfaceAlias)."
                } else {
                    $gatewayStatus = "WARN"
                    $gatewayMessage = "Default gateway $gateway on interface $($route.InterfaceAlias) did not answer ICMP ($($gatewayPing.Status))."
                }
            }
        } catch {
            $gatewayStatus = "WARN"
            $gatewayMessage = "Gateway check failed: $($_.Exception.Message)"
        }

        $routeStatus = "WARN"
        $routeMessage = "Route check was skipped because DNS failed."
        if ($addresses.Count -gt 0) {
            $routePing = Invoke-PingProbe -HostName ([string]$target.Host) -TimeoutMs 1400
            if ($routePing.Success) {
                $routeStatus = "OK"
                $routeMessage = "Target answered ICMP from $($routePing.Address) in $($routePing.LatencyMs) ms."
            } else {
                $routeStatus = "WARN"
                $routeMessage = "Target did not answer ICMP ($($routePing.Status)). This may be normal if ICMP is filtered."
            }
        }

        $portStatus = "SKIP"
        $portMessage = "No TCP port was provided. Use host:port or an http/https URL to test firewall/port reachability."
        if ([int]$target.Port -gt 0) {
            $tcp = Test-TcpPortProbe -HostName ([string]$target.Host) -Port ([int]$target.Port)
            if ($tcp.Success) {
                $portStatus = "OK"
            } else {
                $portStatus = "FAIL"
            }
            $portMessage = $tcp.Message
        }

        $mtuStatus = "WARN"
        $mtuMessage = "MTU probe was skipped because DNS failed."
        if ($addresses.Count -gt 0) {
            $mtu = Invoke-PingProbe -HostName ([string]$target.Host) -TimeoutMs 1400 -PayloadBytes 1472 -DontFragment $true
            if ($mtu.Success) {
                $mtuStatus = "OK"
                $mtuMessage = "1472-byte ICMP payload with Don't Fragment succeeded."
            } else {
                $small = Invoke-PingProbe -HostName ([string]$target.Host) -TimeoutMs 1400 -PayloadBytes 1200 -DontFragment $true
                if ($small.Success) {
                    $mtuStatus = "WARN"
                    $mtuMessage = "1472-byte DF probe failed ($($mtu.Status)), but 1200-byte DF probe succeeded. Path MTU may be below 1500."
                } else {
                    $mtuStatus = "WARN"
                    $mtuMessage = "DF MTU probes failed or ICMP is filtered (1472=$($mtu.Status), 1200=$($small.Status))."
                }
            }
        }

        $summary = @()
        if ($dnsStatus -eq "FAIL") { $summary += "Fix DNS resolution before testing route or firewall behavior." }
        if ($gatewayStatus -ne "OK") { $summary += "Gateway did not confirm local egress; verify adapter, DHCP/static gateway, VLAN, or WiFi association." }
        if ($routeStatus -ne "OK" -and $portStatus -ne "OK") { $summary += "No positive route or TCP signal was observed; check upstream routing and firewall policy." }
        if ($portStatus -eq "FAIL") { $summary += "The target resolved, but TCP port $($target.Port) did not open; check host firewall, service binding, or intermediate filtering." }
        if ($mtuStatus -eq "WARN") { $summary += "MTU result is inconclusive or degraded; compare VPN, tunnel, and interface MTU settings if large transfers fail." }
        if ($summary.Count -eq 0) { $summary += "Core checks passed for this target." }

        return [pscustomobject]@{
            DisplayTarget = [string]$target.DisplayTarget
            Host = [string]$target.Host
            Port = [int]$target.Port
            CheckedAt = (Get-Date).ToString("o")
            DnsStatus = $dnsStatus
            DnsMessage = $dnsMessage
            Addresses = @($addresses)
            GatewayStatus = $gatewayStatus
            GatewayMessage = $gatewayMessage
            RouteStatus = $routeStatus
            RouteMessage = $routeMessage
            PortStatus = $portStatus
            PortMessage = $portMessage
            MtuStatus = $mtuStatus
            MtuMessage = $mtuMessage
            Summary = @($summary)
        }
    }).AddArgument($targetInfo) | Out-Null

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-ReachabilityWizard' -State @{ Run = $script:DiagOutputRun }
}

function Complete-PortScan {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:PortScanRunning = $false
    $script:btnPortScan.IsEnabled = $true
    $script:btnPortScan.Content = Get-UiString -Key "button.portScan.idle" -DefaultValue "Port Scan"

    $isCurrent = $State.Run -eq $script:DiagOutputRun
    if ($ErrorMessage) {
        if ($isCurrent) { Set-DiagResult "Port scan failed: $ErrorMessage" }
        Write-OperationLog -Action "Port scan" -Result "Failed" -Detail $ErrorMessage
        Update-Status "Port scan failed: $ErrorMessage" -Type Error
        return
    }

    $scan = @($Result)[0]
    $open = @($scan.Results)
    if ($isCurrent) {
        Set-DiagResult (Format-PortScanRows -Results $open -Target $State.Target -TargetCount $State.TargetCount -Ports $State.Ports -ElapsedMs $scan.ElapsedMs)
    }
    Write-OperationLog -Action "Port scan" -Result "Succeeded" -Detail "Target=$($State.Target); Open=$($open.Count); DurationMs=$($scan.ElapsedMs)"
    Update-Status "Port scan complete: $($open.Count) open on $($State.Target)"
}

function Invoke-PortScan {
    if ($script:PortScanRunning) { return }

    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    try {
        $targets = @(Get-PortScanTargetList -Target $target)
        $ports = @(Get-DefaultPortScanPorts -TargetCount $targets.Count)
        $scanCount = $targets.Count * $ports.Count
        if ($scanCount -gt 1024) {
            throw "Port scan is capped at 1024 TCP probes; narrow the CIDR target."
        }
    } catch {
        Update-Status "Port scan rejected: $($_.Exception.Message)" -Type Error
        Show-MessageBox -Message $_.Exception.Message -Title "Port Scan" -Icon Warning
        return
    }

    $script:PortScanRunning = $true
    $script:btnPortScan.IsEnabled = $false
    $script:btnPortScan.Content = Get-UiString -Key "button.portScan.running" -DefaultValue "Scanning..."
    Set-DiagOutput "Scanning $($targets.Count) target(s) across $($ports.Count) TCP port(s)..."
    Update-Status "Running port scan..."
    Write-OperationLog -Action "Port scan" -Result "Started" -Detail "Target=$target; Targets=$($targets.Count); Ports=$($ports -join ',')"

    $ps = [PowerShell]::Create()
    $ps.AddScript({
        param($scanTargets, $scanPorts, $timeoutMs)

        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $pending = New-Object System.Collections.ArrayList
        $open = @()

        foreach ($scanTarget in @($scanTargets)) {
            foreach ($scanPort in @($scanPorts)) {
                $client = New-Object System.Net.Sockets.TcpClient
                $probeWatch = [System.Diagnostics.Stopwatch]::StartNew()
                try {
                    $async = $client.BeginConnect([string]$scanTarget, [int]$scanPort, $null, $null)
                    [void]$pending.Add([pscustomobject]@{
                        Target = [string]$scanTarget
                        Port = [int]$scanPort
                        Client = $client
                        Async = $async
                        Watch = $probeWatch
                    })
                } catch {
                    $client.Close()
                }
            }
        }

        while ($pending.Count -gt 0) {
            for ($i = $pending.Count - 1; $i -ge 0; $i--) {
                $probe = $pending[$i]
                if ($probe.Async.IsCompleted) {
                    try {
                        $probe.Client.EndConnect($probe.Async)
                        if ($probe.Client.Connected) {
                            $open += [pscustomobject]@{
                                Target = $probe.Target
                                Port = $probe.Port
                                Status = "Open"
                                LatencyMs = [math]::Max(0, [int]$probe.Watch.ElapsedMilliseconds)
                            }
                        }
                    } catch {
                        [void]$_.Exception.Message
                    } finally {
                        $probe.Client.Close()
                        $pending.RemoveAt($i)
                    }
                } elseif ($probe.Watch.ElapsedMilliseconds -ge $timeoutMs) {
                    $probe.Client.Close()
                    $pending.RemoveAt($i)
                }
            }
            Start-Sleep -Milliseconds 25
        }

        $stopwatch.Stop()
        return [pscustomobject]@{
            Results = @($open)
            ElapsedMs = [int]$stopwatch.ElapsedMilliseconds
        }
    }).AddArgument($targets).AddArgument($ports).AddArgument(700) | Out-Null

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-PortScan' -State @{ Target = $target; TargetCount = $targets.Count; Ports = $ports; Run = $script:DiagOutputRun }
}

function Get-AdapterStaticRouteRows {
    param($Adapter)

    if ($null -eq $Adapter) { return @() }
    return @(Get-NetRoute -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue |
        Where-Object { Test-ManualRouteRow -Route $_ } |
        Sort-Object AddressFamily, DestinationPrefix, NextHop |
        ForEach-Object {
            [pscustomobject]@{
                InterfaceIndex = $_.InterfaceIndex
                DestinationPrefix = $_.DestinationPrefix
                NextHop = $_.NextHop
                RouteMetric = $_.RouteMetric
                AddressFamily = [string]$_.AddressFamily
            }
        })
}

function Refresh-StaticRouteList {
    param([switch]$ShowOutput)

    $adapter = Get-SelectedAdapter
    if ($script:lstStaticRoutes) { $script:lstStaticRoutes.Items.Clear() }

    if ($null -eq $adapter) {
        if ($script:txtStaticRouteStatus) { $script:txtStaticRouteStatus.Text = Get-UiString -Key "message.selectAdapterRoutes" -DefaultValue "Select an adapter to view manual static routes." }
        return
    }

    try {
        $routes = @(Get-AdapterStaticRouteRows -Adapter $adapter)
        foreach ($route in $routes) {
            $metric = if ($null -ne $route.RouteMetric) { [string]$route.RouteMetric } else { "--" }
            $item = New-Object System.Windows.Controls.ListBoxItem
            $item.Content = "$($route.DestinationPrefix) -> $($route.NextHop) | metric $metric | $($route.AddressFamily)"
            $item.Tag = $route
            [void]$script:lstStaticRoutes.Items.Add($item)
        }

        if ($script:txtStaticRouteStatus) {
            $script:txtStaticRouteStatus.Text = "Manual static routes for $($adapter.Name): $($routes.Count)."
        }
        if ($ShowOutput) { Set-DiagOutput (Format-StaticRouteRows -Routes $routes) }
    } catch {
        if ($script:txtStaticRouteStatus) { $script:txtStaticRouteStatus.Text = "Route refresh failed: $($_.Exception.Message)" }
        Write-OperationLog -Action "Refresh static routes" -Result "Failed" -Detail $_.Exception.Message
    }
}

function Add-StaticRoute {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $target = Get-StaticRouteTarget -DestinationPrefix $script:txtRouteDestination.Text -NextHop $script:txtRouteNextHop.Text -MetricText $script:txtRouteMetric.Text
    if (-not $target.IsValid) {
        Show-MessageBox -Message $target.Message -Title "Static Route" -Icon Warning
        Update-Status $target.Message -Type Error
        return
    }

    $success = Invoke-NetworkMutation -Adapter $adapter -ActionName "Add static route" -OfferTimedRevert -ScriptBlock {
        $routeParams = @{
            InterfaceIndex = $adapter.ifIndex
            DestinationPrefix = $target.DestinationPrefix
            NextHop = $target.NextHop
            ErrorAction = "Stop"
        }
        if ($null -ne $target.RouteMetric) {
            $routeParams.RouteMetric = [int]$target.RouteMetric
        }
        New-NetRoute @routeParams | Out-Null
    } -Quiet

    if ($success) {
        Update-Status "Static route added: $($target.DestinationPrefix) via $($target.NextHop)" -Type Success
        Write-OperationLog -Action "Add static route" -Result "Succeeded" -Detail "Adapter=$($adapter.Name); Prefix=$($target.DestinationPrefix); NextHop=$($target.NextHop)"
        Refresh-StaticRouteList -ShowOutput
    }
}

function Remove-SelectedStaticRoute {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }
    if ($null -eq $script:lstStaticRoutes.SelectedItem) {
        Show-MessageBox -Message "Select a static route to remove." -Title "Static Route" -Icon Warning
        return
    }

    $route = $script:lstStaticRoutes.SelectedItem.Tag
    $confirm = Show-MessageBox -Message "Remove static route '$($route.DestinationPrefix) via $($route.NextHop)'?" -Title "Confirm Route Removal" -Buttons YesNo -Icon Question
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    $success = Invoke-NetworkMutation -Adapter $adapter -ActionName "Remove static route" -OfferTimedRevert -ScriptBlock {
        Remove-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix $route.DestinationPrefix -NextHop $route.NextHop -Confirm:$false -ErrorAction Stop
    } -Quiet

    if ($success) {
        Update-Status "Static route removed: $($route.DestinationPrefix) via $($route.NextHop)" -Type Success
        Write-OperationLog -Action "Remove static route" -Result "Succeeded" -Detail "Adapter=$($adapter.Name); Prefix=$($route.DestinationPrefix); NextHop=$($route.NextHop)"
        Refresh-StaticRouteList -ShowOutput
    }
}

function Update-HostsGroupList {
    if (-not $script:HostsGroups) { $script:HostsGroups = @() }
    if ($script:lstHostsGroups) { $script:lstHostsGroups.Items.Clear() }

    foreach ($group in @($script:HostsGroups)) {
        $entries = @($group.Entries)
        $state = if ([bool]$group.Enabled) { "enabled" } else { "disabled" }
        $item = New-Object System.Windows.Controls.ListBoxItem
        $item.Content = "[$state] $($group.Name) - $($entries.Count) entr$(if ($entries.Count -eq 1) { 'y' } else { 'ies' })"
        $item.Tag = $group
        [void]$script:lstHostsGroups.Items.Add($item)
    }

    if ($script:txtHostsStatus) {
        $script:txtHostsStatus.Text = "NetForge-managed hosts groups loaded: $(@($script:HostsGroups).Count). Apply Hosts writes the marked section only."
    }
    if ($script:txtDiagOutput) {
        Set-DiagOutput (Format-HostsGroupRows -Groups @($script:HostsGroups))
    }
}

function Refresh-HostsGroups {
    try {
        $script:HostsGroups = @(ConvertFrom-HostsManagedSection -Text (Get-HostsFileContent -Path (Get-HostsFilePath)).Text)
        Update-HostsGroupList
        Update-Status "Hosts groups refreshed" -Type Success
        Write-OperationLog -Action "Refresh hosts groups" -Result "Succeeded" -Detail "Groups=$(@($script:HostsGroups).Count)"
    } catch {
        Update-Status "Hosts refresh failed: $($_.Exception.Message)" -Type Error
        if ($script:txtHostsStatus) { $script:txtHostsStatus.Text = "Hosts refresh failed: $($_.Exception.Message)" }
        Write-OperationLog -Action "Refresh hosts groups" -Result "Failed" -Detail $_.Exception.Message
    }
}

function Add-HostsEntry {
    if (-not $script:HostsGroups) { $script:HostsGroups = @() }

    $target = Get-HostsEntryTarget -GroupName $script:txtHostsGroupName.Text -Address $script:txtHostsAddress.Text -HostNames $script:txtHostsNames.Text
    if (-not $target.IsValid) {
        Show-MessageBox -Message $target.Message -Title "Hosts Entry" -Icon Warning
        Update-Status $target.Message -Type Error
        return
    }

    $limits = Get-HostsManagedSectionLimits
    $currentGroups = @($script:HostsGroups)
    $currentEntryCount = @($currentGroups | ForEach-Object { @($_.Entries) }).Count
    if ($currentEntryCount -ge $limits.MaxTotalEntries) {
        $message = "Managed hosts data is limited to $($limits.MaxTotalEntries) total entries."
        Show-MessageBox -Message $message -Title "Hosts Entry Limit" -Icon Warning
        Update-Status $message -Type Error
        return
    }

    $group = @($currentGroups | Where-Object { ([string]$_.Name).Equals($target.GroupName, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1)
    if ($group.Count -eq 0) {
        if ($currentGroups.Count -ge $limits.MaxGroups) {
            $message = "Managed hosts data is limited to $($limits.MaxGroups) groups."
            Show-MessageBox -Message $message -Title "Hosts Group Limit" -Icon Warning
            Update-Status $message -Type Error
            return
        }
        $newGroup = [pscustomobject]@{
            Name = $target.GroupName
            Enabled = $true
            Entries = @()
        }
        $script:HostsGroups = @($script:HostsGroups) + $newGroup
        $groupObject = $newGroup
    } else {
        $groupObject = $group[0]
        if (@($groupObject.Entries).Count -ge $limits.MaxEntriesPerGroup) {
            $message = "Hosts group '$($target.GroupName)' is limited to $($limits.MaxEntriesPerGroup) entries."
            Show-MessageBox -Message $message -Title "Hosts Entry Limit" -Icon Warning
            Update-Status $message -Type Error
            return
        }
    }

    $groupObject.Entries = @($groupObject.Entries) + [pscustomobject]@{
        Address = $target.Address
        HostNames = @($target.HostNames)
    }
    Update-HostsGroupList
    Update-Status "Hosts entry staged for group $($target.GroupName)" -Type Success
}

function Toggle-SelectedHostsGroup {
    if ($null -eq $script:lstHostsGroups.SelectedItem) {
        Show-MessageBox -Message "Select a hosts group to toggle." -Title "Hosts Group" -Icon Warning
        return
    }

    $group = $script:lstHostsGroups.SelectedItem.Tag
    $group.Enabled = -not [bool]$group.Enabled
    Update-HostsGroupList
    Update-Status "Hosts group '$($group.Name)' toggled" -Type Success
}

function Remove-SelectedHostsGroup {
    if ($null -eq $script:lstHostsGroups.SelectedItem) {
        Show-MessageBox -Message "Select a hosts group to remove." -Title "Hosts Group" -Icon Warning
        return
    }

    $group = $script:lstHostsGroups.SelectedItem.Tag
    $script:HostsGroups = @($script:HostsGroups | Where-Object { -not ([string]$_.Name).Equals([string]$group.Name, [System.StringComparison]::OrdinalIgnoreCase) })
    Update-HostsGroupList
    Update-Status "Hosts group '$($group.Name)' removed from staged changes" -Type Success
}

function Save-HostsGroups {
    $groupCount = @($script:HostsGroups).Count
    $confirm = Show-MessageBox -Message "Write $groupCount hosts group(s) to the system hosts file?`n$([System.IO.Path]::Combine($env:WinDir, 'System32\drivers\etc\hosts'))`n`nA backup will be created before changes are applied." -Title "Confirm Hosts File Update" -Buttons YesNo -Icon Question
    if ($confirm -ne [System.Windows.MessageBoxResult]::Yes) { return }

    try {
        $path = Get-HostsFilePath
        $current = Get-HostsFileContent -Path $path

        $backupDir = Join-Path $script:ConfigPath "HostsBackups"
        if (-not (Test-Path -LiteralPath $backupDir)) {
            New-Item -Path $backupDir -ItemType Directory -Force | Out-Null
        }
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $backupPath = Join-Path $backupDir ("hosts-{0}.bak" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
            Copy-Item -LiteralPath $path -Destination $backupPath -Force
        }

        $newText = Update-HostsManagedSection -CurrentText $current.Text -Groups @($script:HostsGroups)
        $newBytes = $current.Encoding.GetBytes($newText)
        if (-not [string]::Equals($current.Encoding.GetString($newBytes), $newText, [System.StringComparison]::Ordinal)) {
            throw "The hosts file uses an older text encoding that can't store every character in your group names. Rename those groups and try again."
        }
        $hostsDir = Split-Path -Parent $path
        $tempHostsPath = Join-Path $hostsDir "hosts.netforge.$([guid]::NewGuid().ToString('N')).tmp"
        try {
            [System.IO.File]::WriteAllBytes($tempHostsPath, $newBytes)
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                # Replacing a link would leave the file it points to unchanged, so write through it.
                $writeInPlace = [bool]([System.IO.File]::GetAttributes($path) -band [System.IO.FileAttributes]::ReparsePoint)
                try {
                    if (-not $writeInPlace) { [System.IO.File]::Replace($tempHostsPath, $path, [NullString]::Value, $true) }
                } catch [System.IO.IOException] {
                    # Another program has the file open, which rules out a swap but often not a copy.
                    $writeInPlace = $true
                }
                if ($writeInPlace) { [System.IO.File]::Copy($tempHostsPath, $path, $true) }
            } else {
                [System.IO.File]::Move($tempHostsPath, $path)
            }
        } finally {
            if (Test-Path -LiteralPath $tempHostsPath) {
                Remove-Item -LiteralPath $tempHostsPath -Force -ErrorAction SilentlyContinue
            }
        }

        $backupFiles = @(Get-ChildItem -LiteralPath $backupDir -Filter "hosts-*.bak" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        if ($backupFiles.Count -gt 20) {
            $backupFiles | Select-Object -Skip 20 | Remove-Item -Force -ErrorAction SilentlyContinue
        }

        ipconfig /flushdns | Out-Null
        Refresh-HostsGroups
        Update-Status "Hosts groups applied" -Type Success
        Write-OperationLog -Action "Apply hosts groups" -Result "Succeeded" -Detail "Groups=$(@($script:HostsGroups).Count); Path=$path"
    } catch {
        Update-Status "Hosts apply failed: $($_.Exception.Message)" -Type Error
        if ($script:txtHostsStatus) { $script:txtHostsStatus.Text = "Hosts apply failed: $($_.Exception.Message)" }
        Write-OperationLog -Action "Apply hosts groups" -Result "Failed" -Detail $_.Exception.Message
    }
}

function Get-PacketCaptureDirectory {
    return (Join-Path $script:ConfigPath "Captures")
}

function Get-PacketCaptureFileSet {
    param(
        [string]$Directory,
        [datetime]$Timestamp = (Get-Date)
    )

    $stamp = $Timestamp.ToString("yyyyMMdd-HHmmss")
    return [pscustomobject]@{
        Directory = $Directory
        EtlPath = Join-Path $Directory "netforge-capture-$stamp.etl"
        PcapPath = Join-Path $Directory "netforge-capture-$stamp.pcapng"
    }
}

function Get-PacketCaptureList {
    param([string]$Directory)

    # The .etl and .pcapng of one capture share a name, so they count as one and go together.
    if (-not (Test-Path -LiteralPath $Directory)) { return @() }
    return @(Get-ChildItem -LiteralPath $Directory -Filter "netforge-capture-*" -File |
        Where-Object { $_.Extension -in ".etl", ".pcapng" } |
        Group-Object -Property BaseName |
        Sort-Object -Property Name -Descending)
}

function Remove-OldPacketCaptures {
    param(
        [string]$Directory,
        [int]$Keep
    )

    $removed = 0
    foreach ($capture in @(Get-PacketCaptureList -Directory $Directory | Select-Object -Skip $Keep)) {
        try {
            $capture.Group | Remove-Item -Force -ErrorAction Stop
            $removed++
        } catch {
            Write-OperationLog -Action "Packet capture" -Result "CleanupFailed" -Detail $_.Exception.Message
        }
    }
    return $removed
}

function Update-PacketCaptureStorageText {
    $captures = @(Get-PacketCaptureList -Directory (Get-PacketCaptureDirectory))
    $bytes = ($captures | ForEach-Object { $_.Group } | Measure-Object -Property Length -Sum).Sum
    $label = if ($captures.Count -eq 1) { "1 capture" } else { "$($captures.Count) captures" }
    $script:txtPacketCaptureStorage.Text = "$label on disk, $(([double]$bytes / 1MB).ToString('N1')) MB"
}

function Save-PacketCaptureKeepCount {
    $text = $script:txtPacketCaptureKeep.Text.Trim()
    if ($text -notmatch '^([1-9]\d?|100)$') {
        $script:txtPacketCaptureKeep.Text = [string]$script:PacketCaptureKeepCount
        Update-Status "Enter a number of captures from 1 to 100" -Type Warning
        return
    }
    if ([int]$text -eq $script:PacketCaptureKeepCount) { return }

    try {
        Save-AppSetting -Name "PacketCaptureKeepCount" -Value ([int]$text)
        $script:PacketCaptureKeepCount = [int]$text
        Update-Status "NetForge keeps the newest $text packet captures" -Type Success
    } catch {
        Update-Status "Could not save the number of captures: $($_.Exception.Message)" -Type Error
    }
}

function Open-PacketCaptureFolder {
    try {
        $directory = Get-PacketCaptureDirectory
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }
        Update-PacketCaptureStorageText
        Start-Process -FilePath "$env:SystemRoot\explorer.exe" -ArgumentList "`"$directory`"" -ErrorAction Stop
    } catch {
        Update-Status "Could not open the capture folder: $($_.Exception.Message)" -Type Error
    }
}

function Get-PacketCaptureToolStatus {
    $pktmon = Get-Command pktmon.exe -ErrorAction SilentlyContinue
    $wireshark = Get-Command wireshark.exe -ErrorAction SilentlyContinue

    return [pscustomobject]@{
        PktmonPath = if ($pktmon) { $pktmon.Source } else { "" }
        WiresharkPath = if ($wireshark) { $wireshark.Source } else { "" }
        HasPktmon = ($null -ne $pktmon)
        HasWireshark = ($null -ne $wireshark)
    }
}

function Format-PacketCaptureSummary {
    param(
        [string]$EtlPath,
        [string]$PcapPath,
        [bool]$OpenedWireshark,
        [string[]]$StopOutput = @(),
        [string[]]$ConvertOutput = @()
    )

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Packet capture complete") | Out-Null
    $sb.AppendLine("ETL: $EtlPath") | Out-Null
    $sb.AppendLine("PCAPNG: $PcapPath") | Out-Null
    $sb.AppendLine("Wireshark: $(if ($OpenedWireshark) { 'launched' } else { 'not available or not launched' })") | Out-Null
    if ($StopOutput.Count -gt 0) {
        $sb.AppendLine("") | Out-Null
        $sb.AppendLine("pktmon stop:") | Out-Null
        foreach ($line in $StopOutput) { $sb.AppendLine([string]$line) | Out-Null }
    }
    if ($ConvertOutput.Count -gt 0) {
        $sb.AppendLine("") | Out-Null
        $sb.AppendLine("pktmon etl2pcap:") | Out-Null
        foreach ($line in $ConvertOutput) { $sb.AppendLine([string]$line) | Out-Null }
    }

    return $sb.ToString()
}

function Start-PacketCapture {
    if ($script:PacketCaptureRunning) { return }

    $tools = Get-PacketCaptureToolStatus
    if (-not $tools.HasPktmon) {
        Update-Status "Packet capture requires pktmon.exe" -Type Error
        Show-MessageBox -Message "pktmon.exe was not found on this Windows installation." -Title "Packet Capture" -Icon Error
        return
    }

    $captureDir = Get-PacketCaptureDirectory
    if (-not (Test-Path -LiteralPath $captureDir)) {
        New-Item -Path $captureDir -ItemType Directory -Force | Out-Null
    }

    $files = Get-PacketCaptureFileSet -Directory $captureDir
    $args = @("start", "--capture", "--comp", "nics", "--pkt-size", "0", "--file-name", $files.EtlPath, "--file-size", "128")
    $output = & $tools.PktmonPath @args 2>&1
    if ($LASTEXITCODE -ne 0) {
        Set-DiagOutput ($output | Out-String)
        Update-Status "Packet capture failed to start" -Type Error
        Write-OperationLog -Action "Packet capture" -Result "StartFailed" -Detail (($output | Out-String).Trim())
        return
    }

    $script:PacketCaptureRunning = $true
    $script:PacketCaptureEtlPath = $files.EtlPath
    $script:PacketCapturePcapPath = $files.PcapPath
    $script:btnPacketCapture.Content = Get-UiString -Key "button.packetCapture.stop" -DefaultValue "Stop Capture"
    # The new capture counts too, even when pktmon hasn't created its file yet.
    $keepOthers = $script:PacketCaptureKeepCount - [int](-not (Test-Path -LiteralPath $files.EtlPath))
    $removed = Remove-OldPacketCaptures -Directory $captureDir -Keep $keepOthers
    $removedText = if ($removed -gt 0) { "`nDeleted $removed older capture$(if ($removed -ne 1) { 's' }) to keep the newest $($script:PacketCaptureKeepCount)." } else { "" }
    Update-PacketCaptureStorageText
    Set-DiagOutput "Packet capture running on NIC components.`nETL: $($files.EtlPath)`nClick Stop Capture to convert to PCAPNG.$removedText"
    Update-Status "Packet capture running"
    Write-OperationLog -Action "Packet capture" -Result "Started" -Detail "ETL=$($files.EtlPath); OldCapturesDeleted=$removed"
}

function Stop-PacketCapture {
    param([switch]$OpenWireshark)

    if (-not $script:PacketCaptureRunning) { return }

    $tools = Get-PacketCaptureToolStatus
    $script:PacketCaptureRunning = $false
    $script:btnPacketCapture.Content = Get-UiString -Key "button.packetCapture.start" -DefaultValue "Start Capture"

    $stopOutput = @()
    $convertOutput = @()
    $openedWireshark = $false
    try {
        $stopOutput = @(& $tools.PktmonPath stop 2>&1)
        $convertOutput = @(& $tools.PktmonPath etl2pcap $script:PacketCaptureEtlPath --out $script:PacketCapturePcapPath 2>&1)
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $script:PacketCapturePcapPath -PathType Leaf)) {
            throw "pktmon conversion did not produce $($script:PacketCapturePcapPath)."
        }

        if ($OpenWireshark -and $tools.HasWireshark) {
            Start-Process -FilePath $tools.WiresharkPath -ArgumentList ('"{0}"' -f $script:PacketCapturePcapPath)
            $openedWireshark = $true
        }

        Set-DiagOutput (Format-PacketCaptureSummary -EtlPath $script:PacketCaptureEtlPath -PcapPath $script:PacketCapturePcapPath -OpenedWireshark:$openedWireshark -StopOutput $stopOutput -ConvertOutput $convertOutput)
        Update-Status "Packet capture saved to $($script:PacketCapturePcapPath)" -Type Success
        Write-OperationLog -Action "Packet capture" -Result "Succeeded" -Detail "PCAPNG=$($script:PacketCapturePcapPath); Wireshark=$openedWireshark"
    } catch {
        Set-DiagOutput "Packet capture stop/convert failed: $($_.Exception.Message)`n`n$($stopOutput | Out-String)`n$($convertOutput | Out-String)"
        Update-Status "Packet capture conversion failed" -Type Error
        Write-OperationLog -Action "Packet capture" -Result "Failed" -Detail $_.Exception.Message
    }
    Update-PacketCaptureStorageText
}

function Toggle-PacketCapture {
    if ($script:PacketCaptureRunning) {
        Stop-PacketCapture -OpenWireshark
    } else {
        Start-PacketCapture
    }
}

function Test-CableDiagnosticPropertyName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    return ($Name -match '(?i)(cable|sfp|ddm|dom|optic|optical|transceiver|module|temperature|laser|rx\s*power|tx\s*power|fec|duplex|media\s*type|link\s*speed)')
}

function Get-CableDiagnosticData {
    param($Adapter)

    if ($null -eq $Adapter) {
        throw "Select an adapter before running cable diagnostics."
    }

    $driverProperties = @()
    try {
        $driverProperties = @(Get-NetAdapterAdvancedProperty -Name $Adapter.Name -ErrorAction Stop | Where-Object {
            (Test-CableDiagnosticPropertyName -Name $_.DisplayName) -or (Test-CableDiagnosticPropertyName -Name $_.RegistryKeyword)
        } | ForEach-Object {
            [pscustomobject]@{
                Name = [string]$_.DisplayName
                Value = [string]$_.DisplayValue
                Keyword = [string]$_.RegistryKeyword
            }
        })
    } catch {
        $driverProperties = @([pscustomobject]@{ Name = "Advanced properties"; Value = "Unavailable: $($_.Exception.Message)"; Keyword = "" })
    }

    $hardwareInfo = $null
    try {
        $hardwareInfo = Get-NetAdapterHardwareInfo -Name $Adapter.Name -ErrorAction Stop
    } catch {
        $hardwareInfo = $null
    }

    $statistics = $null
    try {
        $statistics = Get-NetAdapterStatistics -Name $Adapter.Name -ErrorAction Stop
    } catch {
        $statistics = $null
    }

    return [pscustomobject]@{
        AdapterName = [string]$Adapter.Name
        InterfaceDescription = [string]$Adapter.InterfaceDescription
        Status = [string]$Adapter.Status
        LinkSpeed = [string]$Adapter.LinkSpeed
        MacAddress = [string]$Adapter.MacAddress
        DriverProperties = @($driverProperties)
        HardwareInfo = $hardwareInfo
        Statistics = $statistics
    }
}

function Format-CableDiagnosticReport {
    param([pscustomobject]$Data)

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Cable / transceiver diagnostics") | Out-Null
    $sb.AppendLine("=" * 32) | Out-Null
    $sb.AppendLine("Adapter: $($Data.AdapterName)") | Out-Null
    $sb.AppendLine("Description: $($Data.InterfaceDescription)") | Out-Null
    $sb.AppendLine("Status: $($Data.Status)") | Out-Null
    $sb.AppendLine("Link Speed: $($Data.LinkSpeed)") | Out-Null
    $sb.AppendLine("MAC: $($Data.MacAddress)") | Out-Null
    $sb.AppendLine("") | Out-Null

    if ($Data.HardwareInfo) {
        $sb.AppendLine("Hardware") | Out-Null
        $sb.AppendLine("--------") | Out-Null
        foreach ($propertyName in @("InterfaceDescription", "BusType", "DeviceType", "NumaNode", "PcieLinkSpeed", "PcieLinkWidth", "Version")) {
            $property = $Data.HardwareInfo.PSObject.Properties[$propertyName]
            if ($property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                $sb.AppendLine(("{0}: {1}" -f $propertyName, $property.Value)) | Out-Null
            }
        }
        $sb.AppendLine("") | Out-Null
    }

    if ($Data.Statistics) {
        $sb.AppendLine("Counters") | Out-Null
        $sb.AppendLine("--------") | Out-Null
        foreach ($propertyName in @("ReceivedBytes", "SentBytes", "ReceivedUnicastPackets", "SentUnicastPackets", "ReceivedDiscardedPackets", "OutboundDiscardedPackets", "ReceivedPacketErrors", "OutboundPacketErrors")) {
            $property = $Data.Statistics.PSObject.Properties[$propertyName]
            if ($property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                $sb.AppendLine(("{0}: {1}" -f $propertyName, $property.Value)) | Out-Null
            }
        }
        $sb.AppendLine("") | Out-Null
    }

    $visibleProperties = @($Data.DriverProperties | Where-Object { -not ([string]$_.Name).StartsWith("Advanced properties") })
    $sb.AppendLine("Cable / SFP / DDM driver properties") | Out-Null
    $sb.AppendLine("-----------------------------------") | Out-Null
    if ($visibleProperties.Count -eq 0) {
        $sb.AppendLine("No cable, SFP, DDM, DOM, or optical telemetry properties are exposed by this adapter driver.") | Out-Null
    } else {
        foreach ($property in $visibleProperties) {
            $name = if ([string]::IsNullOrWhiteSpace($property.Name)) { $property.Keyword } else { $property.Name }
            $sb.AppendLine(("{0}: {1}" -f $name, $property.Value)) | Out-Null
        }
    }

    $unavailable = @($Data.DriverProperties | Where-Object { ([string]$_.Name).StartsWith("Advanced properties") })
    if ($unavailable.Count -gt 0) {
        $sb.AppendLine("") | Out-Null
        foreach ($item in $unavailable) { $sb.AppendLine($item.Value) | Out-Null }
    }

    return $sb.ToString()
}

function Invoke-CableDiagnostics {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    try {
        $data = Get-CableDiagnosticData -Adapter $adapter
        Set-DiagOutput (Format-CableDiagnosticReport -Data $data)
        Update-Status "Cable diagnostics complete"
        Write-OperationLog -Action "Cable diagnostics" -Result "Succeeded" -Detail "Adapter=$($adapter.Name); Properties=$(@($data.DriverProperties).Count)"
    } catch {
        Set-DiagOutput "Cable diagnostics failed: $($_.Exception.Message)"
        Update-Status "Cable diagnostics failed" -Type Error
        Write-OperationLog -Action "Cable diagnostics" -Result "Failed" -Detail $_.Exception.Message
    }
}

function Invoke-Nslookup {
    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter a target address." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    Update-Status "Running NSLookup for $target..."
    Start-CommandWork -Command { param($lookupTarget) nslookup $lookupTarget } -ArgumentList @($target) -TimeoutSeconds 60 -State @{
        Buttons = @($script:btnNslookup)
        RunningText = "Running NSLookup for $target...`n"
        SuccessMessage = "NSLookup complete"
        ErrorFormat = "Error: {0}"
    }
}

function Complete-RdapLookup {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    if ($State.Run -ne $script:DiagOutputRun) { return }
    $lookup = @($Result)[0]
    if ($ErrorMessage -or -not $lookup -or -not $lookup.Success) {
        $reason = if ($ErrorMessage) { $ErrorMessage } elseif ($lookup -and $lookup.Error) { $lookup.Error } else { "No response." }
        Set-DiagResult "RDAP lookup failed: $reason"
        Write-OperationLog -Action "RdapLookup" -Result "Error" -Detail $reason
        Update-Status "RDAP lookup failed" -Type Error
        return
    }

    Set-DiagResult (Format-RdapLookupReport -QueryAddress $State.Address -RdapResponse $lookup.Data)
    Write-OperationLog -Action "RdapLookup" -Result "Info" -Detail "address=$($State.Address)"
    Update-Status "RDAP lookup complete" -Type Success
}

function Invoke-RdapLookup {
    $target = $script:txtPingTarget.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($target)) {
        Show-MessageBox -Message "Please enter an IP address for RDAP lookup." -Title "No Target" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $target)) {
        Show-MessageBox -Message "Target contains invalid characters. Use only letters, digits, dots, colons, hyphens, or brackets." -Title "Invalid Target" -Icon Warning
        return
    }

    if (-not $script:RdapLookupEnabled) {
        Set-DiagOutput (Get-UiString -Key "message.rdapLookupOff" -DefaultValue "RDAP lookup is off in the endpoint policy on the Diagnostics tab. Nothing was sent.")
        Update-Status "RDAP lookup skipped: endpoint policy disabled" -Type Warning
        return
    }

    $ipAddress = $null
    if ([System.Net.IPAddress]::TryParse($target, [ref]$ipAddress)) {
        $lookupAddress = $target
    } else {
        try {
            $resolved = [System.Net.Dns]::GetHostAddresses($target) | Select-Object -First 1
            $lookupAddress = $resolved.ToString()
        } catch {
            Set-DiagOutput "Could not resolve '$target' to an IP address."
            Update-Status "RDAP lookup: DNS resolution failed" -Type Error
            return
        }
    }

    Set-DiagOutput "Looking up RDAP data for $lookupAddress..."
    Update-Status "RDAP lookup for $lookupAddress..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($Address, $AppVersion)
        try {
            [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
            $headers = @{ "User-Agent" = "NetForge/$AppVersion" }

            $bootstrapUrl = if ($Address -match ':') {
                "https://data.iana.org/rdap/ipv6.json"
            } else {
                "https://data.iana.org/rdap/ipv4.json"
            }
            $bootstrap = Invoke-RestMethod -Uri $bootstrapUrl -Headers $headers -TimeoutSec 10 -ErrorAction Stop

            $rdapEndpoint = $null
            foreach ($service in $bootstrap.services) {
                foreach ($cidr in $service[0]) {
                    $parts = $cidr -split '/'
                    if ($parts.Count -ne 2) { continue }
                    $netAddr = $null
                    $prefixLen = 0
                    if (-not [System.Net.IPAddress]::TryParse($parts[0], [ref]$netAddr)) { continue }
                    if (-not [int]::TryParse($parts[1], [ref]$prefixLen)) { continue }
                    $parsed = [System.Net.IPAddress]::Parse($Address)
                    if ($netAddr.AddressFamily -ne $parsed.AddressFamily) { continue }

                    $ipBytes = $parsed.GetAddressBytes()
                    $netBytes = $netAddr.GetAddressBytes()
                    $fullBytes = [Math]::Floor($prefixLen / 8)
                    $remainBits = $prefixLen % 8
                    $match = $true
                    for ($i = 0; $i -lt $fullBytes -and $i -lt $netBytes.Count; $i++) {
                        if ($ipBytes[$i] -ne $netBytes[$i]) { $match = $false; break }
                    }
                    if ($match -and $remainBits -gt 0 -and $fullBytes -lt $netBytes.Count) {
                        $mask = [byte](0xFF -shl (8 - $remainBits))
                        if (($ipBytes[$fullBytes] -band $mask) -ne ($netBytes[$fullBytes] -band $mask)) { $match = $false }
                    }

                    if ($match) {
                        $candidateUrl = $service[1] | Select-Object -First 1
                        if ($candidateUrl -match '^https://') {
                            $rdapEndpoint = $candidateUrl
                        }
                        break
                    }
                }
                if ($rdapEndpoint) { break }
            }

            if (-not $rdapEndpoint) {
                return [pscustomobject]@{ Success = $false; Error = "No RDAP endpoint found for $Address."; Data = $null }
            }

            $rdapUrl = "$($rdapEndpoint.TrimEnd('/'))/ip/$Address"
            $rdapData = Invoke-RestMethod -Uri $rdapUrl -Headers $headers -TimeoutSec 15 -ErrorAction Stop

            return [pscustomobject]@{ Success = $true; Error = $null; Data = $rdapData }
        } catch {
            return [pscustomobject]@{ Success = $false; Error = $_.Exception.Message; Data = $null }
        }
    }).AddArgument($lookupAddress).AddArgument($script:AppVersion)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-RdapLookup' -State @{ Address = $lookupAddress; Run = $script:DiagOutputRun }
}

