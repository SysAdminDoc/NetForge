<#
.SYNOPSIS
Builds NetForge.ps1 from the section files in src\, or splits NetForge.ps1 back into them.

.DESCRIPTION
NetForge ships as one script, but its source is kept in src\ as one file per section, cut at the
"# ====" section banners. Building joins the files in name order, byte for byte, so the shipped
NetForge.ps1 is exactly the sum of its parts.

  .\tools\Build-NetForge.ps1          writes NetForge.ps1 from src\
  .\tools\Build-NetForge.ps1 -Check   exits 1 when NetForge.ps1 and src\ differ
  .\tools\Build-NetForge.ps1 -Split   rewrites src\ from NetForge.ps1, after editing NetForge.ps1 itself

A new section starts wherever a banner is added:

  # ============================================================================
  # SECTION NAME
  # ============================================================================
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Split,
    [string]$RepoRoot = ""
)

$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 leaves $PSScriptRoot empty in param() defaults under -File.
if ([string]::IsNullOrWhiteSpace($RepoRoot)) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$scriptPath = Join-Path $RepoRoot 'NetForge.ps1'
$sourcePath = Join-Path $RepoRoot 'src'
$partPattern = '^\d{2}-[a-z0-9-]+\.ps1$'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-NetForgeSections {
    param([string]$Text)

    $banners = [regex]::Matches($Text, '(?m)^# ={20,}\n# (?<name>[^\n]+)\n# ={20,}\n')
    $starts = @(0) + @($banners | ForEach-Object { $_.Index })
    $names = @('header') + @($banners | ForEach-Object { $_.Groups['name'].Value })
    $sections = @()
    for ($index = 0; $index -lt $starts.Count; $index++) {
        $end = if ($index + 1 -lt $starts.Count) { $starts[$index + 1] } else { $Text.Length }
        if ($end -le $starts[$index]) { continue }
        $words = @(($names[$index].ToLowerInvariant() -replace '[^a-z0-9]+', ' ').Trim() -split ' ' | Where-Object { $_ } | Select-Object -First 4)
        $slug = if ($words.Count -gt 0) { $words -join '-' } else { 'section' }
        $sections += [pscustomobject]@{
            FileName = '{0:D2}-{1}.ps1' -f $sections.Count, $slug
            Text = $Text.Substring($starts[$index], $end - $starts[$index])
        }
    }
    if ($sections.Count -gt 100) { throw "NetForge.ps1 has $($sections.Count) sections; the two-digit file names stop at 99." }
    return $sections
}

function Get-SourceParts {
    if (-not (Test-Path -LiteralPath $sourcePath)) { throw "src\ was not found. Run tools\Build-NetForge.ps1 -Split once to create it." }
    $parts = @(Get-ChildItem -LiteralPath $sourcePath -Filter '*.ps1' | Where-Object { $_.Name -match $partPattern } | Sort-Object -Property Name)
    if ($parts.Count -eq 0) { throw "src\ holds no section files." }
    return $parts
}

function Get-BuiltBytes {
    $stream = New-Object System.IO.MemoryStream
    try {
        foreach ($part in Get-SourceParts) {
            $bytes = [System.IO.File]::ReadAllBytes($part.FullName)
            $stream.Write($bytes, 0, $bytes.Length)
        }
        return , $stream.ToArray()
    } finally {
        $stream.Dispose()
    }
}

if ($Check -and $Split) { throw "Use -Check or -Split, not both." }

if ($Split) {
    $text = $utf8.GetString([System.IO.File]::ReadAllBytes($scriptPath))
    $sections = @(Get-NetForgeSections -Text $text)
    $null = New-Item -Path $sourcePath -ItemType Directory -Force
    foreach ($old in @(Get-ChildItem -LiteralPath $sourcePath -Filter '*.ps1' | Where-Object { $_.Name -match $partPattern })) {
        Remove-Item -LiteralPath $old.FullName -Force
    }
    foreach ($section in $sections) {
        [System.IO.File]::WriteAllBytes((Join-Path $sourcePath $section.FileName), $utf8.GetBytes($section.Text))
    }
    Write-Host "Split NetForge.ps1 into $($sections.Count) files in src\."
    exit 0
}

$built = Get-BuiltBytes
[byte[]]$current = New-Object byte[] 0
if (Test-Path -LiteralPath $scriptPath) { $current = [System.IO.File]::ReadAllBytes($scriptPath) }
$same = [System.Linq.Enumerable]::SequenceEqual([byte[]]$built, [byte[]]$current)

if ($Check -and -not $same) {
    # A release package signs its copy of NetForge.ps1, which appends an Authenticode block. Compare without it.
    $currentText = $utf8.GetString($current)
    $unsigned = [regex]::Replace($currentText, '(\r?\n)?# SIG # Begin signature block\r?\n(# [A-Za-z0-9+/=]*\r?\n)*# SIG # End signature block\r?\n?$', '')
    if ($unsigned.Length -ne $currentText.Length) {
        $same = [System.Linq.Enumerable]::SequenceEqual([byte[]]$built, [byte[]]$utf8.GetBytes($unsigned))
    }
}

if ($Check) {
    if ($same) {
        Write-Host "NetForge.ps1 matches src\."
        exit 0
    }
    Write-Host "NetForge.ps1 and src\ differ. Run tools\Build-NetForge.ps1 after editing src\, or tools\Build-NetForge.ps1 -Split after editing NetForge.ps1."
    exit 1
}

if ($same) {
    Write-Host "NetForge.ps1 already matches src\."
    exit 0
}
[System.IO.File]::WriteAllBytes($scriptPath, $built)
Write-Host "Built NetForge.ps1 from $(@(Get-SourceParts).Count) files in src\."
