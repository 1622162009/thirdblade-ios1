# build-action-events.ps1
# 从 APK 的 _res_wc 提取每招的引擎判定脉冲（slotA / slotB 两把武器），
# 输出 Assets\Extracted\action-events.json，供 Web 与 iOS 的命中判定使用。
#
# res_wc 结构：记录 84 字节 = 42 个 s16 字段，记录数 != 帧数。
#   f5  = 全局帧序号（该 atlas 的帧占一段连续区间，如 kale_2hsword = 2489..3465）
#   f15 = slotA 判定脉冲 (0/1)，f19 为对称副本
#   f17 = slotB 判定脉冲 (0/1)，f21 为对称副本
# 关键：记录不是按帧序排列，必须用 f5 减去 base 得到本地帧号；
#       base = max(f5) - (frames - 1)，frames 来自 _info_wc 头部。
# 说明：本脚本刻意只用字符串拼接产出 JSON，避免 PowerShell 在
#       List[object] + 哈希表组合上的 "参数类型不匹配" 异常。
param(
  [string]$Root = (Split-Path -Parent $PSScriptRoot),
  [int]$Record = 84,
  [int]$FieldFrame = 5,
  [int]$FieldA = 15,
  [int]$FieldB = 17
)
$ErrorActionPreference = 'Stop'
$Res = Join-Path $Root 'Assets\Extracted'
$Gr  = Join-Path (Split-Path -Parent $Root) 'apk_dump\raw\assets\common\game_res'
if (-not (Test-Path $Gr)) { $Gr = Join-Path $Root 'apk_dump\raw\assets\common\game_res' }
if (-not (Test-Path $Gr)) { throw "找不到 game_res: $Gr" }
$out = Join-Path $Res 'action-events.json'

function S16([byte[]]$x, [int]$o) { [BitConverter]::ToInt16($x, $o) }
function U16([byte[]]$x, [int]$o) { [BitConverter]::ToUInt16($x, $o) }

$files = Get-ChildItem -Path $Gr -Filter '*_res_wc.dat.jpg' | Sort-Object Name
$entries = New-Object System.Collections.ArrayList
$skipped = 0
$totalPulses = 0
$report = New-Object System.Collections.ArrayList

foreach ($f in $files) {
  $atlas = $f.Name -replace '_res_wc\.dat\.jpg$', ''
  $infoPath = Join-Path $Gr ($atlas + '_info_wc.dat.jpg')
  if (-not (Test-Path $infoPath)) { $skipped++; continue }
  $ib = [System.IO.File]::ReadAllBytes($infoPath)
  $frames = [int](U16 $ib 6)
  if ($frames -le 0 -or $frames -gt 5000) { $skipped++; continue }
  $rb = [System.IO.File]::ReadAllBytes($f.FullName)
  $n = [math]::Floor($rb.Length / $Record)
  if ($n -le 0) { $skipped++; continue }

  $maxF = 0
  for ($i = 0; $i -lt $n; $i++) {
    $v = S16 $rb ($i * $Record + $FieldFrame * 2)
    if ($v -gt $maxF) { $maxF = $v }
  }
  $base = $maxF - ($frames - 1)
  if ($base -lt 0) { $skipped++; continue }

  $hitA = New-Object 'bool[]' $frames
  $hitB = New-Object 'bool[]' $frames
  $used = 0
  for ($i = 0; $i -lt $n; $i++) {
    $o = $i * $Record
    $idx = (S16 $rb ($o + $FieldFrame * 2)) - $base
    if ($idx -lt 0 -or $idx -ge $frames) { continue }
    $used++
    if ((S16 $rb ($o + $FieldA * 2)) -eq 1) { $hitA[$idx] = $true }
    if ((S16 $rb ($o + $FieldB * 2)) -eq 1) { $hitB[$idx] = $true }
  }

  $sa = ''; $sbx = ''; $cnt = 0
  for ($i = 0; $i -lt $frames; $i++) {
    if ($hitA[$i] -and ($i -eq 0 -or -not $hitA[$i-1])) { $sa += (',' + $i); $cnt++ }
    if ($hitB[$i] -and ($i -eq 0 -or -not $hitB[$i-1])) { $sbx += (',' + $i); $cnt++ }
  }
  if ($sa.Length -gt 0)  { $sa  = $sa.Substring(1) }
  if ($sbx.Length -gt 0) { $sbx = $sbx.Substring(1) }
  $totalPulses += $cnt
  [void]$entries.Add('{"atlas":"' + $atlas + '","frames":' + $frames + ',"base":' + $base + ',"records":' + $used + ',"slotA":[' + $sa + '],"slotB":[' + $sbx + '],"pulses":' + $cnt + '}')
  [void]$report.Add([pscustomobject]@{ atlas = $atlas; frames = $frames; used = $used; pulses = $cnt })
}

$note = 'Engine hit pulses from *_res_wc.dat: 84-byte hitbox records keyed by field 5 (global frame number). base = max(f5) - (frames-1); local frame = f5 - base. field 15 = weapon slot A armed, field 17 = slot B armed. A rising edge marks the engine-side impact frame of one swing.'
$json = '{"generated":"' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + '","note":"' + $note + '"' +
        ',"method":{"record":' + $Record + ',"fieldFrame":' + $FieldFrame + ',"fieldA":' + $FieldA + ',"fieldB":' + $FieldB + '}' +
        ',"atlases":[' + ($entries -join ',') + ']}'
[System.IO.File]::WriteAllText($out, $json, (New-Object System.Text.UTF8Encoding($false)))

'已写入 {0}（{1} 字节）' -f $out, (Get-Item $out).Length
'atlas {0} 个，跳过 {1}，脉冲合计 {2}' -f $entries.Count, $skipped, $totalPulses
$report | Sort-Object pulses -Descending | Select-Object -First 12 |
  ForEach-Object { '{0,-22} frames={1,5} records={2,5} pulses={3,3}' -f $_.atlas, $_.frames, $_.used, $_.pulses }