# ============================================================================
# SPEED TEST FUNCTION
# ============================================================================
function Complete-SpeedTest {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:SpeedTestRunning = $false
    $script:btnSpeedTest.IsEnabled = $true
    $script:btnSpeedTest.Content = Get-UiString -Key "button.speedTest.idle" -DefaultValue "Speed Test"

    $info = @($Result)[0]
    if (-not $ErrorMessage -and $info.Success) {
        $script:txtSpeedDown.Text = $info.SpeedMbps.ToString()
        $script:txtSpeedSize.Text = $info.SizeMB.ToString()
        $script:txtSpeedTime.Text = $info.Seconds.ToString()
        Write-OperationLog -Action "SpeedTest" -Result "Success" -Detail "Endpoint=$($info.Endpoint); Mbps=$($info.SpeedMbps); SizeMB=$($info.SizeMB); Seconds=$($info.Seconds)"
        Update-Status ("Speed test complete: " + $info.SpeedMbps.ToString() + " Mbps") -Type Success
        return
    }

    $script:txtSpeedDown.Text = "ERR"
    $script:txtSpeedSize.Text = "--"
    $script:txtSpeedTime.Text = "--"
    $reason = if ($ErrorMessage) { $ErrorMessage } else { "Endpoint=$($info.Endpoint); $($info.Error)" }
    Write-OperationLog -Action "SpeedTest" -Result "Error" -Detail $reason
    Update-Status "Speed test failed" -Type Error
}

function Invoke-SpeedTest {
    if ($script:SpeedTestRunning) { return }
    if (-not $script:ExternalSpeedTestEnabled) {
        $script:txtSpeedDown.Text = "--"
        $script:txtSpeedSize.Text = "--"
        $script:txtSpeedTime.Text = "--"
        Set-EndpointPolicyStatus -Message "External speed test downloads are disabled. No speed-test endpoint contacted."
        Write-OperationLog -Action "SpeedTest" -Result "Skipped" -Detail "External speed test downloads disabled by endpoint policy."
        Update-Status "External speed test downloads disabled" -Type Warning
        return
    }

    $endpoint = Resolve-SpeedTestEndpoint -Endpoint $script:SpeedTestEndpoint
    if (-not (Test-HttpsEndpointUri -Uri $endpoint.Url)) {
        Update-Status "Speed test endpoint must use HTTPS" -Type Error
        Set-EndpointPolicyStatus -Message "Speed test endpoint rejected because it is not HTTPS."
        Write-OperationLog -Action "SpeedTest" -Result "Rejected" -Detail "Endpoint=$($endpoint.Url)"
        return
    }

    $script:SpeedTestRunning = $true
    $script:btnSpeedTest.IsEnabled = $false
    $script:btnSpeedTest.Content = Get-UiString -Key "button.speedTest.running" -DefaultValue "Testing..."
    Update-Status "Running speed test..."
    Set-EndpointPolicyStatus -Message "Last speed-test endpoint: $($endpoint.Url)."
    Write-OperationLog -Action "SpeedTestEndpoint" -Result "Contact" -Detail "Endpoint=$($endpoint.Url)"

    $script:txtSpeedDown.Text = "..."
    $script:txtSpeedSize.Text = "..."
    $script:txtSpeedTime.Text = "..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param(
            [string]$Url,
            [string]$AppVersion
        )

        $response = $null
        try {
            # Ends after 15 seconds without any data. A slow line that keeps sending can take longer.
            $request = [System.Net.HttpWebRequest]::Create($Url)
            $request.UserAgent = "NetForge/$AppVersion"
            $request.Timeout = 15000
            $request.ReadWriteTimeout = 15000

            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $response = $request.GetResponse()
            $data = New-Object System.IO.MemoryStream
            $response.GetResponseStream().CopyTo($data)
            $sw.Stop()

            $sizeBytes = $data.Length
            $sizeMB = [math]::Round($sizeBytes / 1MB, 2)
            $elapsed = $sw.Elapsed.TotalSeconds
            $speedMbps = [math]::Round(($sizeBytes * 8) / ($elapsed * 1000000), 2)

            return [pscustomobject]@{
                SpeedMbps = $speedMbps
                SizeMB = $sizeMB
                Seconds = [math]::Round($elapsed, 2)
                Success = $true
                Endpoint = $Url
                Error = ""
            }
        } catch {
            return [pscustomobject]@{
                Success = $false
                Error = $_.Exception.GetBaseException().Message
                Endpoint = $Url
            }
        } finally {
            if ($response) { $response.Dispose() }
        }
    }).AddArgument($endpoint.Url).AddArgument($script:AppVersion)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-SpeedTest' -IntervalMilliseconds 500
}

