<#
.SYNOPSIS
Run after editing dns-providers.json: rebuilds the DNS preset table built into NetForge.ps1 and the
catalog's .sha256 sidecar from the JSON. With -Check it changes nothing and exits 1 when either is stale.
#>
param(
    [switch]$Check
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'DnsCatalogTools.ps1')

$catalogPath = Join-Path $repoRoot 'dns-providers.json'
$hashPath = "$catalogPath.sha256"
$scriptPath = Join-Path $repoRoot 'NetForge.ps1'

$catalogText = [System.IO.File]::ReadAllText($catalogPath)
if ($catalogText.Contains("`r")) {
    throw "dns-providers.json must use LF line endings; GitHub serves it that way and the hash covers the bytes."
}
$catalog = $catalogText | ConvertFrom-Json

$scriptText = [System.IO.File]::ReadAllText($scriptPath)
$updatedScript = Update-DnsPresetTableText -ScriptText $scriptText -Catalog $catalog

$sha = [System.Security.Cryptography.SHA256]::Create()
try {
    $hash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($catalogPath))) -replace '-', '').ToLowerInvariant()
} finally {
    $sha.Dispose()
}
$hashLine = "$hash  dns-providers.json"
$currentHashLine = if (Test-Path -LiteralPath $hashPath) { ([System.IO.File]::ReadAllText($hashPath)).Trim() } else { "" }

$tableStale = ($updatedScript -ne $scriptText)
$hashStale = ($currentHashLine -ne $hashLine)

if ($Check) {
    if ($tableStale) { Write-Host "NetForge.ps1 DNS preset table differs from dns-providers.json." }
    if ($hashStale) { Write-Host "dns-providers.json.sha256 does not match dns-providers.json." }
    if ($tableStale -or $hashStale) { exit 1 }
    Write-Host "DNS preset table and catalog hash match dns-providers.json."
    exit 0
}

if ($tableStale) {
    Write-NetForgeText -Path $scriptPath -Text $updatedScript
    Write-Host "Rebuilt the DNS preset table in NetForge.ps1."
    # src\ holds the same script cut into sections, so it takes the new table too.
    & (Join-Path $PSScriptRoot 'Build-NetForge.ps1') -Split -RepoRoot $repoRoot
    if ($LASTEXITCODE -ne 0) { throw "Couldn't update src\ from NetForge.ps1." }
}
if ($hashStale) {
    Write-NetForgeText -Path $hashPath -Text "$hashLine`n"
    Write-Host "Wrote $hashLine"
}
if (-not $tableStale -and -not $hashStale) {
    Write-Host "Nothing to do; NetForge.ps1 and the hash already match dns-providers.json."
}
