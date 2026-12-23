# Notes that the window would have opened, and closes it.
Add-TestResult -Name 'Window' -Data @{ Opened = $true }
$window.Close()
