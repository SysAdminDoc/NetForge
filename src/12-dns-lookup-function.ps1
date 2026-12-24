# ============================================================================
# DNS LOOKUP FUNCTION
# ============================================================================
function Complete-DnsLookup {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:btnDnsLookup.IsEnabled = $true
    if ($ErrorMessage) {
        $script:txtDnsLookupOutput.Text = "DNS lookup failed: $ErrorMessage"
        Update-Status "DNS lookup failed" -Type Error
        return
    }

    $script:txtDnsLookupOutput.Text = [string]@($Result)[0]
    Update-Status "DNS lookup complete"
}

function Invoke-DnsLookup {
    $domain = $script:txtDnsLookupDomain.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($domain)) {
        Show-MessageBox -Message "Please enter a domain name." -Title "No Domain" -Icon Warning
        return
    }
    if (-not (Test-ValidDiagnosticTarget -Target $domain)) {
        Show-MessageBox -Message "Domain contains invalid characters." -Title "Invalid Domain" -Icon Warning
        return
    }

    $script:btnDnsLookup.IsEnabled = $false
    $script:txtDnsLookupOutput.Text = "Resolving $domain ..."
    Update-Status "DNS lookup for $domain..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($d)
        $sb = New-Object System.Text.StringBuilder

        try {
            # Get current DNS servers
            $dnsConfig = Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.ServerAddresses.Count -gt 0 } | Select-Object -First 1
            $dnsServer = if ($dnsConfig) { $dnsConfig.ServerAddresses -join ", " } else { "System default" }

            $sb.AppendLine("DNS Lookup: $d") | Out-Null
            $sb.AppendLine("=" * 40) | Out-Null
            $sb.AppendLine("DNS Server: $dnsServer") | Out-Null
            $sb.AppendLine("") | Out-Null

            $results = [System.Net.Dns]::GetHostAddresses($d)

            if ($results.Count -gt 0) {
                $sb.AppendLine("Resolved addresses:") | Out-Null
                foreach ($addr in $results) {
                    $type = if ($addr.AddressFamily -eq 'InterNetwork') { "A (IPv4)" } else { "AAAA (IPv6)" }
                    $sb.AppendLine("  $type : $($addr.IPAddressToString)") | Out-Null
                }
            } else {
                $sb.AppendLine("No addresses found.") | Out-Null
            }

            # Also try to get hostname info
            try {
                $hostEntry = [System.Net.Dns]::GetHostEntry($d)
                if ($hostEntry.HostName -ne $d) {
                    $sb.AppendLine("") | Out-Null
                    $sb.AppendLine("Canonical name: $($hostEntry.HostName)") | Out-Null
                }
                if ($hostEntry.Aliases.Count -gt 0) {
                    $sb.AppendLine("Aliases: $($hostEntry.Aliases -join ', ')") | Out-Null
                }
            } catch {
                $sb.AppendLine("Canonical lookup failed: $($_.Exception.Message)") | Out-Null
            }

        } catch {
            $sb.AppendLine("DNS lookup failed: $($_.Exception.Message)") | Out-Null
        }

        return $sb.ToString()
    }).AddArgument($domain)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-DnsLookup' -IntervalMilliseconds 300
}

