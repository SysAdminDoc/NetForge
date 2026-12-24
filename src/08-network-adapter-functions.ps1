# ============================================================================
# NETWORK ADAPTER FUNCTIONS
# ============================================================================
function Get-AdapterSearchText {
    param($Adapter)

    $parts = @($Adapter.Name, $Adapter.InterfaceDescription, $Adapter.InterfaceAlias, $Adapter.MediaType, $Adapter.InterfaceType)
    foreach ($propertyName in @("NdisPhysicalMedium", "PhysicalMediaType", "ComponentID", "PnPDeviceID")) {
        $property = $Adapter.PSObject.Properties[$propertyName]
        if ($property -and $property.Value) {
            $parts += $property.Value
        }
    }

    return ($parts | Where-Object { $_ }) -join " "
}

function Get-AdapterConnectionKind {
    param($Adapter)

    if ($null -eq $Adapter) { return "Unknown" }

    $text = Get-AdapterSearchText -Adapter $Adapter
    if ($text -match "Bluetooth|Personal Area Network|\bPAN\b|BthPan") {
        return "Bluetooth PAN"
    }
    if ($text -match "Cellular|WWAN|Mobile Broadband|\bLTE\b|\b5G\b|\b4G\b|MBIM|Modem|Broadband") {
        return "Cellular"
    }
    if ($text -match "Wi-Fi|WiFi|Wireless|802\.11|WLAN") {
        return "WiFi"
    }
    if ($text -match "VPN|TAP|TUN|WireGuard|OpenVPN") {
        return "VPN"
    }
    if ($text -match "Hyper-V|vEthernet|Default Switch") {
        return "Hyper-V"
    }
    if ($text -match "VMware|VMnet") {
        return "VMware"
    }
    if ($text -match "VirtualBox|VBox") {
        return "VirtualBox"
    }
    if ($text -match "Ethernet|802\.3" -or $Adapter.InterfaceType -eq 6) {
        return "Ethernet"
    }
    if ($Adapter.Virtual -eq $true) {
        return "Virtual"
    }

    return "Unknown"
}

function Test-NetForgeAdapter {
    param($Adapter)

    if ($null -eq $Adapter) { return $false }
    if ($Adapter.Virtual -eq $false) { return $true }

    $kind = Get-AdapterConnectionKind -Adapter $Adapter
    if ($kind -in @("Bluetooth PAN", "Cellular")) { return $true }
    if ($script:ShowAdvancedAdapters -and $kind -in @("VPN", "Hyper-V", "VMware", "VirtualBox", "Virtual")) { return $true }

    return $false
}

function Get-CachedNetAdapterList {
    param([int]$MaxAgeSec = 10)

    $now = Get-Date
    if ($null -ne $script:CachedAdapterList -and ($now - $script:CachedAdapterListTimestamp).TotalSeconds -lt $MaxAgeSec) {
        return $script:CachedAdapterList
    }

    try {
        $script:CachedAdapterList = @(Get-NetAdapter | Sort-Object Name)
    } catch {
        $script:CachedAdapterList = @()
    }
    $script:CachedAdapterListTimestamp = $now
    return $script:CachedAdapterList
}

function Clear-CachedNetAdapterList {
    $script:CachedAdapterList = $null
    $script:CachedAdapterListTimestamp = [datetime]::MinValue
}

function Get-NetworkAdapters {
    try {
        $adapters = Get-CachedNetAdapterList | Where-Object { Test-NetForgeAdapter -Adapter $_ }
        return $adapters
    } catch {
        return @()
    }
}

function Get-AdapterListSignature {
    param([object[]]$Adapters)
    return @($Adapters | ForEach-Object { "$($_.InterfaceGuid)|$($_.Name)|$($_.Status)" }) -join "`n"
}

function Update-AdapterListOnChange {
    try {
        $script:CachedAdapterList = @(Get-NetAdapter -ErrorAction Stop | Sort-Object Name)
        $script:CachedAdapterListTimestamp = Get-Date
    } catch {
        # A failed read says nothing about which adapters are there, so the list stays.
        return
    }

    if ((Get-AdapterListSignature -Adapters @(Get-NetworkAdapters)) -ne $script:AdapterListSignature) {
        Refresh-AdapterList -KeepEdits
        Refresh-AppRoutingInterfaceList
    }
}

