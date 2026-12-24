# ============================================================================
# DNS BENCHMARK FUNCTIONS
# ============================================================================
function Format-DnsBenchmarkResult {
    param(
        [string]$Server,
        [int]$Queries,
        [int]$Successes,
        [int]$Failures,
        [double]$MinMs,
        [double]$AvgMs,
        [double]$MaxMs
    )

    $failRate = if ($Queries -gt 0) { [Math]::Round(($Failures / $Queries) * 100, 1) } else { 0 }
    return [pscustomobject]@{
        Server = $Server
        Queries = $Queries
        Successes = $Successes
        Failures = $Failures
        FailRate = $failRate
        MinMs = [Math]::Round($MinMs, 1)
        AvgMs = [Math]::Round($AvgMs, 1)
        MaxMs = [Math]::Round($MaxMs, 1)
    }
}

function Format-DnsBenchmarkReport {
    param([pscustomobject[]]$Results)

    if ($null -eq $Results -or $Results.Count -eq 0) {
        return "No benchmark results."
    }

    $lines = @()
    $lines += "DNS resolver benchmark results:"
    $lines += ""
    $lines += "{0,-20} {1,6} {2,6} {3,6} {4,8} {5,8}" -f "Server", "Min", "Avg", "Max", "Fail%", "Queries"
    $lines += "{0,-20} {1,6} {2,6} {3,6} {4,8} {5,8}" -f ("=" * 20), ("=" * 6), ("=" * 6), ("=" * 6), ("=" * 8), ("=" * 8)

    $sorted = @($Results | Sort-Object -Property @{ Expression = { $_.Successes -eq 0 } }, FailRate, AvgMs)
    foreach ($r in $sorted) {
        if ($r.Successes -eq 0) {
            $lines += "{0,-20} {1,-20} {2,8} {3,8}" -f $r.Server, "no answer", "$($r.FailRate)%", $r.Queries
        } else {
            $lines += "{0,-20} {1,5}ms {2,5}ms {3,5}ms {4,7}% {5,8}" -f $r.Server, $r.MinMs, $r.AvgMs, $r.MaxMs, $r.FailRate, $r.Queries
        }
    }

    $lines += ""
    $best = $sorted[0]
    if ($best.Successes -eq 0) {
        $lines += "No server answered. This network may block DNS to outside servers."
    } else {
        $lines += "Fastest: $($best.Server) ($($best.AvgMs) ms avg)"
    }

    return ($lines -join "`n")
}

function Complete-DnsBenchmark {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:btnDnsBenchmark.IsEnabled = $true
    if ($ErrorMessage) {
        $script:txtDnsBenchmarkOutput.Text = "Benchmark failed: $ErrorMessage"
        Update-Status "DNS benchmark failed" -Type Error
        return
    }

    $formatted = @($Result | ForEach-Object {
        Format-DnsBenchmarkResult -Server $_.Server -Queries $_.Queries -Successes $_.Successes -Failures $_.Failures -MinMs $_.MinMs -AvgMs $_.AvgMs -MaxMs $_.MaxMs
    })
    $script:txtDnsBenchmarkOutput.Text = Format-DnsBenchmarkReport -Results $formatted
    Write-OperationLog -Action "DNS benchmark" -Result "Info" -Detail "$($formatted.Count) resolvers tested"
    Update-Status "DNS benchmark complete" -Type Success
}

