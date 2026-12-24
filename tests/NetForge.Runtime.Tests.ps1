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

Describe 'DNS, profile and IP editors' {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-editors') -DriverPath (Join-Path $PSScriptRoot 'runtime\Editors.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
    }

    It 'fills in an encrypted-only preset and refuses to apply it as plain DNS' {
        $seen = $script:Run.Report.EncryptedPreset
        $seen.Template | Should -Be 'https://doh.libredns.gr/dns-query'
        $seen.DotHost | Should -Be 'dot.libredns.gr:853'
        $seen.UdpFallback | Should -BeFalse
        $seen.CanApply | Should -BeFalse
        $seen.Message | Should -Match '116\.202\.176\.26'
    }

    It 'refuses the same server typed in or saved in a profile' {
        $seen = $script:Run.Report.EncryptedElsewhere
        $seen.CustomCanApply | Should -BeFalse
        $seen.ProfileCanApply | Should -BeFalse
        $seen.ProfileMessage | Should -Match "^Profile 'Lab' can't be applied yet.*Not registered yet: 116\.202\.176\.26\.$"
    }

    It 'gives the UDP fallback choice back with the next ordinary preset' {
        $script:Run.Report.EncryptedElsewhere.FallbackAfterwards | Should -BeTrue
    }

    It 'warns after applying a profile with a retired DNS address, in the tray too' {
        $script:Run.Report.RetiredApply.Status | Should -Match "^Profile 'Old site' applied\. 80\.80\.80\.80 is no longer Freenom World"
        $script:Run.Report.RetiredApply.Balloon | Should -Match '80\.80\.80\.80 is no longer Freenom World'
    }

    It 'exports a full backup, or a copy without private details' {
        $seen = $script:Run.Report.ExportImport
        $seen.Full | Should -Match 'proxy01:8080'
        $seen.Shareable | Should -Not -Match '00.?11.?22|proxy01|intranet'
        ($seen.Shareable | ConvertFrom-Json).Profiles.Name | Should -Be 'Site A'
    }

    It 'shows what an import will do and saves nothing until Import is clicked' {
        $seen = $script:Run.Report.ExportImport
        $seen.PreviewVisible | Should -Be 'Visible'
        $seen.PreviewText | Should -Match '^incoming\.json: 1 to import, 1 already here, 1 rejected\.'
        $seen.FilesBefore | Should -Be 'Site_A.json'
        $seen.FilesCancelled | Should -Be 'Site_A.json'
        $seen.FilesAfter | Should -Be 'Site_A.json, Site_B.json, Zz_broken.json'
        $seen.PreviewAfter | Should -Be 'Collapsed'
        $seen.Status | Should -Be 'Imported 1 profile(s), skipped 2'
        $seen.Diagnostics | Should -Match 'Zz_broken\.json'
    }

    It 'reports an unreadable profile file once, and keeps the name of an import out of the status text' {
        $script:Run.Report.NothingNew.AfterRefresh | Should -Be 'a later result'
        $script:Run.Report.NothingNew.Status | Should -Be 'Nothing to import: 0 to import, 1 already here, 0 rejected. See the diagnostics output.'
    }

    It 'reads the DHCP setting of a disabled adapter in the details panel' {
        $script:Run.Report.DetailsDhcpTrue.Shown | Should -Be 'Yes'
        $script:Run.Report.DetailsDhcpFalse.Shown | Should -Be 'No'
    }

    It 'warns when the selected profile uses a retired DNS address' {
        $script:Run.Report.RetiredDns.Visible | Should -BeTrue
        $script:Run.Report.RetiredDns.Warning | Should -Match '^80\.80\.80\.80 is no longer Freenom World'
        $script:Run.Report.CurrentDns.Visible | Should -BeFalse
        $script:Run.Report.RetiredDnsUnused.Visible | Should -BeFalse
    }

    It 'shows <Address>/<Prefix> via <Gateway> after switching to <Case>' -ForEach @(
        @{ Case = 'SameAdapter'; Address = '10.10.10.5'; Prefix = '24'; Subnet = '255.255.255.0'; Gateway = '10.10.10.1'; Dhcp = $false }
        @{ Case = 'NoAddressDhcp'; Address = ''; Prefix = ''; Subnet = ''; Gateway = ''; Dhcp = $true }
        @{ Case = 'NoAddressStatic'; Address = ''; Prefix = ''; Subnet = ''; Gateway = ''; Dhcp = $false }
        @{ Case = 'DisabledDhcp'; Address = ''; Prefix = ''; Subnet = ''; Gateway = ''; Dhcp = $true }
        @{ Case = 'DisabledStatic'; Address = ''; Prefix = ''; Subnet = ''; Gateway = ''; Dhcp = $false }
        @{ Case = 'NoGateway'; Address = '192.168.50.7'; Prefix = '16'; Subnet = '255.255.0.0'; Gateway = ''; Dhcp = $true }
        @{ Case = 'NothingSelected'; Address = ''; Prefix = ''; Subnet = ''; Gateway = ''; Dhcp = $false }
    ) {
        $seen = $script:Run.Report.$Case
        $seen.Address | Should -BeExactly $Address
        $seen.Prefix | Should -BeExactly $Prefix
        $seen.Subnet | Should -BeExactly $Subnet
        $seen.Gateway | Should -BeExactly $Gateway
        $seen.Dhcp | Should -Be $Dhcp
        $seen.Static | Should -Be (-not $Dhcp)
    }

    It 'reads the adapter again exactly once <Case>' -ForEach @(
        @{ Case = 'AfterRestore' }
        @{ Case = 'AfterProfileApply' }
        @{ Case = 'AfterIPApply' }
    ) {
        $script:Run.Report.$Case.Refreshes | Should -Be 1 -Because $script:Run.Report.$Case.Status
    }
}

