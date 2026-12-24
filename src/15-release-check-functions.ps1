# ============================================================================
# RELEASE CHECK FUNCTIONS
# ============================================================================
function Compare-VersionStrings {
    param(
        [string]$Current,
        [string]$Latest
    )

    if ([string]::IsNullOrWhiteSpace($Current) -or [string]::IsNullOrWhiteSpace($Latest)) {
        return [pscustomobject]@{ Result = "Unknown"; Message = "Version comparison requires both current and latest values." }
    }

    $cleanCurrent = $Current.TrimStart('v', 'V')
    $cleanLatest = $Latest.TrimStart('v', 'V')

    try {
        $currentVersion = [version]$cleanCurrent
        $latestVersion = [version]$cleanLatest
    } catch {
        if ($cleanCurrent -eq $cleanLatest) {
            return [pscustomobject]@{ Result = "Current"; Message = "Running latest version ($cleanCurrent)." }
        }
        return [pscustomobject]@{ Result = "Unknown"; Message = "Could not parse version strings: $cleanCurrent vs $cleanLatest." }
    }

    if ($currentVersion -eq $latestVersion) {
        return [pscustomobject]@{ Result = "Current"; Message = "Running latest version ($cleanCurrent)." }
    } elseif ($currentVersion -lt $latestVersion) {
        return [pscustomobject]@{ Result = "UpdateAvailable"; Message = "Update available: $cleanCurrent -> $cleanLatest." }
    } else {
        return [pscustomobject]@{ Result = "Ahead"; Message = "Running ahead of latest release ($cleanCurrent > $cleanLatest)." }
    }
}

function Select-ReleaseAssets {
    param([object[]]$Assets)

    if ($null -eq $Assets -or $Assets.Count -eq 0) {
        return [pscustomobject]@{ ZipAsset = $null; ChecksumAsset = $null }
    }

    $zipAsset = $Assets | Where-Object { $_.name -match '\.zip$' } | Select-Object -First 1
    $checksumAsset = $Assets | Where-Object { $_.name -match '\.sha256$' } | Select-Object -First 1

    return [pscustomobject]@{
        ZipAsset = if ($zipAsset) { [pscustomobject]@{ Name = $zipAsset.name; Size = $zipAsset.size; DownloadUrl = $zipAsset.browser_download_url } } else { $null }
        ChecksumAsset = if ($checksumAsset) { [pscustomobject]@{ Name = $checksumAsset.name; Size = $checksumAsset.size; DownloadUrl = $checksumAsset.browser_download_url } } else { $null }
    }
}

function Format-ReleaseCheckReport {
    param(
        [string]$CurrentVersion,
        [pscustomobject]$ReleaseData,
        [pscustomobject]$VersionComparison,
        [pscustomobject]$Assets
    )

    $lines = @()
    $lines += "Release check at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    $lines += ""
    $lines += "Current version: $CurrentVersion"

    if ($null -ne $ReleaseData) {
        $lines += "Latest release: $($ReleaseData.TagName)"
        if ($ReleaseData.PublishedAt) { $lines += "Published: $($ReleaseData.PublishedAt)" }
    }

    $lines += ""
    $lines += "Status: $($VersionComparison.Message)"

    if ($null -ne $Assets) {
        $lines += ""
        if ($Assets.ZipAsset) {
            $sizeMb = if ($Assets.ZipAsset.Size -gt 0) { " ({0:N1} MB)" -f ($Assets.ZipAsset.Size / 1MB) } else { "" }
            $lines += "Package: $($Assets.ZipAsset.Name)$sizeMb"
        } else {
            $lines += "Package: No zip asset found in release."
        }
        if ($Assets.ChecksumAsset) {
            $lines += "Checksum: $($Assets.ChecksumAsset.Name)"
        } else {
            $lines += "Checksum: No .sha256 asset found in release."
        }
    }

    return ($lines -join "`n")
}

function Complete-ReleaseCheck {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:btnCheckRelease.IsEnabled = $true

    $release = @($Result)[0]
    if ($ErrorMessage -or -not $release -or -not $release.Success) {
        $reason = if ($ErrorMessage) { $ErrorMessage } elseif ($release -and $release.Error) { $release.Error } else { "No response from GitHub API." }
        $script:txtReleaseCheckOutput.Text = "Release check failed: $reason"
        Write-OperationLog -Action "ReleaseCheck" -Result "Error" -Detail $reason
        Update-Status "Release check failed" -Type Error
        return
    }

    $releaseData = [pscustomobject]@{
        TagName = $release.TagName
        PublishedAt = $release.PublishedAt
        HtmlUrl = $release.HtmlUrl
    }
    $versionComparison = Compare-VersionStrings -Current $script:AppVersion -Latest $release.TagName
    $assets = Select-ReleaseAssets -Assets $release.Assets
    $script:txtReleaseCheckOutput.Text = Format-ReleaseCheckReport -CurrentVersion $script:AppVersion -ReleaseData $releaseData -VersionComparison $versionComparison -Assets $assets
    Write-OperationLog -Action "ReleaseCheck" -Result "Info" -Detail "$($versionComparison.Result): current=$script:AppVersion latest=$($release.TagName)"

    if ($versionComparison.Result -eq "UpdateAvailable") {
        Update-Status "Update available: $($release.TagName)" -Type Warning
    } else {
        Update-Status "Release check complete: $($versionComparison.Message)" -Type Success
    }
}

function Invoke-CheckRelease {
    $script:txtReleaseCheckVersion.Text = "Current version: $script:AppVersion"

    if (-not $script:ReleaseCheckEnabled) {
        $script:txtReleaseCheckOutput.Text = Get-UiString -Key "message.releaseCheckOff" -DefaultValue "Release check is off in the endpoint policy on the Diagnostics tab. GitHub wasn't contacted."
        Update-Status "Release check skipped: endpoint policy disabled" -Type Warning
        return
    }

    $script:btnCheckRelease.IsEnabled = $false
    $script:txtReleaseCheckOutput.Text = "Checking latest release..."
    Update-Status "Checking latest GitHub release..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($AppVersion)
        try {
            [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
            $url = "https://api.github.com/repos/SysAdminDoc/NetForge/releases/latest"
            $headers = @{ "User-Agent" = "NetForge/$AppVersion" }
            $response = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 15 -ErrorAction Stop

            return [pscustomobject]@{
                Success = $true
                TagName = [string]$response.tag_name
                PublishedAt = [string]$response.published_at
                HtmlUrl = [string]$response.html_url
                Assets = @($response.assets | ForEach-Object {
                    [pscustomobject]@{
                        name = [string]$_.name
                        size = [long]$_.size
                        browser_download_url = [string]$_.browser_download_url
                    }
                })
                Error = $null
            }
        } catch {
            return [pscustomobject]@{
                Success = $false
                TagName = $null
                PublishedAt = $null
                HtmlUrl = $null
                Assets = @()
                Error = $_.Exception.Message
            }
        }
    }).AddArgument($script:AppVersion)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-ReleaseCheck'
}

