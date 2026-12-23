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

# A server that accepts the speed test's connection and never answers.
$silentServer = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$silentServer.Start()
function Resolve-SpeedTestEndpoint { param($Endpoint) return [pscustomobject]@{ Name = 'Silent'; Url = "https://127.0.0.1:$($silentServer.LocalEndpoint.Port)/down" } }
Invoke-ButtonClick $script:btnSpeedTest
$connected = Wait-AppCondition -TimeoutSeconds 20 -Condition { $silentServer.Pending() }

$closeWatch = [System.Diagnostics.Stopwatch]::StartNew()
$window.Close()
Add-TestResult -Name 'Closing' -Data @{
    Restarting = [bool]$restarting
    SpeedTestConnected = $connected
    Adapter = @(Get-Content -LiteralPath $adapterLog) -join ', '
    CloseSeconds = $closeWatch.Elapsed.TotalSeconds
    ClosedAt = [DateTime]::UtcNow.Ticks
}
