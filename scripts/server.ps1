# Local web server for Khalifa POS (32-bit PCs). Keep the port fixed: saved data is tied to it.
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'app'))
$url = 'http://localhost:8765/'
$types = @{ '.html'='text/html; charset=utf-8'; '.js'='application/javascript'; '.mjs'='application/javascript';
  '.json'='application/json'; '.wasm'='application/wasm'; '.png'='image/png'; '.ttf'='font/ttf'; '.otf'='font/otf' }
$server = New-Object Net.HttpListener
$server.Prefixes.Add($url)
$server.Start()
Start-Process $url
Write-Host "Khalifa POS is running at $url  (keep this window open)"
while ($server.IsListening) {
  $ctx = $server.GetContext()
  try {
    $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/')
    if ($rel -eq '') { $rel = 'index.html' }
    $path = [IO.Path]::GetFullPath((Join-Path $root $rel))
    if ($path.StartsWith($root + [IO.Path]::DirectorySeparatorChar) -and (Test-Path -LiteralPath $path -PathType Leaf)) {
      $bytes = [IO.File]::ReadAllBytes($path)
      $type = $types[[IO.Path]::GetExtension($path).ToLower()]
      if ($type) { $ctx.Response.ContentType = $type }
      $ctx.Response.ContentLength64 = $bytes.Length
      $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } else { $ctx.Response.StatusCode = 404 }
  } catch { Write-Host $_ }
  finally { try { $ctx.Response.Close() } catch {} }
}
