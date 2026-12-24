# ============================================================================
# CLEANUP ON WINDOW CLOSE
# ============================================================================
$window.Add_Closing({
    $script:ContinuousPingRunning = $false
    if ($script:ContinuousPingTimer) {
        $script:ContinuousPingTimer.Stop()
    }
    if ($script:MtrRunning) {
        Stop-MtrTrace
    }
    if ($script:PacketCaptureRunning) {
        Stop-PacketCapture
    }
    if ($script:EncryptedDnsHealthTimer) {
        $script:EncryptedDnsHealthTimer.Stop()
    }
    if ($script:EncryptedDnsHealthJob) {
        Stop-Job $script:EncryptedDnsHealthJob -ErrorAction SilentlyContinue
        Remove-Job $script:EncryptedDnsHealthJob -Force -ErrorAction SilentlyContinue
    }
    if ($script:DoqProxyProcess -and -not $script:DoqProxyProcess.HasExited) {
        Stop-Process -Id $script:DoqProxyProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if ($script:AutoProfileTimer) {
        $script:AutoProfileTimer.Stop()
    }
    if ($script:ScheduleProfileTimer) {
        $script:ScheduleProfileTimer.Stop()
    }
    # A countdown still running is left to the scheduled task, which undoes the change on time.
    if ($script:TimedRevertTimer) {
        $script:TimedRevertTimer.Stop()
    }
    # Ending the process now could leave an adapter disabled, a Wi-Fi password in the temp folder or a
    # webhook message unsent, so finish those out of sight.
    $closeWait = [System.Diagnostics.Stopwatch]::StartNew()
    while (@($script:WorkToFinish | Where-Object { -not $_.Handle.IsCompleted -and $closeWait.Elapsed.TotalSeconds -lt $_.FinishOnCloseSeconds }).Count -gt 0) {
        $window.Hide()
        Start-Sleep -Milliseconds 100
    }
    Remove-WifiProfileFiles
    if ($script:RdpRestoreSnapshot) {
        [void](Invoke-RdpProfileRevert -Reason "app close")
    }
    Stop-RdpMonitor
    Unregister-NetworkChangeAutoApply
    Remove-SystemTray
    $script:ConnStatusTimer.Stop()
})

