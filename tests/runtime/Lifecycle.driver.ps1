# Covers what the tool-by-tool driver doesn't: a result that arrives late, a worker that throws or
# hangs, a second subscription, and closing the window while work is running.

function Save-WorkResult { param($Result, [string]$ErrorMessage, [hashtable]$State) $script:WorkError = $ErrorMessage }

function Get-WorkError {
    param([string]$WorkerScript, [int]$TimeoutSeconds)

    $script:WorkError = $null
    Start-BackgroundWork -PowerShell ([PowerShell]::Create().AddScript($WorkerScript)) -OnCompleted 'Save-WorkResult' -TimeoutSeconds $TimeoutSeconds
    [void](Wait-AppCondition -TimeoutSeconds 20 -Condition { $null -ne $script:WorkError })
    return $script:WorkError
}

Add-TestResult -Name 'Worker' -Data @{
    Thrown = Get-WorkError -WorkerScript 'throw "gone"' -TimeoutSeconds 0
    Hung = Get-WorkError -WorkerScript 'Start-Sleep -Seconds 60' -TimeoutSeconds 1
}

# Four pings take three seconds. A trace to the same address is done well before that.
$script:txtPingTarget.Text = '127.0.0.1'
Invoke-ButtonClick $script:btnPing
Invoke-ButtonClick $script:btnTraceroute
$traceShown = Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:txtStatusBar.Text -like 'Traceroute complete*' }
[void](Wait-AppCondition -TimeoutSeconds 6 -Condition { $script:txtDiagOutput.Text -match 'TTL=' })
Add-TestResult -Name 'Overtaken' -Data @{ TraceShown = $traceShown; Output = $script:txtDiagOutput.Text; Status = $script:txtStatusBar.Text }

# A trace keeps running behind the other tools, and four tools finish after a lookup has shown its
# result. The lookup is a stand-in, so nothing asks a real DNS server.
function nslookup { return 'stand-in lookup' }
Invoke-ButtonClick $script:btnMtrTrace
$traceStarted = Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:txtDiagOutput.Text -match 'Cycle: 1' }
$script:LateResults = New-Object System.Collections.ArrayList
Invoke-ButtonClick $script:btnPing
Invoke-ButtonClick $script:btnReachabilityWizard
Invoke-ButtonClick $script:btnPortScan
Invoke-ButtonClick $script:btnNslookup
$allDone = Wait-AppCondition -TimeoutSeconds 30 -Condition {
    if ($script:txtDiagOutput.Text -notmatch '^stand-in lookup') { [void]$script:LateResults.Add($script:txtDiagOutput.Text) }
    $script:MtrOutput -match 'Cycle: [2-9]' -and $script:btnReachabilityWizard.IsEnabled -and $script:btnPortScan.IsEnabled
}
Invoke-ButtonClick $script:btnMtrTrace
Add-TestResult -Name 'LateTools' -Data @{
    TraceStarted = $traceStarted
    AllDone = $allDone
    Overwrites = @($script:LateResults.ToArray() | Select-Object -Unique)
    AfterStop = $script:txtDiagOutput.Text
}

# A run that ended without closing its window leaves its subscriptions in the session.
$script:NetworkChangeTimer.Stop()
$script:NetworkChangeSubscribed = $false
Register-NetworkChangeAutoApply
$subscribers = @(Get-EventSubscriber | Where-Object { $_.SourceIdentifier -like 'NetForge.Network*Changed' })
Add-TestResult -Name 'Resubscribe' -Data @{ Subscribed = [bool]$script:NetworkChangeSubscribed; Subscribers = $subscribers.Count }

function Invoke-AutoApplyProfile { param($Trigger) $script:WlanCacheSeen = $script:CachedWlanInterfaceOutput }
$script:NetworkChangeTimer.Stop()
$script:WlanCacheSeen = 'not called'
$script:CachedWlanInterfaceOutput = 'SSID : previous network'
[void](New-Event -SourceIdentifier 'NetForge.NetworkAddressChanged')
Invoke-PendingNetworkChange
Add-TestResult -Name 'WlanCache' -Data @{ Seen = [string]$script:WlanCacheSeen }

# Stand-ins for the two adapter commands. The worker has its own runspace, so they have to come from
# a module on the path. The adapter name doesn't exist, in case the real ones load anyway.
$modulePath = Join-Path (Split-Path -Parent $env:NETFORGE_TEST_REPORT) 'Modules'
$adapterLog = Join-Path $modulePath 'adapter.log'
$fakeModule = New-Item -Path (Join-Path $modulePath 'NetAdapter') -ItemType Directory -Force
[System.IO.File]::WriteAllText((Join-Path $fakeModule.FullName 'NetAdapter.psm1'), @"
function Disable-NetAdapter { [CmdletBinding(SupportsShouldProcess = `$true)] param(`$Name) Add-Content -LiteralPath '$adapterLog' -Value 'disabled' }
function Enable-NetAdapter { [CmdletBinding(SupportsShouldProcess = `$true)] param(`$Name) Add-Content -LiteralPath '$adapterLog' -Value 'enabled' }
"@)
$env:PSModulePath = "$modulePath;$env:PSModulePath"
$restarting = Invoke-AdapterRestartForMac -Adapter ([pscustomobject]@{ Name = 'NetForgeTest-None'; Status = 'Up' }) -State @{ DoneText = 'Done.'; FailedText = 'Failed'; DialogText = 'Failed'; DialogTitle = 'Failed' }
[void](Wait-AppCondition -TimeoutSeconds 20 -Condition { Test-Path -LiteralPath $adapterLog })

# A server that accepts the connections of the speed test and the public IP lookup and never answers.
$silentServer = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$silentServer.Start()
function Get-PublicIpEndpointList { return @("https://127.0.0.1:$($silentServer.LocalEndpoint.Port)/ip") }
Update-PublicIP
$lookupConnected = Wait-AppCondition -TimeoutSeconds 20 -Condition { $silentServer.Pending() }
if ($lookupConnected) { $lookupClient = $silentServer.AcceptTcpClient() }
function Resolve-SpeedTestEndpoint { param($Endpoint) return [pscustomobject]@{ Name = 'Silent'; Url = "https://127.0.0.1:$($silentServer.LocalEndpoint.Port)/down" } }
Invoke-ButtonClick $script:btnSpeedTest
$connected = Wait-AppCondition -TimeoutSeconds 20 -Condition { $silentServer.Pending() }

$closeWatch = [System.Diagnostics.Stopwatch]::StartNew()
$window.Close()
Add-TestResult -Name 'Closing' -Data @{
    Restarting = [bool]$restarting
    SpeedTestConnected = $connected
    LookupConnected = $lookupConnected
    Adapter = @(Get-Content -LiteralPath $adapterLog) -join ', '
    CloseSeconds = $closeWatch.Elapsed.TotalSeconds
    ClosedAt = [DateTime]::UtcNow.Ticks
}
