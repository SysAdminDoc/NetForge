# Helpers shared by Sync-DnsPresetTable.ps1, Test-DnsCatalogFreshness.ps1 and New-NetForgeReleasePackage.ps1.
# dns-providers.json is the one place to edit DNS presets; the table built into NetForge.ps1 (used when the
# catalog file is missing or fails its hash check) is generated from it.

function ConvertTo-DnsPresetLiteral {
    param([string]$Value)

    if ($Value -match '[^\x20-\x7E]') {
        throw "Catalog text must be plain ASCII to go into NetForge.ps1: '$Value'"
    }
    return '"' + ($Value -replace '([`"$])', '`$1') + '"'
}

function Get-DnsCatalogList {
    param($Value)

    return @($Value | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
}

function ConvertTo-DnsPresetTableText {
    param($Catalog)

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('$script:DnsPresets = [ordered]@{')
    foreach ($provider in @($Catalog.Providers)) {
        $ipv4 = Get-DnsCatalogList -Value $provider.IPv4
        $ipv6 = Get-DnsCatalogList -Value $provider.IPv6
        $fields = [ordered]@{
            Primary = if ($ipv4.Count -ge 1) { $ipv4[0] } else { "" }
            Secondary = if ($ipv4.Count -ge 2) { $ipv4[1] } else { "" }
            PrimaryV6 = if ($ipv6.Count -ge 1) { $ipv6[0] } else { "" }
            SecondaryV6 = if ($ipv6.Count -ge 2) { $ipv6[1] } else { "" }
            DoHTemplate = ([string]$provider.DoH).Trim()
            DoTHost = ([string]$provider.DoT).Trim()
            DoQUpstream = ([string]$provider.DoQ).Trim()
            Account = ([string]$provider.Account).Trim()
            Note = ([string]$provider.Note).Trim()
            Description = ([string]$provider.Description).Trim()
            Category = ([string]$provider.Category).Trim()
        }

        $lines.Add("    $(ConvertTo-DnsPresetLiteral -Value ([string]$provider.Name).Trim()) = @{")
        foreach ($key in $fields.Keys) {
            if ([string]::IsNullOrEmpty($fields[$key])) { continue }
            $lines.Add("        $key = $(ConvertTo-DnsPresetLiteral -Value $fields[$key])")
        }
        $capabilities = @(Get-DnsCatalogList -Value $provider.Capabilities | ForEach-Object { ConvertTo-DnsPresetLiteral -Value $_.ToLowerInvariant() })
        $lines.Add("        Capabilities = @($($capabilities -join ', '))")
        $lines.Add('    }')
    }
    $lines.Add('}')
    return ($lines -join "`n")
}

function Get-DnsPresetTableRange {
    param([string]$ScriptText)

    $marker = "`n`$script:DnsPresets = [ordered]@{"
    $start = $ScriptText.IndexOf($marker)
    if ($start -lt 0 -or $ScriptText.IndexOf($marker, $start + 1) -ge 0) {
        throw "NetForge.ps1 must hold exactly one DNS preset table."
    }
    $start++
    # Entries close with an indented brace, so the first brace alone on a line ends the table.
    $end = $ScriptText.IndexOf("`n}`n", $start)
    if ($end -lt 0) { throw "The DNS preset table in NetForge.ps1 has no closing brace." }
    return [pscustomobject]@{ Start = $start; Length = ($end + 2) - $start }
}

function Get-DnsPresetTableText {
    param([string]$ScriptText)

    $range = Get-DnsPresetTableRange -ScriptText $ScriptText
    return $ScriptText.Substring($range.Start, $range.Length)
}

function Update-DnsPresetTableText {
    param(
        [string]$ScriptText,
        $Catalog
    )

    $range = Get-DnsPresetTableRange -ScriptText $ScriptText
    $table = ConvertTo-DnsPresetTableText -Catalog $Catalog
    return $ScriptText.Substring(0, $range.Start) + $table + $ScriptText.Substring($range.Start + $range.Length)
}

function Find-DnsCatalogDuplicateAddresses {
    param($Catalog)

    $owners = @{}
    $issues = @()
    foreach ($provider in @($Catalog.Providers)) {
        $name = ([string]$provider.Name).Trim()
        $listedHere = @{}
        foreach ($address in @(Get-DnsCatalogList -Value $provider.IPv4) + @(Get-DnsCatalogList -Value $provider.IPv6)) {
            if ($address -eq 'DHCP') { continue }
            $parsed = $null
            $key = if ([System.Net.IPAddress]::TryParse($address, [ref]$parsed)) { $parsed.ToString() } else { $address.ToLowerInvariant() }
            if ($listedHere.ContainsKey($key)) {
                $issues += "$name lists $address twice."
                continue
            }
            $listedHere[$key] = $true
            if ($owners.ContainsKey($key)) {
                $issues += "$name and $($owners[$key]) share $address."
            } else {
                $owners[$key] = $name
            }
        }
    }
    return $issues
}

# Every address and encrypted endpoint the catalog offers, for Test-DnsCatalogFreshness.ps1 -Live.
function Get-DnsCatalogLiveTargets {
    param($Catalog)

    $targets = @()
    foreach ($provider in @($Catalog.Providers)) {
        $name = ([string]$provider.Name).Trim()
        # Encrypted-only services list addresses for DoH registration; plain queries to them aren't offered.
        $encryptedOnly = @(Get-DnsCatalogList -Value $provider.Capabilities) -contains 'encrypted-only'
        foreach ($address in @(Get-DnsCatalogList -Value $provider.IPv4) + @(Get-DnsCatalogList -Value $provider.IPv6)) {
            if ($address -eq 'DHCP' -or $encryptedOnly) { continue }
            $targets += [pscustomobject]@{ Provider = $name; Kind = 'UDP 53'; Target = $address }
        }
        $doh = ([string]$provider.DoH).Trim()
        if ($doh) { $targets += [pscustomobject]@{ Provider = $name; Kind = 'DoH'; Target = $doh } }
        $dot = ([string]$provider.DoT).Trim()
        if ($dot) { $targets += [pscustomobject]@{ Provider = $name; Kind = 'DoT'; Target = $dot } }
    }
    return $targets
}

# Returns "" for a usable answer to the query, or why it isn't one. NXDOMAIN still counts as an answer.
function Get-DnsResponseProblem {
    param(
        [byte[]]$Response,
        [byte[]]$Query
    )

    if ($null -eq $Response -or $Response.Length -lt 12) { return "short or empty DNS response" }
    if ($Response[0] -ne $Query[0] -or $Response[1] -ne $Query[1]) { return "answer to a different query" }
    if (($Response[2] -band 0x80) -eq 0) { return "not a DNS response" }
    $rcode = $Response[3] -band 0x0f
    switch ($rcode) {
        0 { return "" }
        3 { return "" }
        2 { return "server failure (SERVFAIL)" }
        5 { return "query refused (REFUSED)" }
        default { return "DNS error code $rcode" }
    }
}

function Invoke-DnsLiveUdpProbe {
    param(
        [string]$Server,
        [int]$TimeoutMs = 2500
    )

    $client = $null
    try {
        $ipAddress = [System.Net.IPAddress]::Parse($Server)
        $client = New-Object System.Net.Sockets.UdpClient($ipAddress.AddressFamily)
        $client.Client.ReceiveTimeout = $TimeoutMs
        $client.Connect((New-Object System.Net.IPEndPoint($ipAddress, 53)))
        $query = New-DnsQueryMessage -QueryName "example.com"
        [void]$client.Send($query, $query.Length)
        $remote = New-Object System.Net.IPEndPoint($(if ($ipAddress.AddressFamily -eq 'InterNetworkV6') { [System.Net.IPAddress]::IPv6Any } else { [System.Net.IPAddress]::Any }), 0)
        return (Get-DnsResponseProblem -Response $client.Receive([ref]$remote) -Query $query)
    } catch {
        $reason = $_.Exception.GetBaseException()
        # This PC has no route for that address family (usually no IPv6), which says nothing about the server.
        if ($reason -is [System.Net.Sockets.SocketException] -and $reason.SocketErrorCode -eq 'NetworkUnreachable') {
            return "NO-ROUTE"
        }
        return $reason.Message
    } finally {
        if ($client) { $client.Close() }
    }
}

function Wait-DnsLiveWinRtOperation {
    param($Operation, [type[]]$ResultTypes, [int]$TimeoutMs)

    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq "AsTask" -and $_.GetGenericArguments().Count -eq 2 -and $_.GetParameters().Count -eq 1
    } | Select-Object -First 1
    $task = $asTask.MakeGenericMethod($ResultTypes).Invoke($null, @($Operation))
    if (-not $task.Wait($TimeoutMs)) { throw "no answer within $([int]($TimeoutMs / 1000)) seconds" }
    return $task.Result
}

