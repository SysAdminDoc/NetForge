# ============================================================================
# EVENT HANDLERS
# ============================================================================
$cmbUiTheme.Add_SelectionChanged({
    Save-UiThemeSelection
})

$chkCompactMode.Add_Checked({
    Save-CompactModeSelection
})

$chkCompactMode.Add_Unchecked({
    Save-CompactModeSelection
})

$lstAdapters.Add_SelectionChanged({
    if (-not $script:AdapterListLoading) { Update-SelectedAdapterPanels }
})

$chkAdvancedAdapters.Add_Checked({
    $script:ShowAdvancedAdapters = $true
    Refresh-AdapterList
})

$chkAdvancedAdapters.Add_Unchecked({
    $script:ShowAdvancedAdapters = $false
    Refresh-AdapterList
})

$rbDHCP.Add_Checked({
    $script:pnlStaticIP.IsEnabled = $false
    $script:pnlStaticIP.Opacity = 0.6
})

$rbStatic.Add_Checked({
    $script:pnlStaticIP.IsEnabled = $true
    $script:pnlStaticIP.Opacity = 1.0
})

$chkConfigureIPv6Address.Add_Checked({ Set-IPv6ConfigurationControlState })
$chkConfigureIPv6Address.Add_Unchecked({ Set-IPv6ConfigurationControlState })

$rbDnsDHCP.Add_Checked({
    $script:pnlCustomDns.IsEnabled = $false
    $script:pnlCustomDns.Opacity = 0.6
    Show-DohConfiguration
    Show-DotConfiguration
})

$rbDnsPreset.Add_Checked({
    $script:pnlCustomDns.IsEnabled = $false
    $script:pnlCustomDns.Opacity = 0.6
    Show-DohConfiguration
    Show-DotConfiguration
})

$rbDnsCustom.Add_Checked({
    $script:pnlCustomDns.IsEnabled = $true
    $script:pnlCustomDns.Opacity = 1.0
    Show-DohConfiguration
    Show-DotConfiguration
})

$lstDnsPresets.Add_SelectionChanged({
    Update-SelectedDnsDisplay
})

$lstWifiNetworks.Add_SelectionChanged({
    Show-WifiSelection
})

$lstProfiles.Add_SelectionChanged({
    Load-ProfileToEditor
})

$chkProfileSchedule.Add_Checked({ Update-ProfileNextRunText })
$chkProfileSchedule.Add_Unchecked({ Update-ProfileNextRunText })
$txtProfileScheduleTime.Add_TextChanged({ Update-ProfileNextRunText })
$txtProfileScheduleDays.Add_TextChanged({ Update-ProfileNextRunText })
Update-ProfileNextRunText
$txtProfileDns1.Add_TextChanged({ Update-ProfileDnsWarning })
$txtProfileDns2.Add_TextChanged({ Update-ProfileDnsWarning })
$chkProfileDnsDHCP.Add_Checked({ Update-ProfileDnsWarning })
$chkProfileDnsDHCP.Add_Unchecked({ Update-ProfileDnsWarning })

$txtDnsSearch.Add_TextChanged({
    $category = if ($script:cmbDnsCategory.SelectedItem) { $script:cmbDnsCategory.SelectedItem.Content } else { "All Categories" }
    Refresh-DnsPresets -Filter $script:txtDnsSearch.Text -Category $category
})

$cmbDnsCategory.Add_SelectionChanged({
    $category = if ($script:cmbDnsCategory.SelectedItem) { $script:cmbDnsCategory.SelectedItem.Content } else { "All Categories" }
    Refresh-DnsPresets -Filter $script:txtDnsSearch.Text -Category $category
})

$txtDnsPrimary.Add_TextChanged({ Show-DohConfiguration; Show-DotConfiguration })
$txtDnsSecondary.Add_TextChanged({ Show-DohConfiguration; Show-DotConfiguration })
$chkIPv6Dns.Add_Checked({ Show-DohConfiguration; Show-DotConfiguration })
$chkIPv6Dns.Add_Unchecked({ Show-DohConfiguration; Show-DotConfiguration })

