# ============================================================================
# INITIALIZATION
# ============================================================================
# Another NetForge window could be connecting right now, so leave a new file alone.
Remove-WifiProfileFiles -OlderThanMinutes 1
Refresh-AdapterList
Initialize-DnsPresetCatalog
Refresh-DnsPresets
Show-DohConfiguration
Show-DotConfiguration
Refresh-ProfileList
Update-ProfileStoreDisplay
Initialize-AccessibilityMetadata
Apply-Localization
Initialize-ThemeSelector
Initialize-CompactModeControl
Initialize-SystemTray
Initialize-EndpointPolicyControls
Initialize-LocaleSelector
Initialize-DiscordWebhookControls
Initialize-AppRoutingControls
Show-RestoreSnapshotButtonState
Initialize-TimedRevertControls
Resume-PendingRevert
$userContextNotice = Get-UserContextNotice -Context $script:UserContext -ConfigPath $script:ConfigPath
if ($userContextNotice) {
    Write-OperationLog -Action "Elevation context" -Result "SeparateAccount" -Detail $userContextNotice
    Update-Status $userContextNotice -Type Warning
}
Update-ConnectionStatus
Show-WifiActionState
Update-RdpProfileControls
Invoke-WifiNetworkScan
Invoke-AutoApplyProfile -Trigger "Startup"
Invoke-ScheduledProfileSwitch -Trigger "Startup"

# Select first adapter if available
if ($lstAdapters.Items.Count -gt 0) {
    $lstAdapters.SelectedIndex = 0
}

if (-not [string]::IsNullOrWhiteSpace($script:SettingsLoadWarning)) {
    Update-Status $script:SettingsLoadWarning -Type Warning
}

