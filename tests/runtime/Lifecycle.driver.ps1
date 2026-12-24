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
# result. The lookup is a stand-in in its worker, so nothing asks a real DNS server.
$script:WorkerPrelude += "`nfunction nslookup { 'stand-in lookup' }"
Invoke-ButtonClick $script:btnMtrTrace
$traceStarted = Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:txtDiagOutput.Text -match 'Cycle: 1' }
$script:LateResults = New-Object System.Collections.ArrayList
Invoke-ButtonClick $script:btnPing
Invoke-ButtonClick $script:btnReachabilityWizard
Invoke-ButtonClick $script:btnPortScan
Invoke-ButtonClick $script:btnNslookup
$allDone = Wait-AppCondition -TimeoutSeconds 30 -Condition {
    # The lookup's own "Running NSLookup" line shows until its worker answers.
    if ($script:txtDiagOutput.Text -notmatch '^(stand-in lookup|Running NSLookup for )') { [void]$script:LateResults.Add($script:txtDiagOutput.Text) }
    $script:MtrOutput -match 'Cycle: [2-9]' -and $script:btnReachabilityWizard.IsEnabled -and $script:btnPortScan.IsEnabled
}
Invoke-ButtonClick $script:btnMtrTrace
Add-TestResult -Name 'LateTools' -Data @{
    TraceStarted = $traceStarted
    AllDone = $allDone
    Overwrites = @($script:LateResults.ToArray() | Select-Object -Unique)
    AfterStop = $script:txtDiagOutput.Text
}

# A trace that is stopped while a ping is still running.
Invoke-ButtonClick $script:btnMtrTrace
[void](Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:MtrOutput -match 'Cycle: 1' })
Invoke-ButtonClick $script:btnPing
Invoke-ButtonClick $script:btnMtrTrace
$tableShown = $script:txtDiagOutput.Text -match 'Cycle: \d'
[void](Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:txtDiagOutput.Text -match 'TTL=' })
Add-TestResult -Name 'StoppedTrace' -Data @{ TableShown = $tableShown; AfterPing = $script:txtDiagOutput.Text }

# A DNS health test that finishes after another tool has shown something, and a file import after both.
Set-DiagOutput 'Testing'
$healthRun = $script:DiagOutputRun
Set-DiagOutput 'newer lookup'
Update-DnsHealthOutput -Lines @('late health') -Run $healthRun
$afterHealth = $script:txtDiagOutput.Text
Update-DnsHealthOutput -Lines @('current health') -Run $script:DiagOutputRun
$currentHealth = $script:txtDiagOutput.Text
$importRun = $script:DiagOutputRun
Write-ProfileImportLog -Lines @('import log')
Add-TestResult -Name 'LateHealth' -Data @{
    Output = $afterHealth
    Panel = $script:txtEncryptedDnsHealthStatus.Text
    Current = $currentHealth
    ImportIsNewer = $script:DiagOutputRun -gt $importRun
}

# A run that ended without closing its window leaves its subscriptions in the session.
$script:NetworkChangeTimer.Stop()
$script:NetworkChangeSubscribed = $false
Register-NetworkChangeAutoApply
$subscribers = @(Get-EventSubscriber | Where-Object { $_.SourceIdentifier -like 'NetForge.Network*Changed' })
Add-TestResult -Name 'Resubscribe' -Data @{ Subscribed = [bool]$script:NetworkChangeSubscribed; Subscribers = $subscribers.Count }

# A USB adapter is plugged in and pulled out while an address for another adapter is half typed.
# Windows announces the new one a second before it lists it.
function Get-ListedAdapter {
    param([string]$Name, [string]$Status = 'Up')
    return [pscustomobject]@{ Name = $Name; InterfaceGuid = "{$Name}"; Status = $Status; InterfaceDescription = "$Name card"; Virtual = $false; ifIndex = 999999; MacAddress = '00-00-5E-00-53-01'; MediaType = '802.3'; PhysicalMediaType = '802.3' }
}
function Get-ShownAdapters { return @($script:lstAdapters.Items | ForEach-Object { "$($_.Tag.Name) $($_.Tag.Status)" }) -join ', ' }
# The startup auto-apply waits for the first status refresh, so let it finish before the stand-ins count.
[void](Wait-AppCondition -TimeoutSeconds 40 -Condition { -not $script:ConnectionStatusRefreshRunning -and -not $script:AutoApplyDeferredTrigger })
function Get-NetAdapter { $script:AdapterReads++; return $script:PluggedIn }
function Invoke-AutoApplyProfile { param($Trigger) $script:AutoApplyTriggers += "$Trigger " }
$script:AutoApplyTriggers = ''
$script:PluggedIn = @((Get-ListedAdapter 'Office'), (Get-ListedAdapter 'Spare'))
function Get-AdapterStaticRouteRows { return @() }
Refresh-AdapterList
Set-DiagOutput 'newer lookup'
$script:lstAdapters.SelectedIndex = 0
$afterSelecting = $script:txtDiagOutput.Text
Invoke-ButtonClick $script:btnRefreshStaticRoutes
Add-TestResult -Name 'Routes' -Data @{ AfterSelecting = $afterSelecting; AfterRefresh = $script:txtDiagOutput.Text }
$script:txtIPAddress.Text = '10.20.30.4'
Refresh-AppRoutingInterfaceList
$script:cmbAppRoutingInterface.SelectedIndex = 0

