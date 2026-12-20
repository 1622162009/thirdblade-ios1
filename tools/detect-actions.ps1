# 从帧序列里自动找动作边界：相邻帧像素差 + 自适应阈值
# 输出 Assets\Extracted\actions.json，供 Web 与 iOS 共用
param(
  [string]$Root = 'C:\Users\z\Documents\deepseek-harness\default-workspace\thirdblade_ios\Assets\Extracted',
  [string[]]$Atlases = @('kale_2hsword','zombie_male','zombie_female','zombie_hunter','mon_mutant','arcade_a_01'),
  [int]$Size = 16,
  [double]$Sigma = 1.2
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$man = Get-Content (Join-Path $Root 'manifest.json') -Raw | ConvertFrom-Json
$byAtlas = @{}
foreach ($a in $man.atlases) {
  if (-not $byAtlas.ContainsKey($a.atlas)) { $byAtlas[$a.atlas] = New-Object System.Collections.Generic.List[object] }
  $byAtlas[$a.atlas].Add($a)
}

# 读一帧 → Size x Size 灰度数组
function Get-Gray([string]$path, [int]$n) {
  $src = [System.Drawing.Image]::FromFile($path)
  $bmp = New-Object System.Drawing.Bitmap $n, $n
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
  $g.DrawImage($src, 0, 0, $n, $n)
  $g.Dispose()
  $out = New-Object 'double[]' ($n * $n)
  for ($y = 0; $y -lt $n; $y++) {
    for ($x = 0; $x -lt $n; $x++) {
      $c = $bmp.GetPixel($x, $y)
      $out[$y * $n + $x] = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B
    }
  }
  $bmp.Dispose(); $src.Dispose()
  return $out
}

function Get-Diff([double[]]$a, [double[]]$b) {
  $s = 0.0
  for ($i = 0; $i -lt $a.Length; $i++) { $s += [math]::Abs($a[$i] - $b[$i]) }
  return $s / $a.Length
}

$result = [ordered]@{ generated = (Get-Date).ToString('s'); method = "adjacent-frame L1 diff on ${Size}x${Size} gray, adaptive cut at mean+$Sigma*std"; atlases = @{} }

foreach ($name in $Atlases) {
  if (-not $byAtlas.ContainsKey($name)) { Write-Host "[skip] $name 不在 manifest"; continue }
  $frames = $byAtlas[$name] | Sort-Object index
  $n = $frames.Count
  Write-Host "[scan] $name  $n 帧"

  $prev = $null; $diffs = New-Object 'double[]' $n
  for ($i = 0; $i -lt $n; $i++) {
    $p = Join-Path $Root ($frames[$i].file -replace '/', '\')
    $cur = Get-Gray $p $Size
    if ($null -ne $prev) { $diffs[$i] = Get-Diff $prev $cur } else { $diffs[$i] = 0 }
    $prev = $cur
  }

  # 自适应阈值：跳过 0 号帧，用 1..n-1 的均值与标准差
  $vals = if ($n -gt 1) { $diffs[1..($n - 1)] } else { @(0.0) }
  $mean = ($vals | Measure-Object -Average).Average
  $var = 0.0; foreach ($v in $vals) { $var += ($v - $mean) * ($v - $mean) }
  $std = if ($vals.Count -gt 1) { [math]::Sqrt($var / ($vals.Count - 1)) } else { 0 }
  $cut = $mean + $Sigma * $std

  # 局部中位数平滑：循环内的均匀抖动会被压掉，只剩真正的姿势突变
  $half = 4
  $smooth = New-Object 'double[]' $n
  for ($i = 0; $i -lt $n; $i++) {
    $lo = [Math]::Max(1, $i - $half); $hi = [Math]::Min($n - 1, $i + $half)
    $win = @(); for ($k = $lo; $k -le $hi; $k++) { $win += $diffs[$k] }
    $sorted = $win | Sort-Object
    $smooth[$i] = if ($sorted.Count) { $sorted[[int][Math]::Floor($sorted.Count / 2)] } else { 0 }
  }

  $cuts = @()
  for ($i = 1; $i -lt $n; $i++) {
    $localBar = [Math]::Max($smooth[$i] * 2.6, 0.55)
    if ($diffs[$i] -gt $localBar) { $cuts += $i }
  }
  # 合并间隔 < 4 帧的切点
  $merged = @()
  foreach ($c in $cuts) {
    if ($merged.Count -eq 0 -or ($c - $merged[-1]) -ge 4) { $merged += $c }
  }

  $bounds = @(0) + $merged + @($n)
  $segs = @()
  for ($k = 0; $k -lt $bounds.Count - 1; $k++) {
    $s = $bounds[$k]; $e = $bounds[$k + 1] - 1
    if ($e -lt $s) { continue }
    $inner = 0.0; $c = 0
    for ($i = $s + 1; $i -le $e; $i++) { $inner += $diffs[$i]; $c++ }
    $segs += [pscustomobject]@{
      start = $s
      end   = $e
      count = $e - $s + 1
      innerDiff = if ($c) { [math]::Round($inner / $c, 3) } else { 0 }
    }
  }

  $result.atlases[$name] = [ordered]@{
    frames = $n
    meanDiff = [math]::Round($mean, 3)
    stdDiff = [math]::Round($std, 3)
    cutThreshold = [math]::Round($cut, 3)
    segments = $segs
  }
  Write-Host ("      -> {0} 段: {1}" -f $segs.Count, (($segs | ForEach-Object { "$($_.start)-$($_.end)" }) -join ' '))
}

$outFile = Join-Path $Root 'actions.json'
$result | ConvertTo-Json -Depth 6 | Out-File -Encoding utf8 $outFile
"written: $outFile  " + (Get-Item $outFile).Length + " bytes"