param(
    [string]$OutDir = (Join-Path $PSScriptRoot '..\app\src\main\res\drawable')
)

Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

$OutDir = [System.IO.Path]::GetFullPath($OutDir)
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function New-ShieldPath([double]$x, [double]$y, [double]$w, [double]$h) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddLine([float]($x + $w * 0.5), [float]$y, [float]($x + $w), [float]($y + $h * 0.12))
    $p.AddLine([float]($x + $w), [float]($y + $h * 0.12), [float]($x + $w), [float]($y + $h * 0.52))
    $p.AddBezier(
        [float]($x + $w), [float]($y + $h * 0.52),
        [float]($x + $w), [float]($y + $h * 0.80),
        [float]($x + $w * 0.74), [float]($y + $h * 0.94),
        [float]($x + $w * 0.5), [float]($y + $h)
    )
    $p.AddBezier(
        [float]($x + $w * 0.5), [float]($y + $h),
        [float]($x + $w * 0.26), [float]($y + $h * 0.94),
        [float]$x, [float]($y + $h * 0.80),
        [float]$x, [float]($y + $h * 0.52)
    )
    $p.AddLine([float]$x, [float]($y + $h * 0.52), [float]$x, [float]($y + $h * 0.12))
    $p.CloseFigure()
    return $p
}

function New-Canvas([int]$width, [int]$height) {
    $bmp = New-Object System.Drawing.Bitmap $width, $height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    return @($bmp, $g)
}

$bg = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(11, 15, 20))
$accent = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(47, 129, 247))
$white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
$muted = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(139, 152, 165))

# ---- 320x180 TV banner -------------------------------------------------------
$canvas = New-Canvas 320 180
$bmp = $canvas[0]; $g = $canvas[1]
$g.FillRectangle($bg, 0, 0, 320, 180)
$g.FillRectangle($accent, 0, 0, 6, 180)

$shield = New-ShieldPath 26 26 96 128
$g.FillPath($accent, $shield)

$pen = New-Object System.Drawing.Pen -ArgumentList ([System.Drawing.Color]::White), 9
$pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$g.DrawLine($pen, 58, 92, 74, 108)
$g.DrawLine($pen, 74, 108, 100, 72)

$titleFont = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 30, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
$subFont = New-Object System.Drawing.Font -ArgumentList 'Segoe UI', 15, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
$g.DrawString('TV AdBlock', $titleFont, $white, 150, 54)
$g.DrawString('DNS ad blocking', $subFont, $muted, 152, 98)

$bmp.Save((Join-Path $OutDir 'banner.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()

# ---- 256x256 launcher icon ---------------------------------------------------
$canvas = New-Canvas 256 256
$bmp = $canvas[0]; $g = $canvas[1]
$g.FillRectangle($bg, 0, 0, 256, 256)

$shield = New-ShieldPath 38 30 180 196
$g.FillPath($accent, $shield)

$pen2 = New-Object System.Drawing.Pen -ArgumentList ([System.Drawing.Color]::White), 16
$pen2.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen2.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen2.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$g.DrawLine($pen2, 95, 132, 122, 158)
$g.DrawLine($pen2, 122, 158, 168, 104)

$bmp.Save((Join-Path $OutDir 'ic_launcher.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()

Get-ChildItem $OutDir -Filter *.png | ForEach-Object {
    "{0}  {1} bytes" -f $_.Name, $_.Length
}
