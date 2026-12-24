# Renders the window in every theme, normal and compact, and records what the picture and the
# accessibility metadata look like. Set NETFORGE_SHOWCASE_PATH to also save the README screenshot.

function Get-WindowRender {
    param([int]$Width = 1200, [int]$Height = 860)

    $root = $window.Content
    $size = New-Object System.Windows.Size($Width, $Height)
    $root.Measure($size)
    $root.Arrange((New-Object System.Windows.Rect($size)))
    $root.UpdateLayout()
    [void](Wait-AppCondition -TimeoutSeconds 1 -Condition { $false })
    $root.UpdateLayout()

    # Background first, then the content at its arranged size. A VisualBrush would stretch the
    # content's full bounds into the frame and squash the text.
    $background = New-Object System.Windows.Media.DrawingVisual
    $context = $background.RenderOpen()
    $context.DrawRectangle($window.Background, $null, (New-Object System.Windows.Rect($size)))
    $context.Close()
    $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($Width, $Height, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($background)
    $bitmap.Render($root)
    return $bitmap
}

function Get-RenderStats {
    param($Bitmap)

    $stride = $Bitmap.PixelWidth * 4
    $pixels = New-Object byte[] ($stride * $Bitmap.PixelHeight)
    $Bitmap.CopyPixels($pixels, $stride, 0)
    $colors = New-Object 'System.Collections.Generic.HashSet[int]'
    $light = 0
    $samples = 0
    for ($offset = 0; $offset -lt $pixels.Length; $offset += 4 * 97) {
        $b = $pixels[$offset]; $g = $pixels[$offset + 1]; $r = $pixels[$offset + 2]
        [void]$colors.Add(($r -shl 16) -bor ($g -shl 8) -bor $b)
        if ((0.2126 * $r + 0.7152 * $g + 0.0722 * $b) -gt 235) { $light++ }
        $samples++
    }
    return @{ Colors = $colors.Count; LightShare = [Math]::Round($light / [double]$samples, 3) }
}

function Save-Render {
    param($Bitmap, [string]$Path)
    $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($Bitmap))
    $stream = [System.IO.File]::Create($Path)
    try { $encoder.Save($stream) } finally { $stream.Close() }
}

if (Get-Command Set-ShowcaseStatusBar -ErrorAction SilentlyContinue) {
    # Let the startup lookups finish first, or they overwrite the made-up values.
    [void](Wait-AppCondition -TimeoutSeconds 8 -Condition { $false })
    Set-ShowcaseStatusBar
}
if ($env:NETFORGE_SHOWCASE_PATH) {
    Save-Render -Bitmap (Get-WindowRender -Width 1200 -Height 860) -Path $env:NETFORGE_SHOWCASE_PATH
}

$renders = @()
$sizes = @()
[void](Get-WindowRender)
foreach ($themeName in @((Get-UiThemeCatalog).Keys)) {
    foreach ($compact in $false, $true) {
        Apply-UiTheme -ThemeName $themeName
        Apply-CompactMode -Enabled $compact
        $stats = Get-RenderStats -Bitmap (Get-WindowRender)
        $renders += "$themeName|$compact|$($stats.Colors)|$($stats.LightShare)"
        $sizes += "$compact|$($script:btnRefresh.FontSize)|$($script:btnRefresh.Padding.Left)"
    }
}
Apply-CompactMode -Enabled $false
$sizes += "restored|$($script:btnRefresh.FontSize)|$($script:btnRefresh.Padding.Left)"

$missingNames = @()
foreach ($controlName in $script:AccessibilityNames.Keys) {
    $control = $window.FindName($controlName)
    if ($null -eq $control) { $missingNames += "$controlName (no control)"; continue }
    if ([string]::IsNullOrWhiteSpace([System.Windows.Automation.AutomationProperties]::GetName($control))) { $missingNames += "$controlName (no name)" }
}
$tabIndexes = @($script:AccessibilityTabOrder | ForEach-Object { $window.FindName($_) } | Where-Object { $_ -is [System.Windows.Controls.Control] } | ForEach-Object { $_.TabIndex })
$focusless = @($script:AccessibilityTabOrder | ForEach-Object { $window.FindName($_) } | Where-Object { $_ -is [System.Windows.Controls.Control] -and $null -eq $_.FocusVisualStyle } | ForEach-Object { $_.Name })

Add-TestResult -Name 'Render' -Data @{
    Renders = $renders
    Sizes = $sizes
    MissingNames = $missingNames
    TabIndexCount = $tabIndexes.Count
    UniqueTabIndexes = @($tabIndexes | Select-Object -Unique).Count
    NoFocusOutline = $focusless
}
