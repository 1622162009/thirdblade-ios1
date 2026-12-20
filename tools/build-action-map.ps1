param(
    [string]$Root = '',
    [string[]]$Atlases = @('kale_2hsword', 'zombie_male', 'zombie_female', 'zombie_hunter', 'mon_mutant', 'arcade_a_01'),
    [int]$Size = 16,
    [double]$Sigma = 2.6,
    [double]$Quantile = 0.90,
    [int]$MinSeg = 4
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Join-Path $PSScriptRoot '..\Assets\Extracted' }
$Root = (Resolve-Path $Root).Path
Add-Type -AssemblyName System.Drawing
$man = Get-Content (Join-Path $Root 'manifest.json') -Raw | ConvertFrom-Json
$all = New-Object 'System.Collections.Generic.List[object]'

foreach ($name in $Atlases) {
    $frames = @($man.atlases | Where-Object { $_.atlas -eq $name } | Sort-Object index)
    $cnt = $frames.Count
    if ($cnt -lt 3) { Write-Host "[skip] $name ($cnt)"; continue }

    # ---- 1. 读帧：16x16 灰度 + alpha 重心 ----
    $grays = New-Object 'System.Collections.Generic.List[double[]]'
    $masses = New-Object 'System.Collections.Generic.List[double]'
    $cxs = New-Object 'System.Collections.Generic.List[double]'
    $cys = New-Object 'System.Collections.Generic.List[double]'
    $nn = $Size * $Size
    foreach ($f in $frames) {
        $path = Join-Path $Root ($f.file -replace '/', '\')
        $src = [System.Drawing.Image]::FromFile($path)
        $bmp = New-Object System.Drawing.Bitmap $Size, $Size
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
        $g.DrawImage($src, 0, 0, $Size, $Size)
        $g.Dispose()
        $gray = New-Object 'double[]' $nn
        $mass = 0.0
        $mx = 0.0
        $my = 0.0
        for ($y = 0; $y -lt $Size; $y++) {
            for ($x = 0; $x -lt $Size; $x++) {
                $c = $bmp.GetPixel($x, $y)
                $gray[$y * $Size + $x] = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B
                if ($c.A -gt 24) {
                    $w = $c.A / 255.0
                    $mass += $w
                    $mx += $x * $w
                    $my += $y * $w
                }
            }
        }
        $bmp.Dispose()
        $src.Dispose()
        $grays.Add($gray)
        $masses.Add($mass / $nn)
        if ($mass -gt 0.0001) { $cxs.Add(($mx / $mass) / $Size); $cys.Add(($my / $mass) / $Size) }
        else { $cxs.Add(0.5); $cys.Add(0.5) }
    }

    # ---- 2. 相邻帧差 + 3 帧平滑 ----
    $d = New-Object 'double[]' $cnt
    for ($i = 1; $i -lt $cnt; $i++) {
        $a = $grays[$i - 1]
        $b = $grays[$i]
        $s = 0.0
        for ($k = 0; $k -lt $a.Length; $k++) { $s += [math]::Abs($a[$k] - $b[$k]) }
        $d[$i] = $s / $a.Length
    }
    $ds = New-Object 'double[]' $cnt
    for ($i = 1; $i -lt $cnt; $i++) {
        $lo = [math]::Max(1, $i - 1)
        $hi = [math]::Min($cnt - 1, $i + 1)
        $acc = 0.0
        $cc = 0
        for ($j = $lo; $j -le $hi; $j++) { $acc += $d[$j]; $cc++ }
        $ds[$i] = $acc / [math]::Max(1, $cc)
    }

    # ---- 3. 全局分位阈值（自适应：每部素材约 8% 的帧被判为动作边界）----
    $pool = New-Object 'System.Collections.Generic.List[double]'
    for ($i = 1; $i -lt $cnt; $i++) { $pool.Add($ds[$i]) }
    $srtAll = $pool.ToArray()
    [Array]::Sort($srtAll)
    $qp = [math]::Min(0.98, [math]::Max(0.80, $Quantile))
    $qidx = [int][math]::Floor(($srtAll.Length - 1) * $qp)
    $thrVal = [math]::Max(0.30, $srtAll[$qidx])
    $thr = New-Object 'double[]' $cnt
    for ($i = 1; $i -lt $cnt; $i++) { $thr[$i] = $thrVal }
    Write-Host ("[dist] {0,-14} P50={1:N3} P75={2:N3} P90={3:N3} P99={4:N3} max={5:N3} -> thr={6:N3}" -f `
            $name, $srtAll[[int]($srtAll.Length * 0.5)], $srtAll[[int]($srtAll.Length * 0.75)], `
            $srtAll[[int]($srtAll.Length * 0.90)], $srtAll[[int][math]::Min($srtAll.Length - 1, $srtAll.Length * 0.99)], `
            $srtAll[$srtAll.Length - 1], $thrVal)

    # ---- 4. 切段 ----
    $merged = New-Object 'System.Collections.Generic.List[object]'
    $start = 0
    for ($i = 1; $i -lt $cnt; $i++) {
        if ($ds[$i] -ge $thr[$i]) {
            $merged.Add([pscustomobject]@{ from = $start; count = ($i - $start) })
            $start = $i
        }
    }
    $merged.Add([pscustomobject]@{ from = $start; count = ($cnt - $start) })

    # ---- 5. 短段无条件并入能量较低的邻居，迭代到稳定 ----
    $changed = $true
    while ($changed) {
        $changed = $false
        for ($s = 0; $s -lt $merged.Count; $s++) {
            if ($merged[$s].count -ge $MinSeg) { continue }
            if ($merged.Count -le 1) { break }
            if ($s -gt 0 -and $s -lt $merged.Count - 1) {
                $prevSeg = $merged[$s - 1]
                $nextSeg = $merged[$s + 1]
                $pv = 0.0
                for ($j = $prevSeg.from; $j -lt ($prevSeg.from + $prevSeg.count); $j++) { if ($ds[$j] -gt $pv) { $pv = $ds[$j] } }
                $nv = 0.0
                for ($j = $nextSeg.from; $j -lt ($nextSeg.from + $nextSeg.count); $j++) { if ($ds[$j] -gt $nv) { $nv = $ds[$j] } }
                if ($ds[$merged[$s].from] -gt 1.35 * [math]::Max($pv, $nv)) { $s++; continue }
                if ($pv -le $nv) {
                    $merged[$s - 1] = [pscustomobject]@{ from = $prevSeg.from; count = ($prevSeg.count + $merged[$s].count) }
                    $merged.RemoveAt($s)
                } else {
                    $merged[$s + 1] = [pscustomobject]@{ from = $merged[$s].from; count = ($merged[$s].count + $nextSeg.count) }
                    $merged.RemoveAt($s)
                }
                $s--
            } elseif ($s -eq 0) {
                $a = $merged[0]; $b = $merged[1]
                $merged[1] = [pscustomobject]@{ from = $a.from; count = ($a.count + $b.count) }
                $merged.RemoveAt(0)
            } else {
                $a = $merged[$s - 1]; $b = $merged[$s]
                $merged[$s - 1] = [pscustomobject]@{ from = $a.from; count = ($a.count + $b.count) }
                $merged.RemoveAt($s)
            }
            $changed = $true
        }
    }

    # ---- 6. 特征 ----
    $list = New-Object 'System.Collections.Generic.List[object]'
    foreach ($sg in $merged) {
        $from = $sg.from
        $to = [math]::Min($cnt - 1, $from + $sg.count - 1)
        $c2 = $sg.count
        $inner = 0.0
        if ($c2 -gt 1) {
            for ($j = $from + 1; $j -le $to; $j++) { $inner += $ds[$j] }
            $inner = $inner / ($c2 - 1)
        }
        $loop = 0.0
        $ag = $grays[$from]
        $bg = $grays[$to]
        for ($k = 0; $k -lt $ag.Length; $k++) { $loop += [math]::Abs($ag[$k] - $bg[$k]) }
        $loop = $loop / $ag.Length
        $massAvg = 0.0
        for ($j = $from; $j -le $to; $j++) { $massAvg += $masses[$j] }
        $massAvg = $massAvg / $c2
        $list.Add([pscustomobject]@{
                from = $from
                count = $c2
                inner = [math]::Round($inner, 3)
                loop = [math]::Round($loop, 3)
                dx = [math]::Round(($cxs[$to] - $cxs[$from]), 3)
                dy = [math]::Round(($cys[$to] - $cys[$from]), 3)
                mass = [math]::Round($massAvg, 3)
            })
    }

    # ---- 7. 语义标签 ----
    $nSeg = $list.Count
    $atkIdx = 0
    for ($i = 0; $i -lt $nSeg; $i++) {
        $sg = $list[$i]
        $loopish = ($sg.loop -lt 2.2 -and $sg.count -ge 10)
        if ($loopish) {
            $lab = if ([math]::Abs($sg.dx) -lt 0.05 -and [math]::Abs($sg.dy) -lt 0.05) { 'idle' } else { 'run' }
        } elseif ($i -ge $nSeg - 1 -and $sg.count -ge 4) {
            $lab = 'die'
        } elseif ($sg.count -le 6) {
            $lab = 'hit'
        } else {
            $atkIdx++
            $lab = 'atk' + [math]::Min(3, $atkIdx)
        }
        $list[$i] | Add-Member -NotePropertyName label -NotePropertyValue $lab -Force
    }

    Write-Host ("[map] {0,-14} {1,4} frames -> {2,3} segs: {3}" -f $name, $cnt, $nSeg, (($list | ForEach-Object { $_.label + '(' + $_.count + ')' }) -join ' '))
    $all.Add([pscustomobject]@{ atlas = $name; frameCount = $cnt; segments = $list })
}

$out = [ordered]@{
    generated = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    note      = '自动推断的动作分段：16x16 灰度 + 3 帧平滑局部中位数差分切分，短段按能量并入邻居；label 由循环性/重心位移/时长启发式推断，atk1-3 按出现顺序。'
    method    = @{ size = $Size; sigma = $Sigma; minSeg = $MinSeg }
    atlases   = $all
}
$outFile = Join-Path $Root 'actions-map.json'
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("[written] {0}  {1} bytes" -f $outFile, (Get-Item $outFile).Length)