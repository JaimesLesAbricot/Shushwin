# Shushwin - génère assets\shushwin.ico (16 à 256 px, images PNG dans un conteneur ICO).
# Carré arrondi en dégradé rose -> violet -> cyan (couleurs du menu), « S » blanc et onde barrée (silence).
# À relancer seulement si le dessin change :  powershell -ExecutionPolicy Bypass -File .\tools\New-Icon.ps1

Add-Type -AssemblyName System.Drawing
$out = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets\shushwin.ico'

function New-IconBitmap([int]$Size) {
    $bmp = New-Object Drawing.Bitmap $Size, $Size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
    $g.Clear([Drawing.Color]::Transparent)

    $m = [Math]::Max(1, [int]($Size * 0.04)); $r = [int]($Size * 0.24); $w = $Size - 2 * $m
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddArc($m, $m, 2 * $r, 2 * $r, 180, 90); $path.AddArc($m + $w - 2 * $r, $m, 2 * $r, 2 * $r, 270, 90)
    $path.AddArc($m + $w - 2 * $r, $m + $w - 2 * $r, 2 * $r, 2 * $r, 0, 90); $path.AddArc($m, $m + $w - 2 * $r, 2 * $r, 2 * $r, 90, 90)
    $path.CloseFigure()
    $brush = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.Point 0, 0), (New-Object Drawing.Point $Size, $Size), ([Drawing.Color]::FromArgb(255, 121, 198)), ([Drawing.Color]::FromArgb(127, 219, 255))
    $blend = New-Object Drawing.Drawing2D.ColorBlend 3
    $blend.Colors = @([Drawing.Color]::FromArgb(255, 121, 198), [Drawing.Color]::FromArgb(199, 146, 234), [Drawing.Color]::FromArgb(127, 219, 255))
    $blend.Positions = @(0.0, 0.5, 1.0)
    $brush.InterpolationColors = $blend
    $g.FillPath($brush, $path)

    # « S » blanc, légèrement décalé à gauche pour laisser la place à l'onde barrée.
    $font = New-Object Drawing.Font 'Segoe UI Black', ([float]($Size * 0.62)), ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object Drawing.StringFormat; $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $rect = New-Object Drawing.RectangleF ([float](-$Size * 0.13)), ([float]($Size * 0.02)), ([float]$Size), ([float]$Size)
    $g.DrawString('S', $font, [Drawing.Brushes]::White, $rect, $fmt)

    if ($Size -ge 32) {
        # Onde (deux arcs) barrée en haut à droite : « coupé, silencieux ».
        $pen = New-Object Drawing.Pen ([Drawing.Color]::White), ([float]([Math]::Max(1.5, $Size * 0.045)))
        $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
        $cx = $Size * 0.60; $cy = $Size * 0.50
        foreach ($k in 0.17, 0.28) { $d = $Size * $k; $g.DrawArc($pen, [float]($cx - $d), [float]($cy - $d), [float](2 * $d), [float](2 * $d), -40, 80) }
        $g.DrawLine($pen, [float]($Size * 0.70), [float]($Size * 0.27), [float]($Size * 0.92), [float]($Size * 0.73))
    }
    $g.Dispose()
    return $bmp
}

$sizes = 16, 24, 32, 48, 64, 128, 256
$images = foreach ($s in $sizes) {
    $b = New-IconBitmap $s
    $ms = New-Object IO.MemoryStream
    $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    , $ms.ToArray()
}

$fs = [IO.File]::Create($out)
$bw = New-Object IO.BinaryWriter $fs
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $data = $images[$i]
    $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s }))); $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$data.Length); $bw.Write([uint32]$offset)
    $offset += $data.Length
}
foreach ($d in $images) { $bw.Write($d) }
$bw.Close()
Write-Host "Icône écrite : $out ($([Math]::Round((Get-Item $out).Length / 1KB)) Ko)"

# Aperçu PNG 256 px à côté du script (non suivi par git) pour vérifier le dessin.
$p = New-IconBitmap 256; $p.Save((Join-Path $PSScriptRoot 'icon-preview.png'), [Drawing.Imaging.ImageFormat]::Png); $p.Dispose()
