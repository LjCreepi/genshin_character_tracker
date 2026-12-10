# Local app server. Run: powershell -ExecutionPolicy Bypass -File .\server.ps1
. "$PSScriptRoot\fetch.ps1"
$port = 8787
$listener = New-Object Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$port/")   # localhost only
$listener.Start()
Write-Host "Genshin Tracker running at http://127.0.0.1:$port/  (Ctrl+C to stop)"
Start-Process "http://127.0.0.1:$port/"

function Send($ctx, [string]$text, [string]$type = 'application/json; charset=utf-8', [int]$code = 200) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    $ctx.Response.StatusCode = $code
    $ctx.Response.ContentType = $type
    $ctx.Response.ContentLength64 = $bytes.Length
    $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $ctx.Response.Close()
}
function ReadJson($p) { if (Test-Path $p) { Get-Content $p -Raw -Encoding UTF8 } else { '{}' } }

try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $key = "$($ctx.Request.HttpMethod) $($ctx.Request.Url.AbsolutePath)"
        $reqSrc = $ctx.Request.QueryString['source']
        if ($reqSrc -notin @('hoyolab', 'enka')) { $reqSrc = 'hoyolab' }
        try {
            switch -Regex ($key) {
                '^GET /$'            { Send $ctx (Get-Content (Join-Path $Root 'index.html') -Raw -Encoding UTF8) 'text/html; charset=utf-8' }
                '^GET /api/data$'    { Send $ctx (ReadJson (Get-LatestPath $reqSrc)) }
                '^GET /api/snapshots$' {
                    $names = @(Get-ChildItem $SnapDir -Filter "$reqSrc-*.json" | Sort-Object Name -Descending | ForEach-Object { $_.BaseName })
                    Send $ctx (ConvertTo-Json -InputObject $names -Compress)
                }
                '^GET /api/snapshot/([\w\-]+)$' { Send $ctx (ReadJson (Join-Path $SnapDir ($Matches[1] + '.json'))) }
                '^POST /api/refresh$' { Update-Data $reqSrc | Out-Null; Send $ctx (ReadJson (Get-LatestPath $reqSrc)) }
                default { Send $ctx '{"error":"not found"}' 'application/json' 404 }
            }
        } catch {
            Write-Host "Error: $($_.Exception.Message)"
            Send $ctx (@{ error = $_.Exception.Message } | ConvertTo-Json -Compress) 'application/json; charset=utf-8' 500
        }
    }
} finally { $listener.Stop() }
