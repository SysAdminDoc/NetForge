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

# --- The same server typed in or saved in a profile, then an ordinary preset ---
$script:rbDnsCustom.IsChecked = $true
$script:txtDnsPrimary.Text = '116.202.176.26'
$script:txtDnsSecondary.Text = ''
$customTarget = Get-DNSApplyTarget
$profileTarget = Get-ProfileApplyTarget -ProfileData ([pscustomobject]@{ Name = 'Lab'; UseDHCP = $true; UseDHCPForDNS = $false; PrimaryDNS = '1.1.1.1'; SecondaryDNS = '116.202.176.26' })
$script:lstDnsPresets.SelectedItem = $null
$script:lstDnsPresets.SelectedItem = @($script:lstDnsPresets.Items | Where-Object { $_.Tag.Name -eq 'LibreDNS' })[0]
$script:lstDnsPresets.SelectedItem = @($script:lstDnsPresets.Items | Where-Object { $_.Tag.Data.Primary -eq '9.9.9.9' })[0]
Add-TestResult -Name 'EncryptedElsewhere' -Data @{
    CustomCanApply = $customTarget.IsValid
    ProfileCanApply = $profileTarget.IsValid
    ProfileMessage = $profileTarget.Message
    FallbackAfterwards = [bool]$script:chkDohUdpFallback.IsChecked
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

foreach ($registryDhcp in $true, $false) {
    $disabledAdapter = New-EditorAdapter -RegistryDhcp $registryDhcp
    Update-AdapterDetails -Adapter $disabledAdapter -Snapshot $disabledAdapter.Snapshot
    Add-TestResult -Name "DetailsDhcp$registryDhcp" -Data @{ Shown = $script:txtInfoDHCP.Text }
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

# --- Applying a profile with a retired address, from the tray ---
function Get-TrayApplyAdapter { return $script:EditorAdapter }
function Show-TrayBalloon { param($Title, $Message, $Icon) $script:LastBalloon = "$Title|$Message" }
Invoke-TrayProfile -ProfileData ([pscustomobject]@{ Name = 'Old site'; UseDHCP = $true; UseDHCPForDNS = $false; PrimaryDNS = '80.80.80.80'; SecondaryDNS = '' })
Add-TestResult -Name 'RetiredApply' -Data @{ Status = $script:txtStatusBar.Text; Balloon = $script:LastBalloon }

# --- Export both kinds of file, then preview and import one with a new, a known and a broken profile ---
$exchangePath = Split-Path -Parent $env:NETFORGE_TEST_REPORT
$fullPath = Join-Path $exchangePath 'full [1].json'
$sharePath = Join-Path $exchangePath 'share.json'
$siteProfile = [pscustomobject]@{ Name = 'Site A'; Description = 'Behind proxy01'; AutoApply = $true; MatchGatewayMac = '00-11-22-33-44-55'; ConfigureProxy = $true; ProxyEnabled = $true; ProxyServer = 'proxy01:8080'; ProxyBypass = 'intranet.local' }
Write-ProfileFileAtomic -ProfileData (Get-ProfileValidationResult -ProfileData $siteProfile).Profile -FilePath (Join-Path $script:ProfilesPath 'Site_A.json')
Export-ConfigurationFile -Path $fullPath
Export-ConfigurationFile -Path $sharePath -Mode shareable

$importPath = Join-Path $exchangePath 'incoming.json'
$incoming = Get-Content -LiteralPath $sharePath -Raw | ConvertFrom-Json
$incoming.Profiles = @($incoming.Profiles) + @([pscustomobject]@{ Name = 'Site B' }, [pscustomobject]@{ Name = 'Site C'; UseDHCP = $false; IPAddress = 'x' })
[System.IO.File]::WriteAllText($importPath, ($incoming | ConvertTo-Json -Depth 10))
Show-ProfileImportPreview -Path $importPath
$previewText = $script:txtImportPreview.Text
$previewVisible = [string]$script:pnlImportPreview.Visibility
$filesBefore = @(Get-ChildItem -LiteralPath $script:ProfilesPath -Filter '*.json').Name
Invoke-ButtonClick $script:btnCancelImport
$filesCancelled = @(Get-ChildItem -LiteralPath $script:ProfilesPath -Filter '*.json').Name
Show-ProfileImportPreview -Path $importPath
# A profile file that breaks while the preview is open.
[System.IO.File]::WriteAllText((Join-Path $script:ProfilesPath 'Zz_broken.json'), 'not json')
Invoke-ButtonClick $script:btnConfirmImport
Add-TestResult -Name 'ExportImport' -Data @{
    Full = [System.IO.File]::ReadAllText($fullPath)
    Shareable = [System.IO.File]::ReadAllText($sharePath)
    PreviewText = $previewText
    PreviewVisible = $previewVisible
    PreviewAfter = [string]$script:pnlImportPreview.Visibility
    FilesBefore = $filesBefore -join ', '
    FilesCancelled = $filesCancelled -join ', '
    FilesAfter = @(Get-ChildItem -LiteralPath $script:ProfilesPath -Filter '*.json').Name -join ', '
    Status = $script:txtStatusBar.Text
    Diagnostics = $script:txtDiagOutput.Text
}

# Nothing new in the same file, under a name that gives a network away.
$wifiExport = Join-Path $exchangePath 'Wi-Fi-BobsHouse.json'
Copy-Item -LiteralPath $sharePath -Destination $wifiExport
Set-DiagOutput 'a later result'
Refresh-ProfileList
$afterRefresh = $script:txtDiagOutput.Text
Show-ProfileImportPreview -Path $wifiExport
Add-TestResult -Name 'NothingNew' -Data @{ Status = $script:txtStatusBar.Text; AfterRefresh = $afterRefresh }