function Refresh-AdapterList {
    param([switch]$KeepEdits)

    $selectedGuid = [string](Get-SelectedAdapter).InterfaceGuid
    if (-not $KeepEdits) { Clear-CachedNetAdapterList }
    $adapters = @(Get-NetworkAdapters)
    $script:AdapterListSignature = Get-AdapterListSignature -Adapters $adapters

    $script:AdapterListLoading = $true
    try {
        Add-AdapterListItems -Adapters $adapters
        if ($selectedGuid) {
            $script:lstAdapters.SelectedItem = $script:lstAdapters.Items | Where-Object { $_.Tag -and [string]$_.Tag.InterfaceGuid -eq $selectedGuid } | Select-Object -First 1
        }
    } finally {
        $script:AdapterListLoading = $false
    }

    $selectedAdapter = Get-SelectedAdapter
    if ($KeepEdits -and $selectedAdapter) {
        Show-AdapterStatus -Adapter $selectedAdapter
    } elseif ($selectedGuid) {
        Update-SelectedAdapterPanels
    }

    if (-not $KeepEdits) { Update-Status "Found $($adapters.Count) network adapter(s)" }
    if ($script:CompactModeEnabled) {
        Apply-CompactMode -Enabled $true
    }
}

function Add-AdapterListItems {
    param([object[]]$Adapters)

    $script:lstAdapters.Items.Clear()
    foreach ($adapter in $Adapters) {
        $status = if ($adapter.Status -eq "Up") { "[OK]" } else { "[--]" }
        $statusBrush = if ($adapter.Status -eq "Up") { $window.Resources["AccentGreenBrush"] } else { $window.Resources["TextMutedBrush"] }

        $item = New-Object System.Windows.Controls.StackPanel
        $item.Orientation = "Vertical"
        $item.Tag = $adapter

        $namePanel = New-Object System.Windows.Controls.StackPanel
        $namePanel.Orientation = "Horizontal"

        $statusText = New-Object System.Windows.Controls.TextBlock
        $statusText.Text = $status
        $statusText.Foreground = $statusBrush
        $statusText.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
        $statusText.FontSize = 12
        $statusText.Margin = "0,0,8,0"
        $statusText.VerticalAlignment = "Center"

        $nameText = New-Object System.Windows.Controls.TextBlock
        $nameText.Text = $adapter.Name
        $nameText.FontSize = 13
        $nameText.FontWeight = "Medium"
        $nameText.Foreground = $window.Resources["TextPrimaryBrush"]

        $namePanel.Children.Add($statusText) | Out-Null
        $namePanel.Children.Add($nameText) | Out-Null

        $descText = New-Object System.Windows.Controls.TextBlock
        $adapterKind = Get-AdapterConnectionKind -Adapter $adapter
        $descText.Text = "$adapterKind | $($adapter.InterfaceDescription)"
        $descText.FontSize = 11
        $descText.Foreground = $window.Resources["TextSecondaryBrush"]
        $descText.Margin = "22,4,0,0"

        $item.Children.Add($namePanel) | Out-Null
        $item.Children.Add($descText) | Out-Null

        $script:lstAdapters.Items.Add($item) | Out-Null
    }

    if ($Adapters.Count -eq 0) {
        $emptyItem = New-Object System.Windows.Controls.TextBlock
        $emptyItem.Text = "No network adapters found. Check Advanced to show hidden adapters."
        $emptyItem.FontSize = 12
        $emptyItem.Foreground = $window.Resources["TextMutedBrush"]
        $emptyItem.Margin = "8,12"
        $emptyItem.TextWrapping = "Wrap"
        $script:lstAdapters.Items.Add($emptyItem) | Out-Null
    }
}

function Get-SelectedAdapter {
    $selected = $script:lstAdapters.SelectedItem
    if ($null -eq $selected) { return $null }
    return $selected.Tag
}

