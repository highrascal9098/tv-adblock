param(
    [string]$OutDir = (Join-Path $PSScriptRoot '..\app\src\main\res\drawable')
)

Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

$OutDir = [System.IO.Path]::GetFullPath($OutDir)
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function New-Canvas([int]$width, [int]$height) {
    $bmp = New-Object System.Drawing.Bitmap $width, $height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    return @($bmp, $g)
}

function New-RoundedRect([double]$x, [double]$y, [double]$w, [double]$h, [double]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc([float]$x, [float]$y, [float]$d, [float]$d, 180, 90)
    $p.AddArc([float]($x + $w - $d), [float]$y, [float]$d, [float]$d, 270, 90)
    $p.AddArc([float]($x + $w - $d), [float]($y + $h - $d), [float]$d, [float]$d, 0, 90)
    $p.AddArc([float]$x, [float]($y + $h - $d), [float]$d, [float]$d, 90, 90)
    $p.CloseFigure()
    return $p
}

$bg = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(11, 15, 20))
$accent = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(47, 129, 247))
$white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
$muted = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(139, 152, 165))
$dark = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(8, 11, 15))

$center = New-Object System.Drawing.StringFormat
$center.Alignment = [System.Drawing.StringAlignment]::Center
$center.LineAlignment = [System.Drawing.StringAlignment]::Center

# ---- 320x180 TV banner -------------------------------------------------------
$canvas = New-Canvas 320 180
$bmp = $canvas[0]; $g = $canvas[1]
$g.FillRectangle($bg, 0, 0, 320, 180)
$g.FillRectangle($accent, 0, 0, 6, 180)

$keypad = New-RoundedRect 26 28 96 124 20
$g.FillPath($accent, $keypad)
$numFont = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 34, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
$g.DrawString('200', $numFont, $white, (New-Object System.Drawing.RectangleF 26, 28, 96, 124), $center)

$titleFont = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 25, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
$subFont = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 14, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
$g.DrawString('TV Shortcuts', $titleFont, $white, 142, 52)
$g.DrawString('Remote number shortcuts', $subFont, $muted, 144, 94)

$bmp.Save((Join-Path $OutDir 'banner.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()

# ---- 256x256 launcher icon ---------------------------------------------------
$canvas = New-Canvas 256 256
$bmp = $canvas[0]; $g = $canvas[1]
$g.FillRectangle($bg, 0, 0, 256, 256)

$keypad = New-RoundedRect 38 34 180 188 36
$g.FillPath($accent, $keypad)
$numFont2 = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 58, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
$g.DrawString('200', $numFont2, $dark, (New-Object System.Drawing.RectangleF 38, 34, 180, 188), $center)

$bmp.Save((Join-Path $OutDir 'ic_launcher.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()

Get-ChildItem $OutDir -Filter *.png | ForEach-Object {
    "{0}  {1} bytes" -f $_.Name, $_.Length
}