Describe 'Late results, worker errors and closing' {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-lifecycle') -DriverPath (Join-Path $PSScriptRoot 'runtime\Lifecycle.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
    }

    It "reports a worker's own error text" {
        $script:Run.Report.Worker.Thrown | Should -Be 'gone'
    }

    It 'stops a worker that runs past its limit' {
        $script:Run.Report.Worker.Hung | Should -Be 'Timed out after 1 seconds.'
    }

    It 'keeps the newer result when an older tool finishes later' {
        $script:Run.Report.Overtaken.TraceShown | Should -BeTrue
        $script:Run.Report.Overtaken.Output | Should -Not -Match 'TTL='
        $script:Run.Report.Overtaken.Status | Should -BeLike 'Traceroute complete*'
    }

    It 'lets no late result replace a newer lookup, and shows the trace again when it stops' {
        $seen = $script:Run.Report.LateTools
        $seen.TraceStarted | Should -BeTrue
        $seen.AllDone | Should -BeTrue
        $seen.Overwrites | Should -BeNullOrEmpty
        $seen.AfterStop | Should -Match '(?s)^stand-in lookup.*Cycle: [2-9].*127\.0\.0\.1'
    }

    It 'keeps the table of a stopped trace below a ping that finishes later' {
        $script:Run.Report.StoppedTrace.TableShown | Should -BeTrue
        $script:Run.Report.StoppedTrace.AfterPing | Should -Match '(?s)TTL=.*Cycle: \d'
    }

    It 'shows a late DNS health result in its own panel only' {
        $seen = $script:Run.Report.LateHealth
        $seen.Output | Should -Be 'newer lookup'
        $seen.Current | Should -Match 'current health'
        $seen.Panel | Should -Be 'current health'
        $seen.ImportIsNewer | Should -BeTrue
    }

    It 'leaves the output box alone when an adapter is selected, and lists its routes on request' {
        $script:Run.Report.Routes.AfterSelecting | Should -Be 'newer lookup'
        $script:Run.Report.Routes.AfterRefresh | Should -Not -Match 'newer lookup'
    }

    It 'subscribes to network changes when an earlier run left its subscriptions behind' {
        $script:Run.Report.Resubscribe.Subscribed | Should -BeTrue
        $script:Run.Report.Resubscribe.Subscribers | Should -Be 2
    }

    It 'lists a new adapter and keeps the selection, typed values and status text' {
        $seen = $script:Run.Report.AdapterAdded
        $seen.Appeared | Should -BeTrue
        $seen.Reads | Should -Be 1
        $seen.Shown | Should -Be 'Office Disconnected, Spare Up, USB Up'
        $seen.Selected | Should -Be 'Office'
        $seen.Address | Should -Be '10.20.30.4'
        $seen.Status | Should -Be 'Disconnected'
        $seen.StatusBar | Should -Not -Match 'Found 3'
        $seen.AutoApply | Should -BeNullOrEmpty
    }

    It 'selects no other adapter when the selected one is unplugged' {
        $seen = $script:Run.Report.AdapterRemoved
        $seen.Disappeared | Should -BeTrue
        $seen.Shown | Should -Be 'Spare Up, USB Up'
        $seen.Selected | Should -BeNullOrEmpty
        $seen.Address | Should -BeNullOrEmpty
    }

    It "never picks another adapter for the app guard, and picks the chosen one again when it's back" {
        $script:Run.Report.GuardAdapter.WhileGone | Should -BeNullOrEmpty
        $script:Run.Report.GuardAdapter.AfterReturn | Should -Be 'Office'
    }

    It 'gives up on a public IP server that never answers' {
        $script:Run.Report.SilentLookup.Shown | Should -Be 'Error'
        $script:Run.Report.SilentLookup.Seconds | Should -BeLessThan 12
    }

    It 'leaves no Wi-Fi password file behind when it closes' {
        $script:Run.Report.Closing.WifiFileLeft | Should -BeFalse
    }

    It 'forgets the last Wi-Fi network before it checks auto-apply rules' {
        $script:Run.Report.WlanCache.Seen | Should -BeNullOrEmpty
    }

    It 'turns the adapter back on when the window closes during a restart' {
        $script:Run.Report.Closing.Restarting | Should -BeTrue
        $script:Run.Report.Closing.Adapter | Should -Be 'disabled, enabled'
    }

    It 'leaves no process behind when the window closes during a stalled speed test and public IP lookup' {
        $script:Run.Report.Closing.SpeedTestConnected | Should -BeTrue
        $script:Run.Report.Closing.LookupConnected | Should -BeTrue
        # An empty PowerShell process needs up to 12 seconds to end on a busy PC. The stalled one took over 100.
        ($script:Run.EndedAt - [long]$script:Run.Report.Closing.ClosedAt) / 1e7 | Should -BeLessThan 30
    }
}

