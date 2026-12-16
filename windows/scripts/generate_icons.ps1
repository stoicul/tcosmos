param(
    [string]$OutDir = "$PSScriptRoot\..\apps\desktop\src-tauri\icons"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

if (-not (Test-Path $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

function New-RoundedRectPath {
    param([float]$x, [float]$y, [float]$w, [float]$h, [float]$r)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function Render-TCosmosIcon {
    param([int]$Size)

    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear([System.Drawing.Color]::Transparent)

    $s = [float]$Size
    $scale = 1.10
    $p = { param([float]$v) return ((($v - 50.0) * $scale) + 50.0) * 0.01 * $s }
    $d = { param([float]$v) return ($v * $scale) * 0.01 * $s }

    # 1. Rounded dark-navy card (#121726) with royal-blue border (#2463EB @ 82%)
    $margin = & $p 6.0
    $cardSize = & $d 88.0
    $radius = & $d 22.0
    $cardPath = New-RoundedRectPath -x $margin -y $margin -w $cardSize -h $cardSize -r $radius

    $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 18, 23, 38))
    $g.FillPath($bgBrush, $cardPath)

    $borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(209, 36, 99, 235), [Math]::Max(1.5, (& $d 2.0)))
    $g.DrawPath($borderPen, $cardPath)

    # 2. Tilted sky-cyan orbital ring (-32 deg in Y-down matches +32 deg in Y-up)
    $ringState = $g.Save()
    $g.TranslateTransform($s * 0.5, $s * 0.5)
    $g.RotateTransform(-32.0)
    $ringPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 56, 189, 248), [Math]::Max(2.0, (& $d 4.5)))
    $ringW = & $d 76.0
    $ringH = & $d 28.0
    $g.DrawEllipse($ringPen, (-$ringW * 0.5), (-$ringH * 0.5), $ringW, $ringH)
    $g.Restore($ringState)

    # 3. Planet core with radial halo (#1E3A5F -> #141A29) + royal-blue ring (#2463EB)
    $coreR = & $d 22.0
    $coreX = ($s * 0.5) - $coreR
    $coreY = ($s * 0.5) - $coreR
    $coreD = $coreR * 2.0

    $corePath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $corePath.AddEllipse($coreX, $coreY, $coreD, $coreD)
    $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($corePath)
    $pgb.CenterPoint = New-Object System.Drawing.PointF((& $p 50.0), (& $p 45.0))
    $pgb.CenterColor = [System.Drawing.Color]::FromArgb(255, 30, 58, 95)
    $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(255, 20, 26, 41))
    $g.FillPath($pgb, $corePath)

    $corePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 36, 99, 235), [Math]::Max(2.0, (& $d 5.0)))
    $g.DrawEllipse($corePen, $coreX, $coreY, $coreD, $coreD)

    # 4. Scientific serifed lab 't' (#F0F9FF)
    $tPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $tPath.StartFigure()
    $tPath.AddLine((& $p 48.0), (& $p 36.0), (& $p 48.0), (& $p 42.2))
    $tPath.AddLine((& $p 48.0), (& $p 42.2), (& $p 54.0), (& $p 42.2))
    $tPath.AddLine((& $p 54.0), (& $p 42.2), (& $p 54.0), (& $p 45.4))
    $tPath.AddLine((& $p 54.0), (& $p 45.4), (& $p 48.0), (& $p 45.4))
    $tPath.AddLine((& $p 48.0), (& $p 45.4), (& $p 48.0), (& $p 55.2))
    $tPath.AddBezier((& $p 48.0), (& $p 55.2), (& $p 48.0), (& $p 57.8), (& $p 49.5), (& $p 59.1), (& $p 52.3), (& $p 59.1))
    $tPath.AddBezier((& $p 52.3), (& $p 59.1), (& $p 53.6), (& $p 59.1), (& $p 54.8), (& $p 58.8), (& $p 55.8), (& $p 58.2))
    $tPath.AddLine((& $p 55.8), (& $p 58.2), (& $p 56.8), (& $p 61.2))
    $tPath.AddBezier((& $p 56.8), (& $p 61.2), (& $p 55.3), (& $p 62.0), (& $p 53.4), (& $p 62.5), (& $p 51.3), (& $p 62.5))
    $tPath.AddBezier((& $p 51.3), (& $p 62.5), (& $p 46.4), (& $p 62.5), (& $p 44.0), (& $p 59.9), (& $p 44.0), (& $p 55.3))
    $tPath.AddLine((& $p 44.0), (& $p 55.3), (& $p 44.0), (& $p 45.4))
    $tPath.AddLine((& $p 44.0), (& $p 45.4), (& $p 40.3), (& $p 45.4))
    $tPath.AddBezier((& $p 40.3), (& $p 45.4), (& $p 40.5), (& $p 43.7), (& $p 41.6), (& $p 42.5), (& $p 44.0), (& $p 42.2))
    $tPath.AddLine((& $p 44.0), (& $p 42.2), (& $p 44.0), (& $p 37.8))
    $tPath.CloseFigure()

    $glyphBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 240, 249, 255))
    $g.FillPath($glyphBrush, $tPath)

    # 5. Crossbar-tip cyan node + soft halo
    $nodeCx = & $p 57.6
    $nodeCy = & $p 43.8

    $haloR = [Math]::Max(2.2, (& $d 4.4))
    $haloBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(56, 56, 189, 248))
    $g.FillEllipse($haloBrush, ($nodeCx - $haloR), ($nodeCy - $haloR), ($haloR * 2.0), ($haloR * 2.0))

    $nodeR = [Math]::Max(1.4, (& $d 2.5))
    $nodeBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 56, 189, 248))
    $g.FillEllipse($nodeBrush, ($nodeCx - $nodeR), ($nodeCy - $nodeR), ($nodeR * 2.0), ($nodeR * 2.0))

    $nodeBrush.Dispose(); $haloBrush.Dispose()
    $glyphBrush.Dispose(); $tPath.Dispose()
    $corePen.Dispose(); $pgb.Dispose(); $corePath.Dispose()
    $ringPen.Dispose()
    $borderPen.Dispose(); $bgBrush.Dispose(); $cardPath.Dispose()
    $g.Dispose()

    return $bmp
}