function Set-IPv6ConfigurationControlState {
    if ($script:pnlIPv6StaticConfig -and $script:chkConfigureIPv6Address) {
        if ($script:chkConfigureIPv6Address.IsChecked) {
            $script:pnlIPv6StaticConfig.IsEnabled = $true
            $script:pnlIPv6StaticConfig.Opacity = 1.0
        } else {
            $script:pnlIPv6StaticConfig.IsEnabled = $false
            $script:pnlIPv6StaticConfig.Opacity = 0.6
        }
    }
}

function Get-AdapterDisplaySnapshot {
    param($Adapter)

    if ($null -eq $Adapter) { return $null }

    $ipInterfaces = @(Get-NetIPInterface -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue)
    $ipAddresses = @(Get-NetIPAddress -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue)
    $routes = @(Get-NetRoute -InterfaceIndex $Adapter.ifIndex -ErrorAction SilentlyContinue)
    $dnsRows = @(Get-DnsClientServerAddress -InterfaceIndex $Adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    $cimConfig = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "InterfaceIndex = $($Adapter.ifIndex)" -ErrorAction SilentlyContinue

    $dnsServers = @()
    foreach ($row in $dnsRows) {
        if ($row.ServerAddresses) {
            $dnsServers += @($row.ServerAddresses)
        }
    }

    return [pscustomobject]@{
        IPv4Interface = $ipInterfaces | Where-Object { $_.AddressFamily -eq "IPv4" } | Select-Object -First 1
        IPv4Address = $ipAddresses | Where-Object { $_.AddressFamily -eq "IPv4" } | Select-Object -First 1
        IPv4ManualAddresses = @($ipAddresses |
            Where-Object { $_.AddressFamily -eq "IPv4" -and $_.PrefixOrigin -eq "Manual" -and $_.AddressState -ne "Invalid" -and $_.IPAddress -notlike "169.254.*" } |
            ForEach-Object { [pscustomobject]@{ IPAddress = [string]$_.IPAddress; PrefixLength = [int]$_.PrefixLength } })
        IPv4DefaultRoute = $routes | Where-Object { $_.DestinationPrefix -eq "0.0.0.0/0" } | Select-Object -First 1
        IPv6ManualAddress = $ipAddresses |
            Where-Object { $_.AddressFamily -eq "IPv6" -and $_.PrefixOrigin -eq "Manual" -and $_.IPAddress -ne "::1" -and $_.IPAddress -notlike "fe80:*" } |
            Select-Object -First 1
        IPv6DisplayAddress = $ipAddresses |
            Where-Object { $_.AddressFamily -eq "IPv6" -and $_.PrefixOrigin -ne "WellKnown" } |
            Select-Object -First 1
        IPv6DefaultRoute = $routes |
            Where-Object {
                $_.DestinationPrefix -eq "::/0" -and (Test-ManualRouteRow -Route $_)
            } |
            Select-Object -First 1
        DnsServers = @($dnsServers | Select-Object -Unique)
        CimConfig = $cimConfig
    }
}

function Set-IPv4EditorFields {
    param(
        $Address,
        $DefaultRoute,
        [object[]]$ExtraAddresses = @()
    )

    # Always writes every field, so nothing is left over from the adapter shown before.
    $script:txtIPAddress.Text = if ($Address) { $Address.IPAddress } else { "" }
    $script:txtPrefix.Text = if ($Address) { $Address.PrefixLength.ToString() } else { "" }
    $script:txtSubnet.Text = if ($Address) { Get-SubnetFromPrefix -Prefix $Address.PrefixLength } else { "" }
    $script:txtGateway.Text = if ($DefaultRoute) { $DefaultRoute.NextHop } else { "" }
    if ($script:txtExtraAddresses) { $script:txtExtraAddresses.Text = ConvertTo-AdditionalAddressText -Addresses $ExtraAddresses }
}

function Test-AdapterDhcpEnabled {
    param($Snapshot)

    # A disabled adapter has no IP interface, but Windows still keeps its DHCP setting.
    if ($Snapshot.IPv4Interface) { return $Snapshot.IPv4Interface.Dhcp -eq "Enabled" }
    return $Snapshot.CimConfig.DHCPEnabled -eq $true
}

function Show-AdapterStatus {
    param($Adapter)

    $script:txtStatus.Text = $Adapter.Status
    if ($Adapter.Status -eq "Up") {
        $script:statusIndicator.Fill = $window.Resources["AccentGreenBrush"]
    } else {
        $script:statusIndicator.Fill = $window.Resources["AccentRedBrush"]
    }
}

function Update-SelectedAdapterPanels {
    Update-AdapterDisplay
    Refresh-StaticRouteList
    Refresh-AppRoutingInterfaceList
}

function Update-AdapterDisplay {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        $script:txtAdapterName.Text = Get-UiString -Key "status.selectAdapter" -DefaultValue "Select an adapter"
        $script:txtCurrentIP.Text = "--"
        $script:txtMAC.Text = "--"
        $script:txtStatus.Text = "--"
        Set-IPv4EditorFields
        if ($script:chkConfigureIPv6Address) { $script:chkConfigureIPv6Address.IsChecked = $false }
        if ($script:txtIPv6Address) { $script:txtIPv6Address.Text = "" }
        if ($script:txtIPv6Prefix) { $script:txtIPv6Prefix.Text = "64" }
        if ($script:txtIPv6Gateway) { $script:txtIPv6Gateway.Text = "" }
        Set-IPv6ConfigurationControlState
        $script:statusIndicator.Fill = $window.Resources["TextMutedBrush"]
        Show-MacOverrideDisplay
        Show-InterfaceMetricDisplay
        return
    }

    $script:txtAdapterName.Text = $adapter.Name
    $script:txtMAC.Text = $adapter.MacAddress
    Show-AdapterStatus -Adapter $adapter
    $snapshot = Get-AdapterDisplaySnapshot -Adapter $adapter

    # Get IP configuration
    try {
        $ipConfig = $snapshot.IPv4Address
        if ($ipConfig) {
            $script:txtCurrentIP.Text = $ipConfig.IPAddress
        } else {
            $script:txtCurrentIP.Text = Get-UiString -Key "status.notConfigured" -DefaultValue "Not configured"
        }

        # With DHCP every typed-in address is an extra one. Otherwise the first one is the main address.
        $dhcpOn = Test-AdapterDhcpEnabled -Snapshot $snapshot
        $extraRows = @($snapshot.IPv4ManualAddresses | Where-Object { $null -ne $_ -and ($dhcpOn -or -not $ipConfig -or $_.IPAddress -ne $ipConfig.IPAddress) })
        Set-IPv4EditorFields -Address $ipConfig -DefaultRoute $snapshot.IPv4DefaultRoute -ExtraAddresses $extraRows

        if ($dhcpOn) {
            $script:rbDHCP.IsChecked = $true
        } else {
            $script:rbStatic.IsChecked = $true
        }

        $ipv6Config = $snapshot.IPv6ManualAddress
        if ($ipv6Config) {
            $script:chkConfigureIPv6Address.IsChecked = $true
            $script:txtIPv6Address.Text = $ipv6Config.IPAddress
            $script:txtIPv6Prefix.Text = $ipv6Config.PrefixLength.ToString()
            $ipv6Gateway = $snapshot.IPv6DefaultRoute
            $script:txtIPv6Gateway.Text = if ($ipv6Gateway -and $ipv6Gateway.NextHop -ne "::") { $ipv6Gateway.NextHop } else { "" }
        } else {
            $script:chkConfigureIPv6Address.IsChecked = $false
            $script:txtIPv6Address.Text = ""
            $script:txtIPv6Prefix.Text = "64"
            $script:txtIPv6Gateway.Text = ""
        }
        Set-IPv6ConfigurationControlState
    } catch {
        $script:txtCurrentIP.Text = "Error"
        Write-OperationLog -Action "Update IP configuration display" -Result "Warning" -Detail $_.Exception.Message
    }

    Update-AdapterDetails -Adapter $adapter -Snapshot $snapshot
    Show-MacOverrideDisplay
    Show-InterfaceMetricDisplay
}

