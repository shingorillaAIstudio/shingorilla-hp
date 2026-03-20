$Port = 3000
$Root = "D:\claude"

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "Serving $Root on http://localhost:$Port/"

while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    $req = $ctx.Request
    $res = $ctx.Response

    $rawPath = $req.Url.AbsolutePath.TrimStart('/')
    $urlPath = [Uri]::UnescapeDataString($rawPath)
    if ($urlPath -eq '') { $urlPath = 'index.html' }

    $filePath = Join-Path $Root $urlPath
    if (Test-Path $filePath -PathType Container) {
        $filePath = Join-Path $filePath 'index.html'
    }

    try {
        if (Test-Path $filePath -PathType Leaf) {
            $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
            $mime = switch ($ext) {
                '.html' { 'text/html; charset=utf-8' }
                '.css'  { 'text/css' }
                '.js'   { 'application/javascript' }
                '.json' { 'application/json' }
                '.png'  { 'image/png' }
                '.jpg'  { 'image/jpeg' }
                '.jpeg' { 'image/jpeg' }
                '.svg'  { 'image/svg+xml' }
                '.ico'  { 'image/x-icon' }
                default { 'application/octet-stream' }
            }
            $bytes = [System.IO.File]::ReadAllBytes($filePath)
            $res.StatusCode  = 200
            $res.ContentType = $mime
            $res.SendChunked = $true
            $res.OutputStream.Write($bytes, 0, $bytes.Length)
        } else {
            $res.StatusCode  = 404
            $res.SendChunked = $true
            $msg = [System.Text.Encoding]::UTF8.GetBytes("Not Found: $urlPath")
            $res.OutputStream.Write($msg, 0, $msg.Length)
        }
    } catch {
        Write-Host "Error: $_"
    } finally {
        $res.OutputStream.Close()
    }
}
