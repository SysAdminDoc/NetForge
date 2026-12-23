# Writes a diagnostics archive from seeded profiles and logs, then looks for the seeded values in it.

Add-Type -AssemblyName System.IO.Compression.FileSystem
$secrets = @(
    'Plant floor', 'PlantWifi', '0a1b2c3d4e5f', '0A-1B-2C-3D-4E-5F', 'proxy.plant.example', 'plant.example', 'intranet-host', 'plant-nas', 'line 4'
    'Broken site', 'Garbage place', 'garbage-secret', 'VisitedCafe', 'Deleted site', 'someone', 'live-proxy', 'live-bypass', 'live-nas', 'NetForgeTest-Adapter'
    'Quebec shop', 'CodePageWifi', 'typed-host', 'VisitedLibrary'
)

$profileText = ConvertTo-Json -Depth 5 -InputObject ([ordered]@{
    SchemaVersion = 3; Name = 'Plant floor'; Description = 'Drive S is \\plant-nas\line 4, notes in "C:\Users\someone\notes.txt"'
    AutoApply = $true; MatchSSID = 'PlantWifi'; MatchGatewayMac = '0a1b2c3d4e5f'; UseDHCP = $true; UseDHCPForDNS = $true
    ConfigureProxy = $true; ProxyEnabled = $true; ProxyServer = 'proxy.plant.example:8080'; ProxyBypass = '*.plant.example;intranet-host;<local>'
    ConfigureMappedDrives = $true; MappedDrives = @(@{ DriveLetter = 'S'; RemotePath = '\\plant-nas\line 4'; Persistent = $true })
})
[System.IO.File]::WriteAllText((Join-Path $script:ProfilesPath 'Plant floor.json'), $profileText)
[System.IO.File]::WriteAllText((Join-Path $script:ProfilesPath 'Broken site.json'), '{ "Name": "Broken site", "UseDHCP": false }')
[System.IO.File]::WriteAllText((Join-Path $script:ProfilesPath 'Garbage place.json'), 'not json: garbage-secret')
# Saved by another program in this PC's code page, so it isn't valid UTF-8.
$codePageProfile = '{ "SchemaVersion": 3, "Name": "Quebec shop", "Description": "Caf' + [char]0xE9 + '", "UseDHCP": true, "UseDHCPForDNS": true, "MatchSSID": "CodePageWifi" }'
[System.IO.File]::WriteAllText((Join-Path $script:ProfilesPath 'Quebec shop.json'), $codePageProfile, [System.Text.Encoding]::Default)
Write-OperationLog -Action 'Status' -Result 'Info' -Detail 'Pinging typed-host...'
Write-OperationLog -Action 'Ping' -Result 'Failed' -Detail 'No such host is known: typed-host on VisitedLibrary, asked by CodePageWifi'
Write-OperationLog -Action 'Status' -Result 'Info' -Detail "Connection request sent for 'VisitedLibrary'."
Write-OperationLog -Action 'Profile auto-apply' -Result 'Matched' -Detail 'Trigger=Test; Profile=Plant floor; Signature=7|PlantWifi|10.0.0.1|0a1b2c3d4e5f'
Write-OperationLog -Action 'Profile auto-apply' -Result 'NoMatch' -Detail 'Trigger=Test; Signature=7|VisitedCafe|10.0.0.1|0a1b2c3d4e5f'
Write-OperationLog -Action 'Status' -Result 'Success' -Detail "Profile 'Deleted site' deleted"
Write-OperationLog -Action 'Map drive' -Result 'Failed' -Detail 'plant-nas did not answer for \\plant-nas\line 4 through intranet-host'

function Get-SelectedAdapter { return [pscustomobject]@{ Name = 'NetForgeTest-Adapter'; InterfaceDescription = 'Test NIC'; ifIndex = 7; Status = 'Up'; MacAddress = '0A-1B-2C-3D-4E-5F'; LinkSpeed = '1 Gbps' } }
function Get-AdapterNetworkSnapshot {
    param($Adapter, $Reason)
    return [pscustomobject]@{
        InterfaceAlias = $Adapter.Name; IPv4Addresses = @([pscustomobject]@{ IPAddress = '10.0.0.5'; PrefixLength = 24 })
        Environment = [pscustomobject]@{
            Proxy = [pscustomobject]@{ Enabled = $true; Server = 'live-proxy:3128'; Bypass = 'live-bypass' }
            DefaultPrinterName = '\\live-nas\Laser'
            MappedDrives = @([pscustomobject]@{ DriveLetter = 'L'; RemotePath = '\\live-nas\share'; Persistent = $true })
        }
    }
}

foreach ($privacyMode in $true, $false) {
    $archivePath = Join-Path (Split-Path -Parent $env:NETFORGE_TEST_REPORT) "Plant floor $privacyMode.zip"
    $written = Write-DiagnosticsArchive -DestinationPath $archivePath -PrivacyMode:$privacyMode
    $names = @(); $badJson = @(); $leaks = @(); $address = ''
    $archive = [System.IO.Compression.ZipFile]::OpenRead($archivePath)
    foreach ($entry in $archive.Entries) {
        $name = $entry.FullName.Replace('\', '/')
        $reader = New-Object System.IO.StreamReader($entry.Open())
        $text = $reader.ReadToEnd()
        $reader.Dispose()
        $names += $name
        $parsed = $null
        if ($name -like '*.json') { try { $parsed = $text | ConvertFrom-Json } catch { $badJson += $name } }
        if ($name -eq 'adapter-state.json') { $address = [string]$parsed.AdapterSnapshot.IPv4Addresses[0].IPAddress }
        # JSON escapes quotes and backslashes, so look at the file name and the text both ways.
        foreach ($secret in $secrets) {
            if ("$name`n$text".IndexOf($secret, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $leaks += "${name}: $secret" }
        }
    }
    $archive.Dispose()
    Add-TestResult -Name "Privacy$privacyMode" -Data @{ Names = $names; BadJson = $badJson; Leaks = $leaks; Address = $address; Profiles = $written.Profiles }
}