function Format-DhcpLeaseInfo {
    param([pscustomobject]$CimConfig)

    if ($null -eq $CimConfig) {
        return [pscustomobject]@{ ServerText = "--"; LeaseText = $null }
    }

    $server = if ($CimConfig.DHCPServer) { [string]$CimConfig.DHCPServer } else { $null }
    if ([string]::IsNullOrWhiteSpace($server)) {
        return [pscustomobject]@{ ServerText = "--"; LeaseText = $null }
    }

    $leaseObtained = $null
    $leaseExpires = $null
    if ($CimConfig.PSObject.Properties['DHCPLeaseObtained'] -and $null -ne $CimConfig.DHCPLeaseObtained) {
        try { $leaseObtained = [datetime]$CimConfig.DHCPLeaseObtained } catch { }
    }
    if ($CimConfig.PSObject.Properties['DHCPLeaseExpires'] -and $null -ne $CimConfig.DHCPLeaseExpires) {
        try { $leaseExpires = [datetime]$CimConfig.DHCPLeaseExpires } catch { }
    }

    $parts = @($server)

    if ($null -ne $leaseObtained -and $null -ne $leaseExpires) {
        $remaining = $leaseExpires - (Get-Date)
        $remainText = if ($remaining.TotalSeconds -le 0) {
            "EXPIRED"
        } elseif ($remaining.TotalHours -ge 24) {
            "{0:N0}d {1:N0}h" -f $remaining.Days, $remaining.Hours
        } elseif ($remaining.TotalMinutes -ge 60) {
            "{0:N0}h {1:N0}m" -f [Math]::Floor($remaining.TotalHours), $remaining.Minutes
        } else {
            "{0:N0}m" -f [Math]::Floor($remaining.TotalMinutes)
        }
        $parts += "Lease: $($leaseObtained.ToString('MMM d HH:mm')) - $($leaseExpires.ToString('MMM d HH:mm')) ($remainText)"
    } elseif ($null -ne $leaseExpires) {
        $parts += "Expires: $($leaseExpires.ToString('MMM d HH:mm'))"
    }

    $serverText = $parts -join "`n"
    $leaseText = if ($parts.Count -gt 1) { $parts[1] } else { $null }

    return [pscustomobject]@{ ServerText = $serverText; LeaseText = $leaseText }
}

