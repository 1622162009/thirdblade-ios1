# Third Blade APK -> iOS 资源提取器 v2（严格 PNG chunk 遍历切分）
param(
  [string]$Src = 'C:\Users\z\Documents\deepseek-harness\default-workspace\apk_dump\raw\assets\common\game_res',
  [string]$Out = 'C:\Users\z\Documents\deepseek-harness\default-workspace\thirdblade_ios\Assets\Extracted'
)
$ErrorActionPreference = 'Stop'
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force -Path $Out, "$Out\png", "$Out\ogg", "$Out\data" | Out-Null

$PNG_SIG = [byte[]](0x89,0x50,0x4E,0x47,0x0D,0x0A,0x1A,0x0A)

function Test-Sig([byte[]]$b, [int]$i) {
  if ($i + 8 -gt $b.Length) { return $false }
  for ($k = 0; $k -lt 8; $k++) { if ($b[$i+$k] -ne $PNG_SIG[$k]) { return $false } }
  return $true
}

$atlasInfo = New-Object System.Collections.Generic.List[object]
foreach ($f in Get-ChildItem $Src -Filter '*_p_gl.dat.jpg') {
  $base = ($f.Name -replace '_p_gl\.dat\.jpg$', '')
  $b = [System.IO.File]::ReadAllBytes($f.FullName)
  $i = 0; $idx = 0
  while ($i -lt $b.Length - 8) {
    if (-not (Test-Sig $b $i)) { $i++; continue }
    # 按 chunk 链走，直到 IEND
    $pos = $i + 8
    $w = 0; $h = 0; $end = -1
    while ($pos + 12 -le $b.Length) {
      $len = ([int]$b[$pos] -shl 24) -bor ([int]$b[$pos+1] -shl 16) -bor ([int]$b[$pos+2] -shl 8) -bor [int]$b[$pos+3]
      $t0 = $b[$pos+4]; $t1 = $b[$pos+5]
      if ($t0 -eq 0x49 -and $t1 -eq 0x48) {  # IHDR
        $w = ([int]$b[$pos+8] -shl 24) -bor ([int]$b[$pos+9] -shl 16) -bor ([int]$b[$pos+10] -shl 8) -bor [int]$b[$pos+11]
        $h = ([int]$b[$pos+12] -shl 24) -bor ([int]$b[$pos+13] -shl 16) -bor ([int]$b[$pos+14] -shl 8) -bor [int]$b[$pos+15]
      }
      if ($t0 -eq 0x49 -and $t1 -eq 0x45) { $end = $pos + 12; break }  # IEND
      if ($len -lt 0 -or $len -gt $b.Length) { break }
      $pos = $pos + 12 + $len
    }
    if ($end -lt 0 -or $w -le 0) { $i++; continue }
    $seg = New-Object byte[] ($end - $i)
    [Array]::Copy($b, $i, $seg, 0, $seg.Length)
    $name = '{0}_{1:d3}.png' -f $base, $idx
    [System.IO.File]::WriteAllBytes((Join-Path "$Out\png" $name), $seg)
    $atlasInfo.Add([pscustomobject]@{ atlas=$base; index=$idx; file="png/$name"; width=$w; height=$h; bytes=$seg.Length })
    $idx++; $i = $end
  }
}

$oggInfo = New-Object System.Collections.Generic.List[object]
foreach ($f in Get-ChildItem $Src -Filter '*.ogg.jpg') {
  $name = ($f.Name -replace '\.jpg$', '')
  Copy-Item $f.FullName (Join-Path "$Out\ogg" $name)
  $oggInfo.Add([pscustomobject]@{ file="ogg/$name"; bytes=$f.Length })
}

$dataInfo = New-Object System.Collections.Generic.List[object]
foreach ($f in Get-ChildItem $Src -Filter '*.dat.jpg') {
  $kind = if ($f.Name -match '_pi_gl\.dat\.jpg$') { 'pi_gl' }
          elseif ($f.Name -match '_info_wc\.dat\.jpg$') { 'info_wc' }
          elseif ($f.Name -match '_res_wc\.dat\.jpg$') { 'res_wc' }
          else { 'other' }
  if ($kind -eq 'pi_gl' -or $kind -eq 'info_wc' -or $kind -eq 'res_wc' -or $kind -eq 'other') {
    $name = ($f.Name -replace '\.jpg$', '')
    Copy-Item $f.FullName (Join-Path "$Out\data" $name)
    $b = [System.IO.File]::ReadAllBytes($f.FullName)
    $first = if ($b.Length -ge 4) { [BitConverter]::ToUInt32($b, 0) } else { 0 }
    $dataInfo.Add([pscustomobject]@{ file="data/$name"; kind=$kind; bytes=$f.Length; firstWord=$first })
  }
}
foreach ($f in Get-ChildItem $Src -Filter '*.str.jpg') {
  Copy-Item $f.FullName (Join-Path "$Out\data" ($f.Name -replace '\.jpg$',''))
}
Get-ChildItem $Src -Filter '*.png.jpg' | ForEach-Object {
  Copy-Item $_.FullName (Join-Path "$Out\png" ($_.Name -replace '\.jpg$',''))
}

$manifest = [pscustomobject]@{
  generated = (Get-Date).ToString('s')
  source    = 'com.com2us.thirdblade.normal.freefull.google.global.android.common'
  note      = 'atlas PNGs split by strict chunk walk; audio kept as ogg'
  atlases   = $atlasInfo
  audio     = $oggInfo
  tables    = $dataInfo
}
$manifest | ConvertTo-Json -Depth 5 | Out-File -Encoding utf8 "$Out\manifest.json"

"atlas frames : $($atlasInfo.Count)  (atlases: $(( $atlasInfo | Group-Object atlas).Count))"
"ogg audio    : $($oggInfo.Count)"
"data tables  : $($dataInfo.Count)"
"total png    : $((Get-ChildItem "$Out\png" -File).Count)"