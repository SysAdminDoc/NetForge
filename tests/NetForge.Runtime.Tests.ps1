# These tests run the real script and pump its dispatcher, so they cover what a click ends up
# showing. NetForge.Tests.ps1 covers single functions.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'runtime\AppHarness.ps1')
}

Describe 'Background tools, started by <LaunchMode>' -ForEach @(
    @{ LaunchMode = 'File' }
    @{ LaunchMode = 'CallOperator' }
) {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive "app-$LaunchMode") -DriverPath (Join-Path $PSScriptRoot 'runtime\BackgroundTools.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode $LaunchMode
    }

    It 'finishes without an unexpected error' {
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
        $script:Run.Report | Should -Not -BeNullOrEmpty -Because $script:Run.Console
        $messages = @($script:Run.Report.PSObject.Properties | ForEach-Object { $_.Value.Messages })
        @($messages | Where-Object { $_ -like 'NetForge Error*' }) | Should -BeNullOrEmpty
    }

    It 'refreshes the status bar three times in a row' {
        $script:Run.Report.StatusBar.Refreshes | Should -Be 3
        $script:Run.Report.StatusBar.Running | Should -BeFalse
    }

    It 'shows a result for <Tool> and hands the button back' -ForEach @(
        @{ Tool = 'DiagPing'; Shows = 'Seq 10 : \d+ms'; Status = 'Ping test complete' }
        @{ Tool = 'LatencyHistogram'; Shows = '127\.0\.0\.1'; Status = 'Latency histogram complete' }
        @{ Tool = 'ContinuousPing'; Shows = '(?s)#1 Reply from 127\.0\.0\.1.*#2 Reply'; Status = 'Continuous ping stopped' }
        @{ Tool = 'SpeedTest'; Shows = '^ERR$'; Status = 'Speed test failed' }
        @{ Tool = 'DnsLookup'; Shows = '127\.0\.0\.1'; Status = 'DNS lookup complete' }
        @{ Tool = 'ReleaseCheck'; Shows = '^Release check failed: '; Status = 'Release check failed' }
        @{ Tool = 'PublicIP'; Shows = '^Error$'; Status = '' }
        @{ Tool = 'DiscordWebhook'; Shows = '^Discord webhook failed: '; Status = '' }
        @{ Tool = 'DnsBenchmark'; Shows = '(?s)Loopback A.*Loopback B|Loopback B.*Loopback A'; Status = 'DNS benchmark complete' }
        @{ Tool = 'Ping'; Shows = 'TTL='; Status = 'Ping complete' }
        @{ Tool = 'Traceroute'; Shows = '\s1\s.*ms'; Status = 'Traceroute complete' }
        @{ Tool = 'Mtr'; Shows = '(?s)Cycle: 2.*127\.0\.0\.1'; Status = 'MTR trace stopped' }
        @{ Tool = 'Reachability'; Shows = '127\.0\.0\.1 in \d+ ms|answered ICMP'; Status = 'Reachability wizard complete' }
        @{ Tool = 'PortScan'; Shows = '127\.0\.0\.1'; Status = 'Port scan complete' }
        @{ Tool = 'Rdap'; Shows = '^RDAP lookup failed: '; Status = 'RDAP lookup failed' }
        @{ Tool = 'WifiScan'; Shows = '^scan shown$'; Status = '' }
        @{ Tool = 'WifiConnect'; Shows = 'WiFi connect failed: '; Status = '' }
        @{ Tool = 'WifiDisconnect'; Shows = 'WiFi disconnect failed: '; Status = '' }
        @{ Tool = 'MacApply'; Shows = 'MAC override failed: (?!An adapter restart)'; Status = '' }
        @{ Tool = 'MacRevert'; Shows = 'MAC revert failed: (?!An adapter restart)'; Status = '' }
    ) {
        $seen = $script:Run.Report.$Tool
        $seen | Should -Not -BeNullOrEmpty
        $seen.Output | Should -Match $Shows
        $seen.Status | Should -BeLike "$Status*"
        $seen.ButtonEnabled | Should -BeTrue
        $seen.Running | Should -BeFalse
    }

    It 'runs the tray item that was clicked' {
        $script:Run.Report.Tray.Output | Should -Be 'open, dns:Loopback B:127.0.0.2, profile:Plant floor'
    }

    It 'checks auto-apply rules when Windows reports a network change' {
        $script:Run.Report.NetworkChange.Output | Should -Match '^NetworkAddressChanged'
    }
}
