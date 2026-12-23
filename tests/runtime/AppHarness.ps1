# Runs the real NetForge.ps1 in a child Windows PowerShell with its window never shown.
# The copy differs from the shipped script in three places: the elevation block is gone,
# Stubs.ps1 loads after the functions, and a driver script runs in place of the window's own loop.

function New-AppUnderTest {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string]$WorkPath,
        [Parameter(Mandatory = $true)][string]$DriverPath,
        [string[]]$ExtraStubPath = @(),
        [string]$SourcePath = (Join-Path $RepoRoot 'NetForge.ps1')
    )

    $source = [System.IO.File]::ReadAllText($SourcePath)
    $ast = [scriptblock]::Create($source).Ast

    $elevation = $ast.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.IfStatementAst] -and $_.Clauses[0].Item1.Extent.Text -eq '-not $isAdmin'
    }
    # The command-line mode is the first thing that runs after the functions, and it changes the network.
    $commandLine = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text.StartsWith('if (-not [string]::IsNullOrWhiteSpace($ApplyProfile))') }
    $showWindow = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text -eq '$window.Show()' }
    $windowLoop = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text -eq '[System.Windows.Threading.Dispatcher]::PushFrame($script:WindowLoop)' }
    foreach ($found in @($elevation), @($commandLine), @($showWindow), @($windowLoop)) {
        if ($found.Count -ne 1) { throw "NetForge.ps1 no longer has the shape the runtime harness expects." }
    }

    $stubPath = Join-Path $PSScriptRoot 'Stubs.ps1'
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append($source.Substring(0, $elevation.Extent.StartOffset))
    [void]$builder.Append($source.Substring($elevation.Extent.EndOffset, $commandLine.Extent.StartOffset - $elevation.Extent.EndOffset))
    foreach ($path in @($stubPath) + $ExtraStubPath) {
        [void]$builder.Append(". '$($path.Replace("'", "''"))'`n")
    }
    [void]$builder.Append($source.Substring($commandLine.Extent.StartOffset, $showWindow.Extent.StartOffset - $commandLine.Extent.StartOffset))
    [void]$builder.Append(". '$($DriverPath.Replace("'", "''"))'")
    [void]$builder.Append($source.Substring($windowLoop.Extent.EndOffset))

    New-Item -Path $WorkPath -ItemType Directory -Force | Out-Null
    $appPath = Join-Path $WorkPath 'NetForge.ps1'
    [System.IO.File]::WriteAllText($appPath, $builder.ToString(), (New-Object System.Text.UTF8Encoding($false)))

    # netsh accepts interface names that don't exist, so anything but a read stops here. A file on
    # PATH also covers the app's background runspaces, which a stub function wouldn't.
    $binPath = Join-Path $WorkPath 'bin'
    New-Item -Path $binPath -ItemType Directory -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $binPath 'netsh.cmd'), (@(
        '@echo off'
        'for %%a in (%*) do if /i "%%a"=="show" goto show'
        'echo Blocked in tests: request failed'
        'exit /b 1'
        ':show'
        '"%SystemRoot%\System32\netsh.exe" %*'
        'exit /b %errorlevel%'
    ) -join "`r`n"))

    foreach ($item in 'lib', 'strings', 'dns-providers.json', 'dns-providers.json.sha256') {
        Copy-Item -LiteralPath (Join-Path $RepoRoot $item) -Destination $WorkPath -Recurse -Force
    }
    return $appPath
}

function Invoke-AppUnderTest {
    param(
        [Parameter(Mandatory = $true)][string]$AppPath,
        [Parameter(Mandatory = $true)][ValidateSet('File', 'CallOperator')][string]$LaunchMode,
        [string[]]$AppArguments = @()
    )

    $runPath = Join-Path (Split-Path -Parent $AppPath) $LaunchMode
    New-Item -Path (Join-Path $runPath 'AppData') -ItemType Directory -Force | Out-Null
    $reportPath = Join-Path $runPath 'report.json'
    $saved = @{ APPDATA = $env:APPDATA; PATH = $env:PATH; NETFORGE_TEST_REPORT = $env:NETFORGE_TEST_REPORT }
    try {
        $env:APPDATA = Join-Path $runPath 'AppData'
        $env:NETFORGE_TEST_REPORT = $reportPath
        $env:PATH = "$(Join-Path (Split-Path -Parent $AppPath) 'bin');$env:PATH"
        $common = @('-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass')
        $console = if ($LaunchMode -eq 'File') {
            & powershell.exe @common -File $AppPath @AppArguments 2>&1
        } else {
            & powershell.exe @common -Command "& '$($AppPath.Replace("'", "''"))'" 2>&1
        }
        $exitCode = $LASTEXITCODE
        $endedAt = [DateTime]::UtcNow.Ticks
    } finally {
        foreach ($name in $saved.Keys) {
            if ($null -eq $saved[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
            else { Set-Item -LiteralPath "Env:$name" -Value $saved[$name] }
        }
    }

    $report = if (Test-Path -LiteralPath $reportPath) {
        [System.IO.File]::ReadAllText($reportPath) | ConvertFrom-Json
    } else { $null }
    return [pscustomobject]@{
        ExitCode = $exitCode
        EndedAt = $endedAt
        Console = ($console | Out-String)
        Report = $report
    }
}