Describe 'Diagnostics archive' {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-diagnostics') -DriverPath (Join-Path $PSScriptRoot 'runtime\Diagnostics.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
    }

    It 'holds none of the private values, in any file or file name' {
        $script:Run.Report.PrivacyTrue.Leaks | Should -BeNullOrEmpty
        $script:Run.Report.PrivacyTrue.Names | Should -Contain 'Profiles/profile-01.json'
        $script:Run.Report.PrivacyTrue.Profiles | Should -Be 4
    }

    It 'has only JSON that parses, with the network details still in it' {
        $script:Run.Report.PrivacyTrue.BadJson | Should -BeNullOrEmpty
        $script:Run.Report.PrivacyTrue.Address | Should -Be '10.0.0.5'
    }

    It 'copies files as they are when redaction is off' {
        $script:Run.Report.PrivacyFalse.Names | Should -Contain 'Profiles/Plant floor.json'
        $script:Run.Report.PrivacyFalse.Leaks | Should -Contain 'Profiles/Garbage place.json: garbage-secret'
    }
}

Describe 'DNS benchmark' {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-dns') -DriverPath (Join-Path $PSScriptRoot 'runtime\DnsTools.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
        $script:Run.Report.Benchmark.StubErrors | Should -BeNullOrEmpty
        $script:Rows = @($script:Run.Report.Benchmark.Lines | Select-Object -Skip 4 | Where-Object { $_ -match '%\s+\d+$' })
    }

    It 'tests every preset in the chosen category and no others' {
        $script:Rows.Count | Should -Be 18
        @($script:Rows | Where-Object { $_ -match '^Other' }) | Should -BeNullOrEmpty
    }

    It 'names the quickest server that answered' {
        $script:Run.Report.Benchmark.Lines[-1] | Should -Match '^Fastest: Fast \('
    }

    It 'lists servers that stay silent or refuse last, as no answer' {
        $script:Rows[-2..-1] -join "`n" | Should -Match '(?s)^(Silent|Refusing)\s+no answer.*\n(Silent|Refusing)\s+no answer'
    }

    It 'says so when nothing answered' {
        $script:Run.Report.AllSilent.Output | Should -Match 'No server answered'
        $script:Run.Report.AllSilent.Output | Should -Not -Match 'Fastest'
    }
}

Describe 'Command line' {
    BeforeAll {
        $workPath = Join-Path $TestDrive 'app-cli'
        $runtimePath = Join-Path $PSScriptRoot 'runtime'
        $script:CliApp = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath $workPath -DriverPath (Join-Path $runtimePath 'Window.driver.ps1') -ExtraStubPath (Join-Path $runtimePath 'FakeAdapter.ps1')
        $script:CliConfig = Join-Path $workPath 'File\AppData\NetForge'
        New-Item -Path (Join-Path $script:CliConfig 'Profiles') -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:CliConfig 'Profiles\Plant.json') -Value (ConvertTo-Json -InputObject @{
            Name = 'Plant'; UseDHCP = $false; IPAddress = '10.0.0.77'; PrefixLength = 24; Gateway = '10.0.0.254'; UseDHCPForDNS = $false; PrimaryDNS = '10.0.0.254'
        })
    }

    It 'applies a profile with -ApplyProfile and ends without opening the window' {
        $run = Invoke-AppUnderTest -AppPath $script:CliApp -LaunchMode File -AppArguments '-ApplyProfile', 'Plant'

        $run.ExitCode | Should -Be 0 -Because $run.Console
        $run.Console | Should -Match "Applied profile 'Plant' to adapter 'Bench'"
        $run.Report | Should -BeNullOrEmpty -Because 'the window must not open'
        $state = Get-Content -LiteralPath (Join-Path $script:CliConfig 'fake-adapter.json') -Raw | ConvertFrom-Json
        @($state.Addresses.IPAddress) | Should -Be @('10.0.0.77')
        @($state.Gateways.NextHop) | Should -Be @('10.0.0.254')
        @($state.Dns) | Should -Be @('10.0.0.254')
    }
}

