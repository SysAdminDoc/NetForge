# ============================================================================
# SHOW WINDOW
# ============================================================================
# Not ShowDialog(): hiding a dialog ends it, so minimizing to the tray would close the app.
$script:WindowLoop = New-Object System.Windows.Threading.DispatcherFrame
$window.Add_Closed({ $script:WindowLoop.Continue = $false })
$window.Show()
[System.Windows.Threading.Dispatcher]::PushFrame($script:WindowLoop)

# PowerShell waits for every running worker before it ends, so one stalled connection would leave a
# hidden process behind. A console the user started NetForge from stays open.
if (Test-ProcessRunsOnlyScript -CommandLine ([Environment]::GetCommandLineArgs()) -CallStack (Get-PSCallStack) -ScriptPath $PSCommandPath) { [Environment]::Exit(0) }
