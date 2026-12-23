# Drives every tool that finishes on a timer, then writes what the user would see to the report.
# Targets are loopback, closed local ports or adapters that don't exist.

$testWait = if ($env:NETFORGE_TEST_WAIT) { [int]$env:NETFORGE_TEST_WAIT } else { 40 }

# --- Status bar: three refreshes in a row ---
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { -not $script:ConnectionStatusRefreshRunning })
$refreshCount = 0
for ($i = 0; $i -lt 3; $i++) {
    $script:txtConnStatus.Text = 'stale'
    Update-ConnectionStatus
    if (Wait-AppCondition -TimeoutSeconds $testWait -Condition { -not $script:ConnectionStatusRefreshRunning -and $script:txtConnStatus.Text -ne 'stale' }) { $refreshCount++ }
}
Add-TestResult -Name 'StatusBar' -Data @{ Refreshes = $refreshCount; Running = [bool]$script:ConnectionStatusRefreshRunning }

# --- Diagnostics tab ---
$script:txtDiagPingTarget.Text = '127.0.0.1'
Invoke-ButtonClick $script:btnDiagPing
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnDiagPing.IsEnabled })
Add-TestResult -Name 'DiagPing' -Data @{ Output = $script:txtPingLog.Text; ButtonEnabled = $script:btnDiagPing.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

$script:txtLatencyHistogramSeconds.Text = '5'
Invoke-ButtonClick $script:btnLatencyHistogram
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnLatencyHistogram.IsEnabled })
Add-TestResult -Name 'LatencyHistogram' -Data @{ Output = $script:txtPingLog.Text; ButtonEnabled = $script:btnLatencyHistogram.IsEnabled; Running = [bool]$script:LatencyHistogramRunning; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnContinuousPing
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtPingLog.Inlines.Count -ge 2 })
$continuousText = Get-TextBlockText $script:txtPingLog
Invoke-ButtonClick $script:btnContinuousPing
Add-TestResult -Name 'ContinuousPing' -Data @{ Output = $continuousText; ButtonEnabled = $script:btnContinuousPing.IsEnabled; Running = [bool]$script:ContinuousPingRunning; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnSpeedTest
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnSpeedTest.IsEnabled })
Add-TestResult -Name 'SpeedTest' -Data @{ Output = $script:txtSpeedDown.Text; ButtonEnabled = $script:btnSpeedTest.IsEnabled; Running = [bool]$script:SpeedTestRunning; Status = $script:txtStatusBar.Text }

$script:txtDnsLookupDomain.Text = 'localhost'
Invoke-ButtonClick $script:btnDnsLookup
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnDnsLookup.IsEnabled })
Add-TestResult -Name 'DnsLookup' -Data @{ Output = $script:txtDnsLookupOutput.Text; ButtonEnabled = $script:btnDnsLookup.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnCheckRelease
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnCheckRelease.IsEnabled })
Add-TestResult -Name 'ReleaseCheck' -Data @{ Output = $script:txtReleaseCheckOutput.Text; ButtonEnabled = $script:btnCheckRelease.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

Update-PublicIP
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtConnPublicIP.Text -eq 'Error' })
Add-TestResult -Name 'PublicIP' -Data @{ Output = $script:txtConnPublicIP.Text; ButtonEnabled = $true; Running = $false; Status = $script:txtStatusBar.Text }

$script:DiscordWebhookEnabled = $true
$script:DiscordWebhookUrl = 'https://discord.com/api/webhooks/100000000000000000/netforge-test'
Send-DiscordProfileWebhook -ProfileData ([pscustomobject]@{ Name = 'Test profile' }) -Adapter ([pscustomobject]@{ Name = 'Test adapter' })
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtDiscordWebhookStatus.Text -notlike 'Sending*' })
Add-TestResult -Name 'DiscordWebhook' -Data @{ Output = $script:txtDiscordWebhookStatus.Text; ButtonEnabled = $true; Running = $false; Status = $script:txtStatusBar.Text }
$script:DiscordWebhookEnabled = $false

# --- DNS tab ---
$savedPresets = $script:DnsPresets
$script:DnsPresets = [ordered]@{ 'Loopback A' = @{ Primary = '127.0.0.1' }; 'Loopback B' = @{ Primary = '127.0.0.2' } }
Invoke-ButtonClick $script:btnDnsBenchmark
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnDnsBenchmark.IsEnabled })
Add-TestResult -Name 'DnsBenchmark' -Data @{ Output = $script:txtDnsBenchmarkOutput.Text; ButtonEnabled = $script:btnDnsBenchmark.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }
$script:DnsPresets = $savedPresets

