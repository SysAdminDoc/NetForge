# Long network work has to leave the window free: the DNS apply preview against resolvers that never
# answer, and an IP release and renew whose stand-in ipconfig takes a while.

$silentScript = {
    param($Address)
    $listener = New-Object System.Net.Sockets.UdpClient((New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($Address), 53)))
    $sender = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
    while ($true) { [void]$listener.Receive([ref]$sender) }
}
foreach ($address in '127.0.0.31', '127.0.0.32') {
    $worker = [PowerShell]::Create()
    [void]$worker.AddScript($silentScript).AddArgument($address)
    [void]$worker.BeginInvoke()
}
Start-Sleep -Milliseconds 500

$script:ResponsiveAdapter = [pscustomobject]@{ Name = 'Test adapter'; ifIndex = 999999; Status = 'Up'; MacAddress = '00-00-5E-00-53-01' }
function Get-SelectedAdapter { return $script:ResponsiveAdapter }
function Get-AdapterDnsServerSummary { param($Adapter) return @() }
function Get-LeftoverIPv6DnsList { param($Adapter, $Servers) return @() }
function Update-AdapterDisplay { $script:DisplayRefreshes++ }

$script:WorkerPrelude += @'

function ipconfig {
    Start-Sleep -Milliseconds 1500
    if ($args[0] -eq '/renew') {
        $global:LASTEXITCODE = 1
        'An error occurred while renewing interface Test adapter : unable to contact your DHCP server. Request has timed out.'
        return
    }
    $global:LASTEXITCODE = 0
    'Windows IP Configuration'
    "Released $($args[1])"
}
'@

# The longest stretch the UI thread went without running a 10 ms timer.
$script:Gaps = @{ Last = $null; Max = 0.0; Watch = [System.Diagnostics.Stopwatch]::StartNew() }
$gapTimer = New-Object System.Windows.Threading.DispatcherTimer
$gapTimer.Interval = [TimeSpan]::FromMilliseconds(10)
$gapTimer.Add_Tick({
    $now = $script:Gaps.Watch.Elapsed.TotalMilliseconds
    if ($null -ne $script:Gaps.Last) { $script:Gaps.Max = [math]::Max($script:Gaps.Max, $now - $script:Gaps.Last) }
    $script:Gaps.Last = $now
})
$gapTimer.Start()
[void](Wait-AppCondition -TimeoutSeconds 1 -Condition { $false })

# --- DNS apply preview against two resolvers that never answer ---
$script:rbDnsCustom.IsChecked = $true
$script:txtDnsPrimary.Text = '127.0.0.31'
$script:txtDnsSecondary.Text = '127.0.0.32'
$script:TestMessages.Clear()
$script:Gaps.Max = 0.0
$callWatch = [System.Diagnostics.Stopwatch]::StartNew()
Apply-DNSConfiguration
$applyReturnMs = $callWatch.ElapsedMilliseconds
$buttonOffDuringCheck = -not $script:btnApplyDns.IsEnabled
$previewShown = Wait-AppCondition -TimeoutSeconds 15 -Condition { @($script:TestMessages | Where-Object { $_ -like 'Confirm|Apply DNS configuration*' }).Count -gt 0 }
$previewMs = $callWatch.ElapsedMilliseconds
$dnsMaxGap = $script:Gaps.Max
$dialog = [string](@($script:TestMessages | Where-Object { $_ -like 'Confirm|*' }) | Select-Object -Last 1)

# --- Release, then a renew that fails ---
$script:DisplayRefreshes = 0
$script:Gaps.Max = 0.0
$callWatch.Restart()
Invoke-ReleaseIP
$releaseReturnMs = $callWatch.ElapsedMilliseconds
$releaseButtonsOff = (-not $script:btnReleaseIP.IsEnabled) -and (-not $script:btnRenewIP.IsEnabled)
$releaseDone = Wait-AppCondition -TimeoutSeconds 15 -Condition { $script:btnReleaseIP.IsEnabled }
$releaseMaxGap = $script:Gaps.Max
$releaseStatus = $script:txtStatusBar.Text
$releaseOutput = $script:txtDiagOutput.Text
$releaseRefreshes = $script:DisplayRefreshes

Invoke-RenewIP
$renewDone = Wait-AppCondition -TimeoutSeconds 15 -Condition { $script:btnRenewIP.IsEnabled }
$renewStatus = $script:txtStatusBar.Text
$gapTimer.Stop()

Add-TestResult -Name 'Responsive' -Data @{
    ApplyReturnMs = [int]$applyReturnMs
    ButtonOffDuringCheck = $buttonOffDuringCheck
    PreviewShown = $previewShown
    PreviewMs = [int]$previewMs
    DnsMaxGapMs = [int]$dnsMaxGap
    Dialog = $dialog
    ApplyButtonBack = [bool]$script:btnApplyDns.IsEnabled
    ReleaseReturnMs = [int]$releaseReturnMs
    ReleaseButtonsOff = $releaseButtonsOff
    ReleaseDone = $releaseDone
    ReleaseMaxGapMs = [int]$releaseMaxGap
    ReleaseStatus = $releaseStatus
    ReleaseOutput = $releaseOutput
    ReleaseRefreshes = $releaseRefreshes
    RenewDone = $renewDone
    RenewStatus = $renewStatus
}

# The silent resolvers sit in a blocking receive, so end the process instead of waiting for them.
[Environment]::Exit(0)
