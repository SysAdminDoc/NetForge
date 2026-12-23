# Drives the DNS, profile and IP editors with stand-in data and records what the fields show.

# --- Encrypted-only DNS preset ---
$script:rbDnsPreset.IsChecked = $true
$script:chkDohUdpFallback.IsChecked = $true
$script:lstDnsPresets.SelectedItem = @($script:lstDnsPresets.Items | Where-Object { $_.Tag.Name -eq 'LibreDNS' })[0]
$dnsTarget = Get-DNSApplyTarget
Add-TestResult -Name 'EncryptedPreset' -Data @{
    Template = $script:txtDohTemplate.Text
    DotHost = $script:txtDotHost.Text
    UdpFallback = [bool]$script:chkDohUdpFallback.IsChecked
    CanApply = $dnsTarget.IsValid
    Message = $dnsTarget.Message
}

# --- Saved profile with a retired DNS address ---
$profileCases = [ordered]@{
    RetiredDns = @{ UseDHCPForDNS = $false; PrimaryDNS = '1.1.1.1'; SecondaryDNS = '80.80.80.80' }
    CurrentDns = @{ UseDHCPForDNS = $false; PrimaryDNS = '1.1.1.1'; SecondaryDNS = '' }
    RetiredDnsUnused = @{ UseDHCPForDNS = $true; PrimaryDNS = '80.80.80.80'; SecondaryDNS = '' }
}
foreach ($caseName in $profileCases.Keys) {
    $profileItem = New-Object System.Windows.Controls.StackPanel
    $profileItem.Tag = [pscustomobject](@{ Name = $caseName; UseDHCP = $true } + $profileCases[$caseName])
    [void]$script:lstProfiles.Items.Add($profileItem)
    $script:lstProfiles.SelectedItem = $profileItem
    Add-TestResult -Name $caseName -Data @{ Warning = $script:txtProfileDnsWarning.Text; Visible = ($script:txtProfileDnsWarning.Visibility -eq 'Visible') }
}

# --- IP editor ---

function New-EditorAdapter {
    param([string]$Address, [int]$PrefixLength, [string]$Gateway, [string]$InterfaceDhcp, $RegistryDhcp)

    $snapshot = [pscustomobject]@{
        IPv4Interface = $null; IPv4Address = $null; IPv4DefaultRoute = $null
        IPv6ManualAddress = $null; IPv6DisplayAddress = $null; IPv6DefaultRoute = $null
        DnsServers = @(); CimConfig = $null
    }
    if ($InterfaceDhcp) { $snapshot.IPv4Interface = [pscustomobject]@{ Dhcp = $InterfaceDhcp } }
    if ($Address) { $snapshot.IPv4Address = [pscustomobject]@{ IPAddress = $Address; PrefixLength = $PrefixLength } }
    if ($Gateway) { $snapshot.IPv4DefaultRoute = [pscustomobject]@{ NextHop = $Gateway } }
    if ($null -ne $RegistryDhcp) { $snapshot.CimConfig = [pscustomobject]@{ DHCPEnabled = [bool]$RegistryDhcp } }

    return [pscustomobject]@{ Name = 'Test adapter'; MacAddress = '00-00-5E-00-53-01'; Status = 'Up'; ifIndex = 999999; Snapshot = $snapshot }
}

function Get-SelectedAdapter { return $script:EditorAdapter }
function Get-AdapterDisplaySnapshot { param($Adapter) return $Adapter.Snapshot }
function Update-AdapterDetails { param($Adapter, $Snapshot) }
function Show-MacOverrideDisplay { }
function Show-InterfaceMetricDisplay { }

# Each case starts from an adapter with its own address, so anything left over is visible.
$firstAdapter = New-EditorAdapter -Address '10.10.10.5' -PrefixLength 24 -Gateway '10.10.10.1' -InterfaceDhcp 'Disabled'
$editorCases = [ordered]@{
    SameAdapter = $firstAdapter
    NoAddressDhcp = New-EditorAdapter -InterfaceDhcp 'Enabled'
    NoAddressStatic = New-EditorAdapter -InterfaceDhcp 'Disabled'
    DisabledDhcp = New-EditorAdapter -RegistryDhcp $true
    DisabledStatic = New-EditorAdapter -RegistryDhcp $false
    NoGateway = New-EditorAdapter -Address '192.168.50.7' -PrefixLength 16 -InterfaceDhcp 'Enabled'
    NothingSelected = $null
}
foreach ($caseName in $editorCases.Keys) {
    $script:EditorAdapter = $firstAdapter
    Update-AdapterDisplay
    $script:EditorAdapter = $editorCases[$caseName]
    Update-AdapterDisplay
    Add-TestResult -Name $caseName -Data @{
        Address = $script:txtIPAddress.Text
        Prefix = $script:txtPrefix.Text
        Subnet = $script:txtSubnet.Text
        Gateway = $script:txtGateway.Text
        Dhcp = [bool]$script:rbDHCP.IsChecked
        Static = [bool]$script:rbStatic.IsChecked
    }
}

# --- One refresh after each change ---
function Update-AdapterDisplay { $script:DisplayRefreshes++ }
function Restore-NetworkSnapshot { param($Snapshot) return [pscustomobject]@{ Restored = $true; Message = 'Restored.' } }
function Invoke-NetworkMutation { param($Adapter, $ActionName, $ScriptBlock, [switch]$Quiet) return $true }
function Show-MessageBox { param($Message, $Title, $Buttons, $Icon) return [System.Windows.MessageBoxResult]::Yes }

$script:EditorAdapter = $firstAdapter
$script:rbDHCP.IsChecked = $true
$editorProfile = [pscustomobject]@{ Name = 'Bench'; UseDHCP = $true; UseDHCPForDNS = $true }
$refreshCases = [ordered]@{
    AfterRestore = { Invoke-RestoreLastNetworkState }
    AfterProfileApply = { [void](Invoke-ApplyProfileObject -ProfileData $editorProfile -Adapter $script:EditorAdapter) }
    AfterIPApply = { Apply-IPConfiguration }
}
foreach ($caseName in $refreshCases.Keys) {
    $script:DisplayRefreshes = 0
    & $refreshCases[$caseName]
    [void](Wait-AppCondition -TimeoutSeconds 3 -Condition { $false })
    Add-TestResult -Name $caseName -Data @{ Refreshes = $script:DisplayRefreshes; Status = $script:txtStatusBar.Text }
}
