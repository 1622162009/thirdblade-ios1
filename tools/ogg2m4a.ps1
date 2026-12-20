# ogg(Vorbis) -> m4a(AAC) ：iOS/Safari 都不支持 Ogg，必须转
# 依赖 Windows 自带 Media Foundation 的 Vorbis 解码器（系统 AppX）+ MediaTranscoder
param(
  [string]$Src = 'C:\Users\z\Documents\deepseek-harness\default-workspace\thirdblade_ios\Assets\Extracted\ogg',
  [string]$Dst = 'C:\Users\z\Documents\deepseek-harness\default-workspace\thirdblade_ios\Assets\Extracted\m4a',
  [string]$Only = '',
  [string]$Quality = 'High'
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]

function Await($op) {
  $t = $op.GetType().GenericTypeArguments[0]
  $m = $asTaskGeneric.MakeGenericMethod($t)
  $task = $m.Invoke($null, @($op))
  $task.Wait(-1) | Out-Null
  return $task.Result
}

$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.CreationCollisionOption, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Transcoding.MediaTranscoder, Windows.Media, ContentType = WindowsRuntime]
$null = [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]
$null = [Windows.Media.MediaProperties.AudioEncodingQuality, Windows.Media, ContentType = WindowsRuntime]

New-Item -ItemType Directory -Force -Path $Dst | Out-Null
$files = if ($Only) { Get-ChildItem $Src -Filter $Only } else { Get-ChildItem $Src -Filter *.ogg }

$folder = Await ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($Dst)) ([Windows.Storage.StorageFolder])
$q = [Windows.Media.MediaProperties.AudioEncodingQuality]$Quality

$okCount = 0; $failCount = 0
foreach ($f in $files) {
  $outName = ($f.BaseName + '.m4a')
  try {
    $in = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f.FullName))
    $out = Await ($folder.CreateFileAsync($outName, [Windows.Storage.CreationCollisionOption]::ReplaceExisting))
    $tr = [Windows.Media.Transcoding.MediaTranscoder]::new()
    $profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateM4a($q)
    $res = Await ($tr.PrepareFileTranscodeAsync($in, $out, $profile))
    $status = $res.Status.ToString()
    if ($status -eq 'Succeeded') {
      $sz = (Get-Item (Join-Path $Dst $outName)).Length
      "{0,-24} -> {1,-24} {2,7} bytes" -f $f.Name, $outName, $sz
      $okCount++
    } else {
      "FAIL {0}: {1} / {2}" -f $f.Name, $status, $res.FailureReason
      $failCount++
    }
  } catch {
    "ERR  {0}: {1}" -f $f.Name, $_.Exception.Message
    $failCount++
  }
}
"done: ok=$okCount fail=$failCount"