# HoYoLAB Battle Chronicle fetcher. Used by server.ps1, or run directly: .\hoyolab.ps1
$Root = $PSScriptRoot
$DataDir = Join-Path $Root 'data'
$SnapDir = Join-Path $DataDir 'snapshots'
$Latest  = Join-Path $DataDir 'latest.json'
New-Item -ItemType Directory -Force -Path $SnapDir | Out-Null

function Get-Config {
    $p = Join-Path $Root 'config.json'
    if (-not (Test-Path $p)) { throw "config.json missing. Copy config.example.json to config.json and fill it in." }
    Get-Content $p -Raw | ConvertFrom-Json
}

function Get-Server([string]$uid) {
    if ($uid.StartsWith('18')) { return 'os_asia' }
    switch ($uid[0]) {
        '6' { 'os_usa' } '7' { 'os_euro' } '8' { 'os_asia' } '9' { 'os_cht' }
        default { throw "Unknown server for UID $uid" }
    }
}

# Overseas dynamic secret: t,r,md5("salt=...&t=...&r=...")
function New-DS {
    $salt = '6s25p5ox5y14umn1p61aqyyvbvvl3lrt'
    $t = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $r = -join ((65..90) + (97..122) | Get-Random -Count 6 | ForEach-Object { [char]$_ })
    $md5 = [Security.Cryptography.MD5]::Create()
    $h = ($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("salt=$salt&t=$t&r=$r")) | ForEach-Object { $_.ToString('x2') }) -join ''
    "$t,$r,$h"
}

function Invoke-Hoyo($cfg, [string]$path, $body) {
    $ct = if ($cfg.clientType) { "$($cfg.clientType)" } else { '5' }
    $headers = @{
        DS = New-DS
        'x-rpc-app_version' = '1.5.0'
        'x-rpc-client_type' = $ct
        'x-rpc-language'    = 'en-us'
        Cookie  = "ltuid_v2=$($cfg.ltuid_v2); ltoken_v2=$($cfg.ltoken_v2)"
        Origin  = 'https://act.hoyolab.com'
        Referer = 'https://act.hoyolab.com/'
    }
    $uri = "https://sg-public-api.hoyolab.com/event/game_record/genshin/api/$path"
    $r = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -ContentType 'application/json' `
         -Body ($body | ConvertTo-Json -Compress -Depth 5)
    if ($r.retcode -ne 0) { throw "HoYoLAB error $($r.retcode): $($r.message)" }
    $r.data
}

function Update-Data {
    $cfg = Get-Config
    $uid = [long]$cfg.uid
    $server = Get-Server "$($cfg.uid)"

    $roster = Invoke-Hoyo $cfg 'character/list' @{ role_id = $uid; server = $server }
    $ids = @($roster.avatars | ForEach-Object { $_.id })
    if ($ids.Count -eq 0) { throw "No characters returned. Enable 'Show Character Details' in your HoYoLAB Battle Chronicle privacy settings." }

    $chars = @(); $pm = $null
    for ($i = 0; $i -lt $ids.Count; $i += 10) {
        $batch = @($ids[$i..([Math]::Min($i + 9, $ids.Count - 1))])
        $d = Invoke-Hoyo $cfg 'character/detail' @{ role_id = $uid; server = $server; character_ids = $batch }
        $chars += @($d.list)
        if (-not $pm) { $pm = $d.property_map }
    }

    $out = [ordered]@{ fetchedAt = (Get-Date).ToString('s'); uid = "$($cfg.uid)"; property_map = $pm; list = $chars }
    $json = $out | ConvertTo-Json -Depth 20
    $enc = New-Object Text.UTF8Encoding $false
    [IO.File]::WriteAllText($Latest, $json, $enc)
    [IO.File]::WriteAllText((Join-Path $SnapDir ((Get-Date).ToString('yyyyMMdd-HHmmss') + '.json')), $json, $enc)
    Write-Host "Saved $($chars.Count) characters."
}

if ($MyInvocation.InvocationName -ne '.') { Update-Data }
