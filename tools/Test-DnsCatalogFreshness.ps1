<#
.SYNOPSIS
Checks dns-providers.json: schema, capability and endpoint consistency, shared addresses, the hash sidecar
and the table built into NetForge.ps1. -Live also sends one query to every preset address over UDP 53 and
to every DoH and DoT endpoint, and lists the ones that don't answer.
#>
param(
    [switch]$RegenerateHash,
    [switch]$Live
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$catalogPath = Join-Path $repoRoot 'dns-providers.json'
$hashPath = "$catalogPath.sha256"
$scriptPath = Join-Path $repoRoot 'NetForge.ps1'

if (-not (Test-Path -LiteralPath $catalogPath)) {
    throw "dns-providers.json was not found at $catalogPath."
}

$source = Get-Content -Raw $scriptPath
$ast = [scriptblock]::Create($source).Ast
foreach ($functionName in @('Test-ValidIPv4Address', 'Test-ValidIP', 'Test-DohTemplate', 'ConvertTo-DotHostValue', 'Test-DotHost', 'Test-DnsProviderEntry', 'Format-DnsCatalogFreshnessReport', 'ConvertFrom-DnsProviderCatalog', 'Test-DnsCatalogIntegrity', 'Get-FileSha256', 'New-DnsQueryMessage')) {
    $functionAst = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true)
    if ($null -eq $functionAst) { throw "Function '$functionName' was not found in NetForge.ps1." }
    Invoke-Expression "function global:$functionName $($functionAst.Body.Extent.Text)"
}

$catalog = Get-Content -Raw -LiteralPath $catalogPath | ConvertFrom-Json
$conversion = ConvertFrom-DnsProviderCatalog -Catalog $catalog
$providers = @($catalog.Providers)

$issues = @()
if (-not $conversion.IsValid) {
    $issues += "Schema validation: $($conversion.Message)"
}

foreach ($provider in $providers) {
    $entryIssues = @(Test-DnsProviderEntry -Provider $provider)
    $issues += $entryIssues
}

. (Join-Path $PSScriptRoot 'DnsCatalogTools.ps1')
$issues += @(Find-DnsCatalogDuplicateAddresses -Catalog $catalog)
if ((Update-DnsPresetTableText -ScriptText $source -Catalog $catalog) -ne $source) {
    $issues += "The DNS preset table in NetForge.ps1 differs from dns-providers.json. Run tools/Sync-DnsPresetTable.ps1."
}

$integrity = Test-DnsCatalogIntegrity -CatalogPath $catalogPath -HashPath $hashPath
$catalogHash = $integrity.Hash

if (-not $integrity.IsValid) {
    if ($RegenerateHash) {
        $hashLine = "$catalogHash  dns-providers.json"
        Set-Content -LiteralPath $hashPath -Value $hashLine -Encoding UTF8 -NoNewline
        Write-Host "Regenerated $hashPath"
        Write-Host "  $hashLine"
    } else {
        $issues += "Hash mismatch: $($integrity.Message) Run with -RegenerateHash to update."
    }
}

$report = Format-DnsCatalogFreshnessReport -TotalProviders $providers.Count -Issues $issues -CatalogHash $catalogHash
Write-Host $report

$liveSilent = 0
if ($Live) {
    $liveResults = @(Invoke-DnsCatalogLiveCheck -Catalog $catalog)
    $liveSilent = @($liveResults | Where-Object { -not $_.Answered -and -not $_.Skipped }).Count
    Write-Host (Format-DnsCatalogLiveReport -Results $liveResults)
}

if ($issues.Count -gt 0 -or $liveSilent -gt 0) {
    exit 1
}
