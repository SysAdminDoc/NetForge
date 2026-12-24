# ============================================================================
# WINDOW INITIALIZATION
# ============================================================================
[void](Initialize-StringResources -Locale $script:UiLocale)
Invoke-XamlLocalization -XamlDocument $xaml
$resolvedTheme = (Get-UiThemeCatalog)[(Resolve-UiThemeName -Name $script:UiTheme)]
if ($resolvedTheme -and $resolvedTheme.BgPrimary) {
    $xaml.Window.Background = $resolvedTheme.BgPrimary
}
$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

                try {
                    $brandingIconPath = Join-Path $PSScriptRoot 'icon.ico'
                    if (Test-Path $brandingIconPath) {
                        $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($brandingIconPath)))
                    }
                } catch {
                    Write-Warning "NetForge icon load failed: $($_.Exception.Message)"
                }

# Get all named controls
$xaml.SelectNodes("//*[@*[contains(translate(name(.),'n','N'),'Name')]]") | ForEach-Object {
    $name = $_.Name
    Set-Variable -Name $name -Value $window.FindName($name) -Scope Script
}

