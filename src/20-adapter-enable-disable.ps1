# ============================================================================
# ADAPTER ENABLE/DISABLE
# ============================================================================
function Enable-SelectedAdapter {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    Update-Status "Enabling $($adapter.Name)..."
    # The pause gives the adapter a moment to come up before the list is read again.
    Start-CommandWork -Command { param($adapterName) Enable-NetAdapter -Name $adapterName -Confirm:$false -ErrorAction Stop; Start-Sleep -Milliseconds 1000 } -ArgumentList @([string]$adapter.Name) -State @{
        Buttons = @($script:btnEnableAdapter, $script:btnDisableAdapter)
        SuccessMessage = "$($adapter.Name) enabled successfully"
        SuccessType = "Success"
        ErrorFormat = "Error enabling adapter: {0}"
        Refresh = "AdapterList"
    }
}

function Disable-SelectedAdapter {
    $adapter = Get-SelectedAdapter
    if ($null -eq $adapter) {
        Show-MessageBox -Message "Please select a network adapter first." -Title "No Adapter Selected" -Icon Warning
        return
    }

    $result = Show-MessageBox -Message "Disable network adapter '$($adapter.Name)'?`n`nThis will disconnect the network connection." -Title "Confirm" -Buttons YesNo -Icon Warning
    if ($result -ne [System.Windows.MessageBoxResult]::Yes) { return }

    Update-Status "Disabling $($adapter.Name)..."
    Start-CommandWork -Command { param($adapterName) Disable-NetAdapter -Name $adapterName -Confirm:$false -ErrorAction Stop; Start-Sleep -Milliseconds 500 } -ArgumentList @([string]$adapter.Name) -State @{
        Buttons = @($script:btnEnableAdapter, $script:btnDisableAdapter)
        SuccessMessage = "$($adapter.Name) disabled"
        SuccessType = "Success"
        ErrorFormat = "Error disabling adapter: {0}"
        Refresh = "AdapterList"
    }
}

