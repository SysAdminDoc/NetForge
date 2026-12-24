# Dot-sourced into the app's script scope before the event wiring. Nothing here may open a
# window, change this PC's network settings or reach the internet.

$script:TestMessages = New-Object System.Collections.ArrayList
$script:TestReport = [ordered]@{}

# Every web request in this process, background runspaces included, goes to a closed local port.
[System.Net.WebRequest]::DefaultWebProxy = New-Object System.Net.WebProxy('http://127.0.0.1:9', $false)

function Show-MessageBox {
    param($Message, $Title, $Buttons, $Icon)
    [void]$script:TestMessages.Add("$Title|$Message")
    return [System.Windows.MessageBoxResult]::No
}

function Initialize-SystemTray { }
function Remove-SystemTray { }
function Show-TrayBalloon { param($Title, $Message, $Icon) }
function Get-PublicIpEndpointList { return @('https://127.0.0.1:9/ip') }
function Resolve-SpeedTestEndpoint { param($Endpoint) return [pscustomobject]@{ Name = 'Local'; Url = 'https://127.0.0.1:9/down' } }
function Invoke-AppRoutingPolicyRepair { param($Trigger) return $true }

foreach ($blockedCommand in @(
    'New-NetIPAddress', 'Remove-NetIPAddress', 'Set-NetIPAddress', 'Set-NetIPInterface',
    'New-NetRoute', 'Remove-NetRoute', 'Set-DnsClientServerAddress', 'Set-NetConnectionProfile',
    'Disable-NetAdapter', 'Enable-NetAdapter', 'Restart-NetAdapter',
    'New-NetFirewallRule', 'Remove-NetFirewallRule', 'ipconfig'
)) {
    Set-Item -Path "function:script:$blockedCommand" -Value ([scriptblock]::Create("throw 'Blocked in tests: $blockedCommand'"))
}

# Workers never see the stand-ins above, so the app runs this text first in each one it starts for
# a command, a firewall step or the DNS apply preview.
$script:WorkerPrelude = (@('ipconfig', 'netsh', 'Enable-NetAdapter', 'Disable-NetAdapter', 'Restart-NetAdapter') | ForEach-Object {
    "function $_ { throw 'Blocked in tests: $_' }"
}) -join "`n"

function Wait-AppCondition {
    param([scriptblock]$Condition, [int]$TimeoutSeconds = 30)

    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $poll = New-Object System.Windows.Threading.DispatcherTimer
    $poll.Interval = [TimeSpan]::FromMilliseconds(50)
    $poll.Tag = @{ Frame = $frame; Condition = $Condition; Met = $false; Watch = [System.Diagnostics.Stopwatch]::StartNew(); Limit = $TimeoutSeconds }
    $poll.Add_Tick({
        param($source, $eventInfo)
        $wait = $source.Tag
        $wait.Met = [bool](& $wait.Condition)
        if ($wait.Met -or $wait.Watch.Elapsed.TotalSeconds -gt $wait.Limit) {
            $source.Stop()
            $wait.Frame.Continue = $false
        }
    })
    $poll.Start()
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    return $poll.Tag.Met
}

function Invoke-ButtonClick {
    param($Button)
    $Button.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
}

function Get-TextBlockText {
    param($TextBlock)
    return (New-Object System.Windows.Documents.TextRange($TextBlock.ContentStart, $TextBlock.ContentEnd)).Text
}

function Add-TestResult {
    param([string]$Name, [hashtable]$Data)
    $Data.Messages = @($script:TestMessages.ToArray())
    $script:TestMessages.Clear()
    $script:TestReport[$Name] = $Data
    [System.IO.File]::WriteAllText($env:NETFORGE_TEST_REPORT, (ConvertTo-Json -InputObject $script:TestReport -Depth 5))
}