# Button event handlers
$btnRefresh.Add_Click({ Refresh-AdapterList })
$btnExport.Add_Click({ Export-AllConfiguration })
$btnImport.Add_Click({ Import-Configuration })
$btnConfirmImport.Add_Click({ Complete-ProfileImport })
$btnCancelImport.Add_Click({ Close-ProfileImportPreview })
$btnEnableAdapter.Add_Click({ Enable-SelectedAdapter })
$btnDisableAdapter.Add_Click({ Disable-SelectedAdapter })
$btnGenerateMac.Add_Click({ Invoke-GenerateMacAddress })
$btnApplyMac.Add_Click({ Invoke-MacOverride })
$btnRevertMac.Add_Click({ Invoke-MacRevert })
$btnApplyMetric.Add_Click({ Invoke-ApplyInterfaceMetric })
$btnAutoMetric.Add_Click({ Invoke-AutomaticInterfaceMetric })
$btnIPv4FirstMetric.Add_Click({ Invoke-AdapterBindingPriority -Mode "IPv4First" })
$btnIPv6FirstMetric.Add_Click({ Invoke-AdapterBindingPriority -Mode "IPv6First" })
$btnApplyIP.Add_Click({ Apply-IPConfiguration })
$btnApplyDns.Add_Click({ Apply-DNSConfiguration })
$btnDnsBenchmark.Add_Click({ Invoke-DnsBenchmark })
$btnRegisterDoh.Add_Click({ Register-DohEncryption })
$btnRegisterDot.Add_Click({ Register-DotEncryption })
$btnTestEncryptedDns.Add_Click({ Invoke-EncryptedDnsHealthTest })
$btnValidateDoqProxy.Add_Click({ Invoke-ValidateDoqProxy })
$btnBrowseDoqProxy.Add_Click({ Select-DoqProxyFile })
$btnStartDoqProxy.Add_Click({ Invoke-StartDoqProxy })
$btnStopDoqProxy.Add_Click({ Invoke-StopDoqProxy })
$btnApplyDoqLocalDns.Add_Click({ Invoke-ApplyDoqLocalResolver })
$btnApplyNextDnsEndpoints.Add_Click({ Invoke-ApplyNextDnsEndpoint })
$btnWifiRefresh.Add_Click({ Invoke-WifiNetworkScan })
$btnWifiConnect.Add_Click({ Invoke-WifiConnect })
$btnWifiDisconnect.Add_Click({ Invoke-WifiDisconnect })
$btnWifiLocationSettings.Add_Click({ Open-LocationPrivacySettings })
$btnNewProfile.Add_Click({
    $script:txtProfileName.Text = "New Profile"
    $script:txtProfileDesc.Text = ""
    $script:chkProfileAutoApply.IsChecked = $false
    $script:txtProfileMatchSsid.Text = ""
    $script:txtProfileGatewayMac.Text = ""
    $script:txtProfileMatchNetworkId.Text = ""
    $script:chkProfileMatchAll.IsChecked = $false
    $script:txtProfilePriority.Text = "0"
    $script:chkProfileSchedule.IsChecked = $false
    $script:txtProfileScheduleTime.Text = "08:00"
    $script:txtProfileScheduleDays.Text = "Every day"
    $script:chkProfileDHCP.IsChecked = $true
    $script:txtProfileIP.Text = ""
    $script:txtProfileSubnet.Text = "255.255.255.0"
    $script:txtProfileGateway.Text = ""
    $script:txtProfilePrefix.Text = "24"
    $script:txtProfileExtraAddresses.Text = ""
    $script:chkProfileDnsDHCP.IsChecked = $true
    $script:txtProfileDns1.Text = ""
    $script:txtProfileDns2.Text = ""
    $script:chkProfileNetworkCategory.IsChecked = $false
    if ($script:cmbProfileNetworkCategory.Items.Count -gt 0) { $script:cmbProfileNetworkCategory.SelectedIndex = 0 }
    $script:chkProfileProxy.IsChecked = $false
    $script:chkProfileProxyEnabled.IsChecked = $false
    $script:txtProfileProxyServer.Text = ""
    $script:txtProfileProxyBypass.Text = ""
    $script:chkProfilePrinter.IsChecked = $false
    $script:txtProfilePrinterName.Text = ""
    $script:chkProfileMappedDrives.IsChecked = $false
    $script:txtProfileMappedDrives.Text = ""
    $script:chkProfileDisconnectOtherDrives.IsChecked = $false
})
$btnDeleteProfile.Add_Click({ Delete-Profile })
$btnExportProfileQr.Add_Click({ Export-SelectedProfileQrCode })
$btnImportProfileQr.Add_Click({ Import-ProfileQrCode })
$btnChooseProfileStore.Add_Click({ Invoke-ChooseProfileStore })
$btnUseOneDriveProfileStore.Add_Click({ Invoke-OneDriveProfileStore })
$btnRevertProfileStore.Add_Click({ Invoke-RevertProfileStore })
$btnProfileStoreHealth.Add_Click({
    Update-ProfileStoreDisplay
    Update-Status "Profile storage health refreshed"
})
$btnSaveProfile.Add_Click({ Save-Profile })
$btnProfileDiff.Add_Click({ Show-ProfileDiff })
$btnApplyProfile.Add_Click({ Apply-Profile })
$btnCaptureProfileMatch.Add_Click({ Invoke-CaptureProfileMatch })
$btnRefreshAutoApply.Add_Click({ Invoke-RefreshAutoApplyInspector })
$btnFlushDns.Add_Click({ Invoke-FlushDns })
$btnReleaseIP.Add_Click({ Invoke-ReleaseIP })
$btnRenewIP.Add_Click({ Invoke-RenewIP })
$btnRestoreNetworkState.Add_Click({ Invoke-RestoreLastNetworkState })
$btnKeepChanges.Add_Click({ Invoke-TimedRevertKeep })
$btnRevertNow.Add_Click({ Invoke-TimedRevertNow })
$chkTimedRevert.Add_Checked({ Save-TimedRevertSelection })
$chkTimedRevert.Add_Unchecked({ Save-TimedRevertSelection })
$btnExportDiagnostics.Add_Click({ Export-DiagnosticsBundle })
$btnLaunchRdpProfile.Add_Click({ Invoke-RdpProfileLaunch })
$btnRevertRdpProfile.Add_Click({ [void](Invoke-RdpProfileRevert -Reason "manual") })
$btnBrowseAppRoutingProgram.Add_Click({ Browse-AppRoutingProgram })
$btnApplyAppRouting.Add_Click({ Apply-AppRoutingPolicy })
$btnRemoveAppRouting.Add_Click({ Remove-SelectedAppRoutingPolicy })
$btnRefreshAppRouting.Add_Click({
    Refresh-AppRoutingInterfaceList
    [void](Invoke-AppRoutingPolicyRepair -Trigger "ManualRefresh")
    Refresh-AppRoutingRuleList
})
$btnResetWinsock.Add_Click({ Invoke-ResetWinsock })
$btnResetTCP.Add_Click({ Invoke-ResetTCP })
$btnNetworkReset.Add_Click({ Invoke-NetworkReset })
$btnRestoreFirewallBackup.Add_Click({ Select-FirewallBackup })
$btnPing.Add_Click({ Invoke-Ping })
$btnTraceroute.Add_Click({ Invoke-Traceroute })
$btnMtrTrace.Add_Click({ Toggle-MtrTrace })
$btnPortScan.Add_Click({ Invoke-PortScan })
$btnFindFreeAddress.Add_Click({ Invoke-FreeAddressScan })
$btnUseFreeAddress.Add_Click({ Use-FreeAddressSuggestion })
$btnReachabilityWizard.Add_Click({ Invoke-ReachabilityWizard })
$btnPacketCapture.Add_Click({ Toggle-PacketCapture })
$btnOpenCaptureFolder.Add_Click({ Open-PacketCaptureFolder })
$txtPacketCaptureKeep.Add_LostFocus({ Save-PacketCaptureKeepCount })
$txtPacketCaptureKeep.Text = [string]$script:PacketCaptureKeepCount
Update-PacketCaptureStorageText
$btnCableDiagnostics.Add_Click({ Invoke-CableDiagnostics })
$btnNslookup.Add_Click({ Invoke-Nslookup })
$btnRdapLookup.Add_Click({ Invoke-RdapLookup })
$btnAddStaticRoute.Add_Click({ Add-StaticRoute })
$btnRemoveStaticRoute.Add_Click({ Remove-SelectedStaticRoute })
$btnRefreshStaticRoutes.Add_Click({ Refresh-StaticRouteList -ShowOutput })
$btnHostsAddEntry.Add_Click({ Add-HostsEntry })
$btnHostsToggleGroup.Add_Click({ Toggle-SelectedHostsGroup })
$btnHostsRemoveGroup.Add_Click({ Remove-SelectedHostsGroup })
$btnHostsRefresh.Add_Click({ Refresh-HostsGroups })
$btnHostsApply.Add_Click({ Save-HostsGroups })