# Uses the Windows HTTP stack like NetForge's own health test: .NET Framework's HttpClient only speaks
# HTTP/1.1, and some DoH services (Quad9, UncensoredDNS) answer that with HTTP 505.
function Invoke-DnsLiveDohProbe {
    param(
        [string]$Template,
        [int]$TimeoutMs = 7000
    )

    $client = $null
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        [void][Windows.Web.Http.HttpClient, Windows.Web, ContentType = WindowsRuntime]
        [void][Windows.Web.Http.Filters.HttpBaseProtocolFilter, Windows.Web, ContentType = WindowsRuntime]
        $filter = New-Object Windows.Web.Http.Filters.HttpBaseProtocolFilter
        $filter.AllowUI = $false
        $filter.CacheControl.ReadBehavior = "NoCache"
        $client = New-Object Windows.Web.Http.HttpClient($filter)

        $query = New-DnsQueryMessage -QueryName "example.com"
        $encoded = [Convert]::ToBase64String($query).TrimEnd('=').Replace('+', '-').Replace('/', '_')
        $separator = if ($Template.Contains('?')) { '&' } else { '?' }
        $request = New-Object Windows.Web.Http.HttpRequestMessage([Windows.Web.Http.HttpMethod]::Get, [uri]"$Template${separator}dns=$encoded")
        $request.Headers.Accept.ParseAdd("application/dns-message")

        $response = Wait-DnsLiveWinRtOperation -Operation $client.SendRequestAsync($request) -ResultTypes ([Windows.Web.Http.HttpResponseMessage], [Windows.Web.Http.HttpProgress]) -TimeoutMs $TimeoutMs
        if ([int]$response.StatusCode -ne 200) { return "HTTP $([int]$response.StatusCode)" }
        $buffer = Wait-DnsLiveWinRtOperation -Operation $response.Content.ReadAsBufferAsync() -ResultTypes ([Windows.Storage.Streams.IBuffer, Windows.Storage.Streams, ContentType = WindowsRuntime], [uint64]) -TimeoutMs $TimeoutMs
        $toArray = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions].GetMethod("ToArray", [type[]]@([Windows.Storage.Streams.IBuffer]))
        return (Get-DnsResponseProblem -Response ([byte[]]$toArray.Invoke($null, @($buffer))) -Query $query)
    } catch {
        return ([string]($_.Exception.GetBaseException().Message -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)).Trim()
    } finally {
        if ($client) { $client.Dispose() }
    }
}