# --- Network Tools tab ---
$script:txtPingTarget.Text = '127.0.0.1'
Invoke-ButtonClick $script:btnPing
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtDiagOutput.Text -match 'TTL=' })
Add-TestResult -Name 'Ping' -Data @{ Output = $script:txtDiagOutput.Text; ButtonEnabled = $script:btnPing.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnTraceroute
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtDiagOutput.Text -match '\s1\s.*ms' })
Add-TestResult -Name 'Traceroute' -Data @{ Output = $script:txtDiagOutput.Text; ButtonEnabled = $script:btnTraceroute.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnMtrTrace
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtDiagOutput.Text -match 'Cycle: 2' })
$mtrText = $script:txtDiagOutput.Text
$mtrProbeRunning = [bool]$script:MtrProbeRunning
Invoke-ButtonClick $script:btnMtrTrace
Add-TestResult -Name 'Mtr' -Data @{ Output = $mtrText; ButtonEnabled = $script:btnMtrTrace.IsEnabled; Running = ($mtrProbeRunning -or [bool]$script:MtrRunning); Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnReachabilityWizard
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnReachabilityWizard.IsEnabled })
Add-TestResult -Name 'Reachability' -Data @{ Output = $script:txtDiagOutput.Text; ButtonEnabled = $script:btnReachabilityWizard.IsEnabled; Running = [bool]$script:ReachabilityWizardRunning; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnPortScan
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnPortScan.IsEnabled })
Add-TestResult -Name 'PortScan' -Data @{ Output = $script:txtDiagOutput.Text; ButtonEnabled = $script:btnPortScan.IsEnabled; Running = [bool]$script:PortScanRunning; Status = $script:txtStatusBar.Text }

Invoke-ButtonClick $script:btnRdapLookup
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:txtDiagOutput.Text -like 'RDAP lookup*' })
Add-TestResult -Name 'Rdap' -Data @{ Output = $script:txtDiagOutput.Text; ButtonEnabled = $script:btnRdapLookup.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

# --- Wi-Fi tab. The scan only reads; names it finds stay out of the report. ---
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { -not $script:WifiScanRunning })
$script:txtWifiSpectrumOutput.Text = 'stale'
Invoke-ButtonClick $script:btnWifiRefresh
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { -not $script:WifiScanRunning })
$wifiShown = if ($script:txtWifiSpectrumOutput.Text -ne 'stale') { 'scan shown' } else { 'nothing shown' }
Add-TestResult -Name 'WifiScan' -Data @{ Output = $wifiShown; ButtonEnabled = $script:btnWifiRefresh.IsEnabled; Running = [bool]$script:WifiScanRunning; Status = '' }

$missingNetwork = [pscustomobject]@{
    SSID = 'NetForgeTest-None'; ProfileName = 'NetForgeTest-None'; HasProfile = $true; Authentication = 'Open'; Encryption = 'None'
    Signal = '50%'; RadioTypes = @(); Bands = @(); Channels = @(); BssidCount = 0
}
$script:WifiInterfaceName = 'NetForgeTest-None'
$missingItem = New-Object System.Windows.Controls.TextBlock
$missingItem.Tag = $missingNetwork
[void]$script:lstWifiNetworks.Items.Add($missingItem)
$script:lstWifiNetworks.SelectedItem = $missingItem
Invoke-ButtonClick $script:btnWifiConnect
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnWifiRefresh.IsEnabled })
Add-TestResult -Name 'WifiConnect' -Data @{ Output = $script:txtStatusBar.Text; ButtonEnabled = ($script:btnWifiRefresh.IsEnabled -and $script:btnWifiConnect.IsEnabled); Running = $false; Status = $script:txtStatusBar.Text }

$script:WifiInterfaceName = 'NetForgeTest-None'
Invoke-ButtonClick $script:btnWifiDisconnect
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnWifiDisconnect.IsEnabled })
Add-TestResult -Name 'WifiDisconnect' -Data @{ Output = $script:txtStatusBar.Text; ButtonEnabled = $script:btnWifiDisconnect.IsEnabled; Running = $false; Status = $script:txtStatusBar.Text }

