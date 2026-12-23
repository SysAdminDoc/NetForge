# One pretend adapter for tests that let the app change addresses. Its state is a file, so a second
# run of the app, or the test itself, sees what the first one left behind.

$script:FakeAdapterPath = Join-Path $script:ConfigPath 'fake-adapter.json'

function Get-FakeAdapterState {
    if (Test-Path -LiteralPath $script:FakeAdapterPath) {
        return (Get-Content -LiteralPath $script:FakeAdapterPath -Raw | ConvertFrom-Json)
    }
    return [pscustomobject]@{
        Dhcp = 'Disabled'
        Addresses = @([pscustomobject]@{ IPAddress = '10.0.0.5'; PrefixLength = 24 })
        Gateways = @([pscustomobject]@{ NextHop = '10.0.0.1'; RouteMetric = 256 })
        Dns = @('10.0.0.1')
    }
}

function Save-FakeAdapterState {
    param($State)
    Set-Content -LiteralPath $script:FakeAdapterPath -Value (ConvertTo-Json -InputObject $State -Depth 5)
}

$script:FakeNetAdapter = [pscustomobject]@{
    Name = 'Bench'; InterfaceAlias = 'Bench'; InterfaceDescription = 'Pretend adapter'; ifIndex = 999999; InterfaceIndex = 999999
    InterfaceGuid = '{00000000-0000-4000-8000-000000000001}'; Status = 'Up'; MacAddress = '00-00-5E-00-53-01'
    LinkSpeed = '1 Gbps'; MediaType = '802.3'; InterfaceType = 6; Virtual = $false; HardwareInterface = $true
}

function Get-NetAdapter { return $script:FakeNetAdapter }
function Get-CachedNetAdapterList { return @($script:FakeNetAdapter) }
function Get-NetConnectionProfile { }
function Get-StaticDnsServersFromRegistry { param($Adapter, $AddressFamily) if ($AddressFamily -eq 'IPv4') { (Get-FakeAdapterState).Dns } }

function Get-NetIPInterface { [pscustomobject]@{ AddressFamily = 'IPv4'; Dhcp = (Get-FakeAdapterState).Dhcp } }
function Set-NetIPInterface {
    [CmdletBinding()]
    param($InterfaceIndex, $AddressFamily, $Dhcp)
    $state = Get-FakeAdapterState
    $state.Dhcp = [string]$Dhcp
    Save-FakeAdapterState $state
}

function Get-NetIPAddress {
    [CmdletBinding()]
    param($InterfaceIndex, $AddressFamily)
    if ($AddressFamily -eq 'IPv6') { return }
    (Get-FakeAdapterState).Addresses | Select-Object *, @{ n = 'AddressFamily'; e = { 'IPv4' } }, @{ n = 'PrefixOrigin'; e = { 'Manual' } }, @{ n = 'AddressState'; e = { 'Preferred' } }
}
function New-NetIPAddress {
    [CmdletBinding()]
    param($InterfaceIndex, $IPAddress, $PrefixLength)
    $state = Get-FakeAdapterState
    $state.Addresses = @($state.Addresses) + [pscustomobject]@{ IPAddress = $IPAddress; PrefixLength = $PrefixLength }
    Save-FakeAdapterState $state
}
function Remove-NetIPAddress {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)]$InputObject, $InterfaceIndex, $IPAddress, $Confirm)
    process {
        $address = if ($InputObject) { $InputObject.IPAddress } else { $IPAddress }
        $state = Get-FakeAdapterState
        $state.Addresses = @($state.Addresses | Where-Object { $_.IPAddress -ne $address })
        Save-FakeAdapterState $state
    }
}

function Get-NetRoute {
    [CmdletBinding()]
    param($InterfaceIndex, $DestinationPrefix)
    if ($DestinationPrefix -eq '::/0') { return }
    (Get-FakeAdapterState).Gateways | Select-Object *, @{ n = 'DestinationPrefix'; e = { '0.0.0.0/0' } }, @{ n = 'Protocol'; e = { 'NetMgmt' } }
}
function New-NetRoute {
    [CmdletBinding()]
    param($InterfaceIndex, $DestinationPrefix, $NextHop, $RouteMetric = 256)
    $state = Get-FakeAdapterState
    $state.Gateways = @($state.Gateways) + [pscustomobject]@{ NextHop = $NextHop; RouteMetric = $RouteMetric }
    Save-FakeAdapterState $state
}
function Remove-NetRoute {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)]$InputObject, $InterfaceIndex, $DestinationPrefix, $NextHop, $Confirm)
    process {
        $hop = if ($InputObject) { $InputObject.NextHop } else { $NextHop }
        $state = Get-FakeAdapterState
        $state.Gateways = @($state.Gateways | Where-Object { $_.NextHop -ne $hop })
        Save-FakeAdapterState $state
    }
}

function Get-DnsClientServerAddress { [pscustomobject]@{ ServerAddresses = @((Get-FakeAdapterState).Dns) } }
function Set-DnsClientServerAddress {
    [CmdletBinding()]
    param($InterfaceIndex, $ServerAddresses, [switch]$ResetServerAddresses)
    $state = Get-FakeAdapterState
    $state.Dns = @($ServerAddresses)
    Save-FakeAdapterState $state
}
