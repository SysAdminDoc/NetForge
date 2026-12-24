# ============================================================================
# CONNECTION STATUS TIMER (auto-refresh every 30 seconds)
# ============================================================================
$script:ConnStatusTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ConnStatusTimer.Interval = [TimeSpan]::FromSeconds(30)
$script:ConnStatusTimer.Add_Tick({
    Update-ConnectionStatus
})
$script:ConnStatusTimer.Start()

$script:AutoProfileTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:AutoProfileTimer.Interval = [TimeSpan]::FromMinutes(5)
$script:AutoProfileTimer.Add_Tick({
    Invoke-AutoApplyProfile -Trigger "FallbackTimer"
})
$script:AutoProfileTimer.Start()
Register-NetworkChangeAutoApply

$script:ScheduleProfileTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ScheduleProfileTimer.Interval = [TimeSpan]::FromMinutes(1)
$script:ScheduleProfileTimer.Add_Tick({
    Invoke-ScheduledProfileSwitch -Trigger "ScheduleTimer"
    Update-ProfileNextRunText
})
$script:ScheduleProfileTimer.Start()