Describe 'Rendered window in every theme' {
    BeforeAll {
        $runtimePath = Join-Path $PSScriptRoot 'runtime'
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-render') -DriverPath (Join-Path $runtimePath 'Render.driver.ps1') -ExtraStubPath (Join-Path $runtimePath 'Showcase.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
        $script:Render = $script:Run.Report.Render
    }

    It 'draws a full, dark window in each theme, normal and compact' {
        @($script:Render.Renders).Count | Should -Be 6
        foreach ($row in $script:Render.Renders) {
            $theme, $compact, $colors, $lightShare = $row -split '\|'
            [int]$colors | Should -BeGreaterThan 40 -Because "$theme compact=$compact should draw the whole window"
            [double]$lightShare | Should -BeLessThan 0.05 -Because "$theme compact=$compact should have no large light areas"
        }
    }

    It 'shrinks controls in compact mode and puts them back afterwards' {
        $normal = @($script:Render.Sizes | Where-Object { $_ -like 'False|*' })[0] -split '\|'
        $compact = @($script:Render.Sizes | Where-Object { $_ -like 'True|*' })[0] -split '\|'
        $restored = @($script:Render.Sizes | Where-Object { $_ -like 'restored|*' })[0] -split '\|'
        [double]$compact[1] | Should -BeLessThan ([double]$normal[1])
        [double]$compact[2] | Should -BeLessThan ([double]$normal[2])
        $restored[1] | Should -Be $normal[1]
        $restored[2] | Should -Be $normal[2]
    }

    It 'names every control for screen readers, gives each a focus outline and a unique tab stop' {
        @($script:Render.MissingNames) | Should -BeNullOrEmpty
        @($script:Render.NoFocusOutline) | Should -BeNullOrEmpty
        $script:Render.UniqueTabIndexes | Should -Be $script:Render.TabIndexCount
    }
}

Describe 'Long network work leaves the window responsive' {
    BeforeAll {
        $appPath = New-AppUnderTest -RepoRoot $script:RepoRoot -WorkPath (Join-Path $TestDrive 'app-responsive') -DriverPath (Join-Path $PSScriptRoot 'runtime\Responsive.driver.ps1')
        $script:Run = Invoke-AppUnderTest -AppPath $appPath -LaunchMode File
        $script:Run.ExitCode | Should -Be 0 -Because $script:Run.Console
        $script:Responsive = $script:Run.Report.Responsive
    }

    It 'checks DNS servers that never answer without holding the window' {
        $script:Responsive.PreviewShown | Should -BeTrue
        $script:Responsive.Dialog | Should -Match 'UDP fallback state: 0 of 2'
        # Two silent servers at 900 ms each used to hold the window that long before the dialog.
        $script:Responsive.PreviewMs | Should -BeGreaterThan 1500
        $script:Responsive.ApplyReturnMs | Should -BeLessThan 300
        $script:Responsive.DnsMaxGapMs | Should -BeLessThan 1000
        $script:Responsive.ButtonOffDuringCheck | Should -BeTrue
        $script:Responsive.ApplyButtonBack | Should -BeTrue
    }

    It 'releases and renews in the background and reports a renew that failed' {
        $script:Responsive.ReleaseReturnMs | Should -BeLessThan 300
        $script:Responsive.ReleaseMaxGapMs | Should -BeLessThan 1000
        $script:Responsive.ReleaseButtonsOff | Should -BeTrue
        $script:Responsive.ReleaseDone | Should -BeTrue
        $script:Responsive.ReleaseStatus | Should -Be 'IP released on Test adapter'
        $script:Responsive.ReleaseOutput | Should -Match 'Released Test adapter'
        $script:Responsive.ReleaseRefreshes | Should -Be 1
        $script:Responsive.RenewDone | Should -BeTrue
        $script:Responsive.RenewStatus | Should -Match '^Error renewing IP: An error occurred while renewing interface Test adapter'
    }
}
