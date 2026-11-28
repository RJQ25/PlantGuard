# PlantGuard: a tiny web server for the website folder, so Cloudflare can
# share it. Started by start-online.bat; you do not need to run it yourself.
param([string]$Root = (Join-Path $PSScriptRoot 'webb'), [int]$Port = 8080)

$Root = (Resolve-Path $Root).Path
$types = @{
  '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'
  '.json' = 'application/json'; '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.svg' = 'image/svg+xml'
  '.ico' = 'image/x-icon'; '.webp' = 'image/webp'; '.txt' = 'text/plain; charset=utf-8'
  '.apk' = 'application/vnd.android.package-archive'; '.woff2' = 'font/woff2'
}
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "PlantGuard website is being served from $Root on http://localhost:$Port (keep this window open)"
while ($listener.IsListening) {
  try {
    $ctx = $listener.GetContext()
    $path = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/')
    if ($path -eq '') { $path = 'index.html' }
    $file = [IO.Path]::GetFullPath((Join-Path $Root $path))
    if (-not $file.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $file -PathType Leaf)) {
      $ctx.Response.StatusCode = 404
      $bytes = [Text.Encoding]::UTF8.GetBytes('Not found')
    } else {
      $ext = [IO.Path]::GetExtension($file).ToLower()
      $ctx.Response.ContentType = $(if ($types.ContainsKey($ext)) { $types[$ext] } else { 'application/octet-stream' })
      if ($ext -eq '.apk') { $ctx.Response.AddHeader('Content-Disposition', 'attachment; filename="PlantGuard.apk"') }
      $ctx.Response.AddHeader('Cache-Control', 'no-cache')
      if ($ctx.Request.HttpMethod -eq 'HEAD') { $bytes = @(); $ctx.Response.ContentLength64 = (Get-Item $file).Length }
      else { $bytes = [IO.File]::ReadAllBytes($file) }
    }
    if ($bytes.Length) { $ctx.Response.ContentLength64 = $bytes.Length; $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length) }
    $ctx.Response.Close()
  } catch { Write-Host $_ }
}