function Invoke-DnsLiveDotProbe {
    param(
        [string]$HostValue,
        [int]$TimeoutMs = 5000
    )

    if ($HostValue -notmatch '^(?<host>[^:\s]+)(?::(?<port>\d+))?$') { return "not a host name" }
    $hostName = $Matches.host
    $port = if ($Matches.port) { [int]$Matches.port } else { 853 }
    $tcp = $null
    $tls = $null
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $connect = $tcp.BeginConnect($hostName, $port, $null, $null)
        if (-not $connect.AsyncWaitHandle.WaitOne($TimeoutMs)) { return "no TCP connection within $([int]($TimeoutMs / 1000)) seconds" }
        $tcp.EndConnect($connect)
        $tls = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false)
        $tls.ReadTimeout = $TimeoutMs
        $tls.WriteTimeout = $TimeoutMs
        $tls.AuthenticateAsClient($hostName, $null, [System.Security.Authentication.SslProtocols]::Tls12, $true)

        $query = New-DnsQueryMessage -QueryName "example.com"
        $framed = [byte[]](@([byte](($query.Length -shr 8) -band 0xff), [byte]($query.Length -band 0xff)) + $query)
        $tls.Write($framed, 0, $framed.Length)
        $tls.Flush()

        $lengthBytes = New-Object byte[] 2
        $read = 0
        while ($read -lt 2) {
            $count = $tls.Read($lengthBytes, $read, 2 - $read)
            if ($count -le 0) { return "connection closed before an answer" }
            $read += $count
        }
        $length = ([int]$lengthBytes[0] -shl 8) -bor [int]$lengthBytes[1]
        $answer = New-Object byte[] $length
        $read = 0
        while ($read -lt $length) {
            $count = $tls.Read($answer, $read, $length - $read)
            if ($count -le 0) { return "connection closed mid-answer" }
            $read += $count
        }
        return (Get-DnsResponseProblem -Response $answer -Query $query)
    } catch {
        return $_.Exception.GetBaseException().Message
    } finally {
        if ($tls) { $tls.Dispose() }
        if ($tcp) { $tcp.Close() }
    }
}