function Save-PngIcon {
    param([int]$Size, [string]$Path)
    $bmp = Render-TCosmosIcon -Size $Size
    $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Save-MultiSizeIco {
    param([int[]]$Sizes, [string]$Path)
    $frames = @()
    foreach ($sz in $Sizes) {
        $bmp = Render-TCosmosIcon -Size $sz
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $frames += @{
            Size = $sz
            Bytes = $ms.ToArray()
        }
        $ms.Dispose()
    }

    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $bw = New-Object System.IO.BinaryWriter($fs)

    $bw.Write([uint16]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]$frames.Count)

    $offset = 6 + (16 * $frames.Count)
    foreach ($f in $frames) {
        $dim = if ($f.Size -ge 256) { [byte]0 } else { [byte]$f.Size }
        $bw.Write($dim)
        $bw.Write($dim)
        $bw.Write([byte]0)
        $bw.Write([byte]0)
        $bw.Write([uint16]1)
        $bw.Write([uint16]32)
        $bw.Write([uint32]$f.Bytes.Length)
        $bw.Write([uint32]$offset)
        $offset += $f.Bytes.Length
    }

    foreach ($f in $frames) {
        $bw.Write($f.Bytes)
    }

    $bw.Flush()
    $bw.Dispose()
    $fs.Dispose()
}

Save-PngIcon -Size 32 -Path (Join-Path $OutDir "32x32.png")
Save-PngIcon -Size 128 -Path (Join-Path $OutDir "128x128.png")
Save-PngIcon -Size 512 -Path (Join-Path $OutDir "icon.png")
Save-MultiSizeIco -Sizes @(16, 20, 24, 32, 40, 48, 64, 128, 256) -Path (Join-Path $OutDir "icon.ico")

Get-ChildItem $OutDir | Select-Object Name, Length