# Diagnostics button handlers
$btnDiagPing.Add_Click({ Invoke-DiagPingTest })
$btnContinuousPing.Add_Click({ Toggle-ContinuousPing })
$btnLatencyHistogram.Add_Click({ Invoke-LatencyHistogram })
$btnSpeedTest.Add_Click({ Invoke-SpeedTest })
$btnDnsLookup.Add_Click({ Invoke-DnsLookup })
$btnSaveEndpointPolicy.Add_Click({ Save-EndpointPolicySettings })
$btnShowPublicIP.Add_Click({ Update-PublicIP })
$btnSaveDiscordWebhook.Add_Click({ Save-DiscordWebhookSettings })
$btnCheckRelease.Add_Click({ Invoke-CheckRelease })
$btnSaveLocale.Add_Click({ Save-LocaleSelection })
$btnRefreshCapabilities.Add_Click({
    $script:txtCapabilityMatrix.Text = "Scanning capabilities..."
    $checks = Get-CapabilityMatrix
    $report = Format-CapabilityMatrixReport -Checks $checks
    $script:txtCapabilityMatrix.Text = $report
    Write-OperationLog -Action "CapabilityMatrix" -Result "Info" -Detail "$($checks.Count) checks, $(@($checks | Where-Object { -not $_.Available }).Count) unavailable"
    Update-Status "Capability matrix scanned" -Type Success
})
$script:txtReleaseCheckVersion.Text = "Current version: $script:AppVersion"