function Invoke-DnsCatalogLiveCheck {
    param($Catalog)

    $results = @()
    foreach ($target in Get-DnsCatalogLiveTargets -Catalog $Catalog) {
        $problem = switch ($target.Kind) {
            'UDP 53' {
                # One lost UDP packet isn't a dead server, so ask twice before calling it.
                $first = Invoke-DnsLiveUdpProbe -Server $target.Target
                if ($first -and $first -ne 'NO-ROUTE') { Invoke-DnsLiveUdpProbe -Server $target.Target } else { $first }
            }
            'DoH' { Invoke-DnsLiveDohProbe -Template $target.Target }
            'DoT' { Invoke-DnsLiveDotProbe -HostValue $target.Target }
        }
        $results += [pscustomobject]@{
            Provider = $target.Provider
            Kind = $target.Kind
            Target = $target.Target
            Skipped = ([string]$problem -eq 'NO-ROUTE')
            Answered = [string]::IsNullOrEmpty([string]$problem)
            Problem = [string]$problem
        }
    }
    return $results
}

function Format-DnsCatalogLiveReport {
    param([object[]]$Results)

    $skipped = @($Results | Where-Object { $_.Skipped })
    $checked = @($Results | Where-Object { -not $_.Skipped })
    $silent = @($checked | Where-Object { -not $_.Answered })
    $lines = @("", "Live check: $($checked.Count - $silent.Count) of $($checked.Count) endpoints answered.")
    if ($skipped.Count -gt 0) {
        $lines += "Not checked: $($skipped.Count) addresses this network has no route to (usually IPv6). Run -Live from a network that has one to cover them."
    }
    if ($silent.Count -gt 0) {
        $lines += "Didn't answer ($($silent.Count)):"
        foreach ($row in $silent) {
            $lines += "  - $($row.Provider) $($row.Kind) $($row.Target): $($row.Problem)"
        }
    }
    return ($lines -join "`n")
}

function Write-NetForgeText {
    param(
        [string]$Path,
        [string]$Text
    )

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text.Replace("`r`n", "`n"), $encoding)
}
