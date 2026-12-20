# refine-actions.ps1
# 用 res_wc 的引擎判定帧（action-events.json）重划动作段：
# 只处理 label 以 atk 开头、count >= MinCount 且含 >= MinHits 个判定帧的段，
# 按判定帧间隔 > Gap 聚类，边界取相邻簇末/首的中点，保留 hits 明细。
# 运行前先执行 build-action-events.ps1 生成 action-events.json。
param(
  [string]$Root = (Split-Path -Parent $PSScriptRoot),
  [int]$Gap = 20,
  [int]$MinCount = 40,
  [int]$MinHits = 3
)
$ErrorActionPreference = 'Stop'
$Res = Join-Path $Root 'Assets\Extracted'
$mapPath = Join-Path $Res 'actions-map.json'
$evPath  = Join-Path $Res 'action-events.json'
$bakPath = Join-Path $Res 'actions-map.visual.json'

if (-not (Test-Path $evPath)) { throw "缺少 action-events.json，先运行 build-action-events.ps1" }
$am = [System.IO.File]::ReadAllText($mapPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$ev = [System.IO.File]::ReadAllText($evPath,  [System.Text.Encoding]::UTF8) | ConvertFrom-Json

# 保留一份纯视觉旧版，便于对比
if (-not (Test-Path $bakPath)) { Copy-Item $mapPath $bakPath }

$evMap = @{}
foreach ($a in $ev.atlases) { $evMap[$a.atlas] = @(@($a.slotA) + @($a.slotB) | Sort-Object -Unique) }

$refined = 0; $origSegs = 0
$outAtlases = @()
foreach ($at in $am.atlases) {
  $hits = @($evMap[$at.atlas])
  $newSegs = @()
  foreach ($s in $at.segments) {
    $origSegs++
    $f = [int]$s.from; $c = [int]$s.count; $e = $f + $c - 1
    $in = @($hits | Where-Object { $_ -ge $f -and $_ -le $e })
    if ($s.label -match '^atk' -and $c -ge $MinCount -and $in.Count -ge $MinHits) {
      $clusters = @(); $cur = @([int]$in[0])
      for ($i = 1; $i -lt $in.Count; $i++) {
        if (([int]$in[$i] - [int]$in[$i-1]) -gt $Gap) { $clusters += ,$cur; $cur = @([int]$in[$i]) }
        else { $cur += [int]$in[$i] }
      }
      $clusters += ,$cur
      $bounds = @($f)
      for ($k = 0; $k -lt $clusters.Count - 1; $k++) {
        $bounds += [int][math]::Floor(([int]$clusters[$k][-1] + [int]$clusters[$k+1][0]) / 2)
      }
      $bounds += ($e + 1)
      for ($k = 0; $k -lt $bounds.Count - 1; $k++) {
        $bf = $bounds[$k]; $bc = $bounds[$k+1] - $bf
        if ($bc -le 0) { continue }
        $newSegs += [pscustomobject]@{ label = $s.label; from = $bf; count = $bc; hits = @($clusters[$k]) }
      }
      $refined++
    } else {
      $newSegs += [pscustomobject]@{ label = $s.label; from = $f; count = $c; hits = @($in) }
    }
  }
  $outAtlases += [pscustomobject]@{ atlas = $at.atlas; segments = $newSegs }
}

$doc = [ordered]@{
  generated = (Get-Date -Format 'yyyy-MM-dd HH:mm')
  source    = 'visual segmentation refined by engine hit pulses (res_wc f15/f17)'
  note      = 'Long multi-swing segments are split at engine pulse clusters; hits lists the engine impact frames of each segment.'
  atlases   = $outAtlases
}
[System.IO.File]::WriteAllText($mapPath, ($doc | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))

$total = ($outAtlases | ForEach-Object { $_.segments.Count } | Measure-Object -Sum).Sum
$withHits = (@($outAtlases | ForEach-Object { $_.segments } | Where-Object { $_.hits.Count -gt 0 })).Count
'原 {0} 段 → 现 {1} 段（切分 {2} 处长段），含判定帧的段 {3}' -f $origSegs, $total, $refined, $withHits
'已写入 {0}（{1} bytes）' -f $mapPath, (Get-Item $mapPath).Length