# --- MAC override, twice, on an adapter that doesn't exist ---
function New-ItemProperty { }
function Remove-ItemProperty { }
function Get-SelectedAdapter { return [pscustomobject]@{ Name = 'NetForgeTest-None'; Status = 'Up'; ifIndex = 0 } }
function Get-AdapterRegistryPath { param($Adapter) return 'HKCU:\Software\NetForgeTest-None' }
$script:txtMacOverride.Text = '021122334455'
Invoke-ButtonClick $script:btnApplyMac
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnApplyMac.IsEnabled })
Add-TestResult -Name 'MacApply' -Data @{ Output = $script:txtStatusBar.Text; ButtonEnabled = $script:btnApplyMac.IsEnabled; Running = [bool]$script:MacRestartRunning; Status = $script:txtStatusBar.Text }
Invoke-ButtonClick $script:btnRevertMac
[void](Wait-AppCondition -TimeoutSeconds $testWait -Condition { $script:btnRevertMac.IsEnabled })
Add-TestResult -Name 'MacRevert' -Data @{ Output = $script:txtStatusBar.Text; ButtonEnabled = $script:btnRevertMac.IsEnabled; Running = [bool]$script:MacRestartRunning; Status = $script:txtStatusBar.Text }

# --- Tray menu clicks ---
$script:TrayCalls = New-Object System.Collections.ArrayList
function Invoke-TrayDnsPreset { param($PresetName, $PresetData) [void]$script:TrayCalls.Add("dns:$PresetName`:$($PresetData.Primary)") }
function Invoke-TrayProfile { param($ProfileData) [void]$script:TrayCalls.Add("profile:$($ProfileData.Name)") }
function Show-MainWindowFromTray { [void]$script:TrayCalls.Add('open') }
function Get-Profiles { return @([pscustomobject]@{ Name = 'Plant floor' }, [pscustomobject]@{ Name = 'Shop' }) }
$script:DnsPresets = [ordered]@{ 'Loopback A' = @{ Primary = '127.0.0.1'; Category = 'Test' }; 'Loopback B' = @{ Primary = '127.0.0.2'; Category = 'Test' } }
$script:TrayIcon = [pscustomobject]@{ ContextMenuStrip = $null }
Update-TrayMenu
$script:TrayContextMenu.Items[0].PerformClick()
$script:TrayContextMenu.Items[3].DropDownItems[0].DropDownItems[1].PerformClick()
$script:TrayContextMenu.Items[4].DropDownItems[0].PerformClick()
$script:TrayIcon = $null
$script:DnsPresets = $savedPresets
Add-TestResult -Name 'Tray' -Data @{ Output = ($script:TrayCalls -join ', '); ButtonEnabled = $true; Running = $false; Status = $script:txtStatusBar.Text }

# --- A network change, raised by .NET's own callback on a thread-pool thread. Last, because the
# old handler ended the process here. ---
$script:AutoApplyTriggers = New-Object System.Collections.ArrayList
function Invoke-AutoApplyProfile { param($Trigger) [void]$script:AutoApplyTriggers.Add($Trigger) }
Add-TestResult -Name 'NetworkChange' -Data @{ Output = 'process ended'; ButtonEnabled = $false; Running = $true; Status = '' }
$listener = [System.Net.NetworkInformation.NetworkChange].Assembly.GetType('System.Net.NetworkInformation.NetworkChange+AddressChangeListener')
$callbackMethod = $listener.GetMethod('AddressChangedCallback', [System.Reflection.BindingFlags]'Static, NonPublic')
$callback = [System.Threading.WaitOrTimerCallback][System.Delegate]::CreateDelegate([System.Threading.WaitOrTimerCallback], $callbackMethod)
# .NET passes the address families it listens on, and unboxes them before it calls a subscriber.
$families = [Enum]::Parse($listener.Assembly.GetType('System.Net.NetworkInformation.StartIPOptions'), 'Both')
$signal = New-Object System.Threading.AutoResetEvent($true)
[void][System.Threading.ThreadPool]::RegisterWaitForSingleObject($signal, $callback, $families, 5000, $true)
[void](Wait-AppCondition -TimeoutSeconds 10 -Condition { $script:AutoApplyTriggers.Count -gt 0 })
Add-TestResult -Name 'NetworkChange' -Data @{ Output = ($script:AutoApplyTriggers -join ', '); ButtonEnabled = $true; Running = $false; Status = '' }
Unregister-NetworkChangeAutoApply
