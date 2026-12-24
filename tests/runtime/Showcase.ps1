# Made-up adapters for rendered checks and the README screenshot, so no real adapter name,
# MAC address or local address ever shows up in a picture.

$script:ShowcaseAdapters = @(
    [pscustomobject]@{
        Name = 'Ethernet'; InterfaceAlias = 'Ethernet'; InterfaceDescription = 'Intel(R) Ethernet Controller I225-V'; ifIndex = 910001; InterfaceIndex = 910001
        InterfaceGuid = '{00000000-0000-4000-8000-000000000011}'; Status = 'Up'; MacAddress = '00-00-5E-00-53-11'
        LinkSpeed = '2.5 Gbps'; MediaType = '802.3'; InterfaceType = 6; Virtual = $false; HardwareInterface = $true
        Address = '192.168.1.50'; Gateway = '192.168.1.1'; Dns = @('1.1.1.1', '1.0.0.1')
    }
    [pscustomobject]@{
        Name = 'Wi-Fi'; InterfaceAlias = 'Wi-Fi'; InterfaceDescription = 'Intel(R) Wi-Fi 6E AX211 160MHz'; ifIndex = 910002; InterfaceIndex = 910002
        InterfaceGuid = '{00000000-0000-4000-8000-000000000012}'; Status = 'Disconnected'; MacAddress = '00-00-5E-00-53-12'
        LinkSpeed = '0 bps'; MediaType = 'Native 802.11'; InterfaceType = 71; Virtual = $false; HardwareInterface = $true
        Address = ''; Gateway = ''; Dns = @()
    }
    [pscustomobject]@{
        Name = 'Ethernet 2'; InterfaceAlias = 'Ethernet 2'; InterfaceDescription = 'USB 10/100/1000 LAN'; ifIndex = 910003; InterfaceIndex = 910003
        InterfaceGuid = '{00000000-0000-4000-8000-000000000013}'; Status = 'Up'; MacAddress = '00-00-5E-00-53-13'
        LinkSpeed = '1 Gbps'; MediaType = '802.3'; InterfaceType = 6; Virtual = $false; HardwareInterface = $true
        Address = '10.10.20.15'; Gateway = ''; Dns = @()
    }
)

function Get-ShowcaseAdapter {
    param($InterfaceIndex, $Name)
    foreach ($adapter in $script:ShowcaseAdapters) {
        if ($null -ne $InterfaceIndex -and [int]$InterfaceIndex -ne $adapter.ifIndex) { continue }
        if ($Name -and $Name -ne $adapter.Name) { continue }
        $adapter
    }
}

function Get-NetAdapter { param($Name, $InterfaceIndex, [switch]$IncludeHidden, $ErrorAction) Get-ShowcaseAdapter -InterfaceIndex $InterfaceIndex -Name $Name }
function Get-CachedNetAdapterList { return @($script:ShowcaseAdapters) }
function Get-NetConnectionProfile { }
function Get-NetIPInterface { param($InterfaceIndex, $AddressFamily, $ErrorAction) [pscustomobject]@{ AddressFamily = 'IPv4'; Dhcp = 'Enabled'; InterfaceMetric = 25 } }
function Get-NetIPAddress {
    param($InterfaceIndex, $AddressFamily, $ErrorAction)
    foreach ($adapter in (Get-ShowcaseAdapter -InterfaceIndex $InterfaceIndex)) {
        if ($adapter.Address -and $AddressFamily -ne 'IPv6') {
            [pscustomobject]@{ InterfaceIndex = $adapter.ifIndex; InterfaceAlias = $adapter.Name; IPAddress = $adapter.Address; PrefixLength = 24; AddressFamily = 'IPv4'; PrefixOrigin = 'Dhcp'; AddressState = 'Preferred' }
        }
    }
}
function Get-NetRoute {
    param($InterfaceIndex, $DestinationPrefix, $AddressFamily, $ErrorAction)
    foreach ($adapter in (Get-ShowcaseAdapter -InterfaceIndex $InterfaceIndex)) {
        if ($adapter.Gateway -and $AddressFamily -ne 'IPv6') {
            [pscustomobject]@{ InterfaceIndex = $adapter.ifIndex; DestinationPrefix = '0.0.0.0/0'; NextHop = $adapter.Gateway; RouteMetric = 0; Protocol = 'Dhcp' }
        }
    }
}
function Get-DnsClientServerAddress {
    param($InterfaceIndex, $AddressFamily, $ErrorAction)
    foreach ($adapter in (Get-ShowcaseAdapter -InterfaceIndex $InterfaceIndex)) { [pscustomobject]@{ InterfaceIndex = $adapter.ifIndex; ServerAddresses = @($adapter.Dns) } }
}
function Get-StaticDnsServersFromRegistry { param($Adapter, $AddressFamily) @() }

function Set-ShowcaseStatusBar {
    # Background workers read the real system, so the values they would show are set here instead.
    $script:connStatusDot.Background = $window.Resources['AccentGreenBrush']
    $script:txtConnStatus.Text = 'Connected'
    $script:txtConnLocalIP.Text = '192.168.1.50'
    $script:txtConnPublicIP.Text = 'Off'
    $script:txtConnGateway.Text = '192.168.1.1'
    $script:txtConnType.Text = 'Ethernet'
    $script:txtCurrentIP.Text = '192.168.1.50/24'
    $script:txtMetricIPv4Current.Text = '25'
    $script:rbDHCP.IsChecked = $true
    $script:txtStatusBar.Text = 'Ready'
}
