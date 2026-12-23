# Runs the DNS benchmark against stand-in servers on loopback addresses.

$stubScript = {
    param($Address, $ResultCode, $DelayMilliseconds)
    $listener = New-Object System.Net.Sockets.UdpClient((New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($Address), 53)))
    $sender = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
    while ($true) {
        $message = $listener.Receive([ref]$sender)
        if ($ResultCode -lt 0) { continue }
        if ($DelayMilliseconds) { Start-Sleep -Milliseconds $DelayMilliseconds }
        $message[2] = 0x81
        $message[3] = 0x80 -bor $ResultCode
        [void]$listener.Send($message, $message.Length, $sender)
    }
}
$stubs = foreach ($stub in @('127.0.0.21', 0, 0), @('127.0.0.22', 0, 60), @('127.0.0.23', -1, 0), @('127.0.0.24', 5, 0)) {
    $worker = [PowerShell]::Create()
    [void]$worker.AddScript($stubScript).AddArgument($stub[0]).AddArgument($stub[1]).AddArgument($stub[2])
    [void]$worker.BeginInvoke()
    $worker
}
Start-Sleep -Milliseconds 500

$script:DnsPresets = [ordered]@{
    'Silent'   = @{ Primary = '127.0.0.23'; Category = 'Privacy' }
    'Refusing' = @{ Primary = '127.0.0.24'; Category = 'Privacy' }
    'Slow'     = @{ Primary = '127.0.0.22'; Category = 'Privacy' }
    'Other'    = @{ Primary = '127.0.0.21'; Category = 'Public' }
}
foreach ($number in 1..14) { $script:DnsPresets["Filler $number"] = @{ Primary = '127.0.0.22'; Category = 'Privacy' } }
$script:DnsPresets['Fast'] = @{ Primary = '127.0.0.21'; Category = 'Privacy' }
$script:cmbDnsCategory.SelectedIndex = 3

$errorsSeen = @($stubs | ForEach-Object { $_.Streams.Error.ReadAll() } | ForEach-Object { [string]$_ })
Invoke-ButtonClick $script:btnDnsBenchmark
[void](Wait-AppCondition -TimeoutSeconds 60 -Condition { $script:btnDnsBenchmark.IsEnabled })
Add-TestResult -Name 'Benchmark' -Data @{ Lines = @($script:txtDnsBenchmarkOutput.Text -split "`n"); StubErrors = $errorsSeen }

$script:DnsPresets = [ordered]@{ 'Silent' = @{ Primary = '127.0.0.23'; Category = 'Privacy' } }
Invoke-ButtonClick $script:btnDnsBenchmark
[void](Wait-AppCondition -TimeoutSeconds 60 -Condition { $script:btnDnsBenchmark.IsEnabled })
Add-TestResult -Name 'AllSilent' -Data @{ Output = $script:txtDnsBenchmarkOutput.Text }

# The stand-ins sit in a blocking receive, so end the process instead of waiting for them.
[Environment]::Exit(0)