function Invoke-DnsBenchmark {
    if (-not $script:DnsBenchmarkEnabled) {
        $script:txtDnsBenchmarkOutput.Text = Get-UiString -Key "message.dnsBenchmarkOff" -DefaultValue "DNS benchmark is off in the endpoint policy on the Diagnostics tab. No resolver was queried."
        Update-Status "DNS benchmark skipped: endpoint policy disabled" -Type Warning
        return
    }

    $category = if ($script:cmbDnsCategory.SelectedItem) { [string]$script:cmbDnsCategory.SelectedItem.Content } else { "All Categories" }
    $servers = @()
    foreach ($key in $script:DnsPresets.Keys) {
        $preset = $script:DnsPresets[$key]
        if ($category -ne "All Categories" -and $preset.Category -ne $category) { continue }
        # The benchmark sends plain DNS queries, which encrypted-only services don't offer.
        if ($preset.Primary -and $preset.Primary -ne "DHCP" -and @($preset.Capabilities) -notcontains "encrypted-only") {
            $servers += [pscustomobject]@{ Name = $key; Address = $preset.Primary }
        }
    }

    if ($servers.Count -eq 0) {
        $script:txtDnsBenchmarkOutput.Text = "No DNS resolver addresses to benchmark."
        Update-Status "DNS benchmark: no resolvers" -Type Warning
        return
    }

    $script:btnDnsBenchmark.IsEnabled = $false
    $script:txtDnsBenchmarkOutput.Text = "Benchmarking $($servers.Count) resolvers..."
    Update-Status "DNS benchmark running..."

    $benchScript = {
        param($ServerList, $QueryCount)

        function ConvertTo-DnsQueryMessage {
            $id = [byte[]]@(0xAB, 0xCD)
            $flags = [byte[]]@(0x01, 0x00)
            $counts = [byte[]]@(0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00)
            $name = [byte[]]@(0x07) + [System.Text.Encoding]::ASCII.GetBytes("example") + [byte[]]@(0x03) + [System.Text.Encoding]::ASCII.GetBytes("com") + [byte[]]@(0x00)
            $qtype = [byte[]]@(0x00, 0x01)
            $qclass = [byte[]]@(0x00, 0x01)
            return $id + $flags + $counts + $name + $qtype + $qclass
        }

        function New-DnsQueryClient {
            param([string]$Address)

            $ipAddr = [System.Net.IPAddress]::Parse($Address)
            $client = New-Object System.Net.Sockets.UdpClient($ipAddr.AddressFamily)
            $client.Client.SendTimeout = 2000
            $client.Client.ReceiveTimeout = 2000
            $client.Connect((New-Object System.Net.IPEndPoint($ipAddr, 53)))
            return $client
        }

        $query = ConvertTo-DnsQueryMessage

        # Ask every server at once first, so the silent ones share one wait instead of taking turns.
        $answered = @{}
        $probeRounds = 2
        for ($round = 0; $round -lt $probeRounds; $round++) {
            $waiting = @{}
            foreach ($server in $ServerList) {
                if ($answered[$server.Name]) { continue }
                try {
                    $waiting[$server.Name] = New-DnsQueryClient -Address $server.Address
                    [void]$waiting[$server.Name].Send($query, $query.Length)
                } catch {
                    if ($waiting[$server.Name]) { $waiting[$server.Name].Dispose(); $waiting.Remove($server.Name) }
                }
            }
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            while ($waiting.Count -gt 0 -and $watch.ElapsedMilliseconds -lt 2000) {
                foreach ($name in @($waiting.Keys)) {
                    if ($waiting[$name].Available -gt 0) {
                        $answered[$name] = $true
                        $waiting[$name].Dispose()
                        $waiting.Remove($name)
                    }
                }
                Start-Sleep -Milliseconds 20
            }
            foreach ($client in $waiting.Values) { $client.Dispose() }
        }

        $results = @()
        foreach ($server in $ServerList) {
            if (-not $answered[$server.Name]) {
                $results += [pscustomobject]@{
                    Server = $server.Name
                    Queries = $probeRounds
                    Successes = 0
                    Failures = $probeRounds
                    MinMs = 0
                    AvgMs = 0
                    MaxMs = 0
                }
                continue
            }

            $latencies = @()
            $failures = 0

            for ($i = 0; $i -lt $QueryCount; $i++) {
                $client = $null
                try {
                    $client = New-DnsQueryClient -Address $server.Address
                    $remoteEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    [void]$client.Send($query, $query.Length)
                    $reply = $client.Receive([ref]$remoteEp)
                    $sw.Stop()
                    # The low four bits of byte 3 are the DNS result code. A server that refuses
                    # is quick to reply but no use as a resolver.
                    if ($reply.Length -lt 12 -or ($reply[3] -band 0x0F) -ne 0) { throw "No usable DNS answer." }
                    $latencies += $sw.Elapsed.TotalMilliseconds
                } catch {
                    $failures++
                } finally {
                    if ($client) { $client.Dispose() }
                }
            }

            if ($latencies.Count -gt 0) {
                $results += [pscustomobject]@{
                    Server = $server.Name
                    Queries = $QueryCount
                    Successes = $latencies.Count
                    Failures = $failures
                    MinMs = ($latencies | Measure-Object -Minimum).Minimum
                    AvgMs = ($latencies | Measure-Object -Average).Average
                    MaxMs = ($latencies | Measure-Object -Maximum).Maximum
                }
            } else {
                $results += [pscustomobject]@{
                    Server = $server.Name
                    Queries = $QueryCount
                    Successes = 0
                    Failures = $failures
                    MinMs = 0
                    AvgMs = 0
                    MaxMs = 0
                }
            }
        }
        return $results
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($benchScript).AddArgument($servers).AddArgument(5)
    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-DnsBenchmark' -IntervalMilliseconds 500
}