function Update-AdapterDetails {
    param(
        $Adapter,
        [pscustomobject]$Snapshot
    )

    $adapter = if ($null -ne $Adapter) { $Adapter } else { Get-SelectedAdapter }
    if ($null -eq $adapter) { return }
    if ($null -eq $Snapshot) { $Snapshot = Get-AdapterDisplaySnapshot -Adapter $adapter }

    try {
        $script:txtInfoIndex.Text = $adapter.ifIndex.ToString()
        $adapterKind = Get-AdapterConnectionKind -Adapter $adapter
        $script:txtInfoType.Text = "$adapterKind ($($adapter.InterfaceType))"

        $speed = $adapter.LinkSpeed
        $script:txtInfoSpeed.Text = $speed

        $script:txtInfoMedia.Text = if ($adapter.MediaConnectionState -eq "Connected") { Get-UiString -Key "status.connected" -DefaultValue "Connected" } else { Get-UiString -Key "status.disconnected" -DefaultValue "Disconnected" }

        $script:txtInfoDHCP.Text = if (Test-AdapterDhcpEnabled -Snapshot $Snapshot) { "Yes" } else { "No" }

        $cimConfig = $Snapshot.CimConfig
        $dhcpInfo = Format-DhcpLeaseInfo -CimConfig $cimConfig
        $script:txtInfoDHCPServer.Text = $dhcpInfo.ServerText

        $dnsServers = @($Snapshot.DnsServers)
        $script:txtInfoDNS.Text = if ($dnsServers) { $dnsServers -join ", " } else { "--" }

        $gateway = $Snapshot.IPv4DefaultRoute
        $script:txtInfoGateway.Text = if ($gateway) { $gateway.NextHop } else { "--" }

        $ipv6 = $Snapshot.IPv6DisplayAddress
        $script:txtInfoIPv6.Text = if ($ipv6) { $ipv6.IPAddress } else { "--" }

        $script:txtInfoDriver.Text = $adapter.DriverDescription
        $script:txtInfoMAC.Text = $adapter.MacAddress
    } catch {
        Write-OperationLog -Action "Update adapter details" -Result "Warning" -Detail $_.Exception.Message
    }
}

