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

function Write-NetForgeText {
    param(
        [string]$Path,
        [string]$Text
    )

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text.Replace("`r`n", "`n"), $encoding)
}