[void](New-Event -SourceIdentifier 'NetForge.NetworkAdapterArrival')
[void](Wait-AppCondition -TimeoutSeconds 1 -Condition { $false })
$script:AdapterReads = 0
$script:PluggedIn = @((Get-ListedAdapter 'Office' 'Disconnected'), (Get-ListedAdapter 'Spare'), (Get-ListedAdapter 'USB'))
$appeared = Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:lstAdapters.Items.Count -eq 3 }
Add-TestResult -Name 'AdapterAdded' -Data @{
    Appeared = $appeared
    Reads = $script:AdapterReads
    Shown = Get-ShownAdapters
    Selected = (Get-SelectedAdapter).Name
    Address = $script:txtIPAddress.Text
    Status = $script:txtStatus.Text
    StatusBar = $script:txtStatusBar.Text
    AutoApply = $script:AutoApplyTriggers
}

$script:PluggedIn = @((Get-ListedAdapter 'Spare'), (Get-ListedAdapter 'USB'))
[void](New-Event -SourceIdentifier 'NetForge.NetworkAdapterRemoval')
$disappeared = Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:lstAdapters.Items.Count -eq 2 }
Add-TestResult -Name 'AdapterRemoved' -Data @{ Disappeared = $disappeared; Shown = Get-ShownAdapters; Selected = [string](Get-SelectedAdapter).Name; Address = $script:txtIPAddress.Text }

$guardChoice = @(Get-SelectedAppRoutingInterfaceAlias)
$script:PluggedIn = @((Get-ListedAdapter 'Office'), (Get-ListedAdapter 'Spare'))
[void](New-Event -SourceIdentifier 'NetForge.NetworkAdapterArrival')
[void](Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:lstAdapters.Items[0].Tag.Name -eq 'Office' })
$guardChoice += Get-SelectedAppRoutingInterfaceAlias
Add-TestResult -Name 'GuardAdapter' -Data @{ WhileGone = $guardChoice[0]; AfterReturn = $guardChoice[1] }

function Invoke-AutoApplyProfile { param($Trigger) $script:WlanCacheSeen = $script:CachedWlanInterfaceState }
$script:NetworkChangeTimer.Stop()
$script:WlanCacheSeen = 'not called'
$script:CachedWlanInterfaceState = 'SSID : previous network'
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
$lookupWatch = [System.Diagnostics.Stopwatch]::StartNew()
$script:txtConnPublicIP.Text = 'waiting'
[void](Wait-AppCondition -TimeoutSeconds 20 -Condition { $script:txtConnPublicIP.Text -ne 'waiting' })
Add-TestResult -Name 'SilentLookup' -Data @{ Shown = $script:txtConnPublicIP.Text; Seconds = $lookupWatch.Elapsed.TotalSeconds }
$silentServer.AcceptTcpClient().Close()
Update-PublicIP
$lookupConnected = Wait-AppCondition -TimeoutSeconds 20 -Condition { $silentServer.Pending() }
if ($lookupConnected) { $lookupClient = $silentServer.AcceptTcpClient() }
function Resolve-SpeedTestEndpoint { param($Endpoint) return [pscustomobject]@{ Name = 'Silent'; Url = "https://127.0.0.1:$($silentServer.LocalEndpoint.Port)/down" } }
Invoke-ButtonClick $script:btnSpeedTest
$connected = Wait-AppCondition -TimeoutSeconds 20 -Condition { $silentServer.Pending() }

# What a Wi-Fi connection that never came back leaves behind.
$env:TEMP = Split-Path -Parent $env:NETFORGE_TEST_REPORT
$wifiFile = Join-Path $env:TEMP 'NetForge_WiFi_cutoff.xml'
[System.IO.File]::WriteAllText($wifiFile, '<keyMaterial>secret</keyMaterial>')

$closeWatch = [System.Diagnostics.Stopwatch]::StartNew()
$window.Close()
Add-TestResult -Name 'Closing' -Data @{
    Restarting = [bool]$restarting
    SpeedTestConnected = $connected
    LookupConnected = $lookupConnected
    WifiFileLeft = Test-Path -LiteralPath $wifiFile
    Adapter = @(Get-Content -LiteralPath $adapterLog) -join ', '
    CloseSeconds = $closeWatch.Elapsed.TotalSeconds
    ClosedAt = [DateTime]::UtcNow.Ticks
}
