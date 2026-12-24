# ============================================================================
# ELEVATION CHECK
# ============================================================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $scriptPath = $MyInvocation.MyCommand.Path
    if ($scriptPath) {
        function ConvertTo-ElevationArgument {
            param([string]$Value)

            $text = [string]$Value
            if ($text -match '[\s"]') {
                $escaped = $text -replace '(\\+)$', '$1$1'
                return '"' + ($escaped -replace '"', '\"') + '"'
            }
            return $text
        }

        $cliMode = -not [string]::IsNullOrWhiteSpace($ApplyProfile) -or -not [string]::IsNullOrWhiteSpace($RestoreSnapshot)
        $arguments = @(
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            (ConvertTo-ElevationArgument -Value $scriptPath)
        )
        if (-not [string]::IsNullOrWhiteSpace($ApplyProfile)) {
            $arguments += "-ApplyProfile"
            $arguments += (ConvertTo-ElevationArgument -Value $ApplyProfile)
        }
        if (-not [string]::IsNullOrWhiteSpace($AdapterName)) {
            $arguments += "-AdapterName"
            $arguments += (ConvertTo-ElevationArgument -Value $AdapterName)
        }
        if (-not [string]::IsNullOrWhiteSpace($RestoreSnapshot)) {
            $arguments += "-RestoreSnapshot"
            $arguments += (ConvertTo-ElevationArgument -Value $RestoreSnapshot)
        }
        if ($Silent) { $arguments += "-Silent" }
        if ($Debug) { $arguments += "-Debug" }

        $startArgs = @{
            FilePath = "powershell.exe"
            ArgumentList = ($arguments -join " ")
            Verb = "RunAs"
        }
        if ($cliMode) {
            $startArgs["Wait"] = $true
            $startArgs["PassThru"] = $true
        }

        $process = Start-Process @startArgs
        if ($cliMode -and $process) {
            exit $process.ExitCode
        }
    } else {
        Write-Host "Please run this script as Administrator." -ForegroundColor Red
        pause
    }
    exit
}

