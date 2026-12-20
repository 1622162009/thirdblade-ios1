# 本地静态服务器（TcpListener 实现，无需管理员权限、无需 URLACL）
# 用法：Set-ExecutionPolicy -Scope Process Bypass; .\serve-web.ps1 -Port 8080
param(
  [int]$Port = 8080,
  [string]$Root = 'C:\Users\z\Documents\deepseek-harness\default-workspace\thirdblade_ios'
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path

$mime = @{
  '.html'='text/html; charset=utf-8'; '.htm'='text/html; charset=utf-8'
  '.css'='text/css; charset=utf-8'; '.js'='application/javascript; charset=utf-8'
  '.json'='application/json; charset=utf-8'; '.webmanifest'='application/manifest+json; charset=utf-8'
  '.png'='image/png'; '.jpg'='image/jpeg'; '.jpeg'='image/jpeg'; '.gif'='image/gif'
  '.ogg'='audio/ogg'; '.m4a'='audio/mp4'; '.mp3'='audio/mpeg'; '.wav'='audio/wav'
  '.svg'='image/svg+xml'; '.ico'='image/x-icon'; '.txt'='text/plain; charset=utf-8'
  '.md'='text/markdown; charset=utf-8'; '.xml'='application/xml; charset=utf-8'
  '.plist'='application/xml; charset=utf-8'
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $Port)
$listener.Start()
$ips = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
       Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.ToString() }
Write-Host "serving $Root"
Write-Host "local : http://localhost:$Port/Web/index.html"
foreach ($ip in $ips) { Write-Host "lan   : http://${ip}:$Port/Web/index.html" }

while ($true) {
  $client = $listener.AcceptTcpClient()
  try {
    $client.NoDelay = $true
    $stream = $client.GetStream()
    $stream.ReadTimeout = 8000

    # 读请求头
    $buf = New-Object byte[] 8192
    $sb = New-Object System.Text.StringBuilder
    while ($true) {
      $n = $stream.Read($buf, 0, $buf.Length)
      if ($n -le 0) { break }
      [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($buf, 0, $n))
      if ($sb.ToString().Contains("`r`n`r`n")) { break }
    }
    $req = $sb.ToString()
    $first = ($req -split "`r`n")[0]
    if (-not $first) { throw 'empty request' }
    $parts = $first -split ' '
    $method = $parts[0]; $rawPath = $parts[1]
    if ($method -ne 'GET' -and $method -ne 'HEAD') { throw 'method' }

    $path = $rawPath.Split('?')[0]
    $path = [System.Uri]::UnescapeDataString($path)
    if ($path -eq '/' ) { $path = '/Web/index.html' }
    $full = Join-Path $Root ($path.TrimStart('/') -replace '/', '\')
    $full = [System.IO.Path]::GetFullPath($full)

    $status = '200 OK'
    if (-not $full.StartsWith($Root, [System.StringComparison]::OrdinalIgnoreCase)) {
      $status = '403 Forbidden'; $body = [byte[]]@()
    } elseif (Test-Path -LiteralPath $full -PathType Container) {
      $full = Join-Path $full 'index.html'
    }
    if ($status -eq '200 OK') {
      if (Test-Path -LiteralPath $full -PathType Leaf) {
        $body = [System.IO.File]::ReadAllBytes($full)
        $ext = [System.IO.Path]::GetExtension($full).ToLower()
        $ct = if ($mime.ContainsKey($ext)) { $mime[$ext] } else { 'application/octet-stream' }
      } else {
        $status = '404 Not Found'
        $body = [System.Text.Encoding]::UTF8.GetBytes('404 ' + $path)
        $ct = 'text/plain; charset=utf-8'
      }
    } else {
      $ct = 'text/plain; charset=utf-8'
    }

    $head = "HTTP/1.1 $status`r`nContent-Type: $ct`r`nContent-Length: $($body.Length)`r`n" +
            "Cache-Control: no-cache`r`nConnection: close`r`n`r`n"
    $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
    $stream.Write($hb, 0, $hb.Length)
    if ($method -ne 'HEAD' -and $body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
    $stream.Flush()
  } catch {
    # 单个请求失败不影响服务
  } finally {
    try { $client.Close() } catch {}
  }
}