# Data fetcher. Used by server.ps1, or run directly:
#   .\fetch.ps1 -Source hoyolab     (all characters, needs cookies)
#   .\fetch.ps1 -Source enka        (showcase characters only, no login)
param([string]$Source = '')

$Root = $PSScriptRoot
$DataDir = Join-Path $Root 'data'
$SnapDir = Join-Path $DataDir 'snapshots'
New-Item -ItemType Directory -Force -Path $SnapDir | Out-Null

function Get-LatestPath([string]$src) { Join-Path $DataDir "latest-$src.json" }

function Get-Config {
    $p = Join-Path $Root 'config.json'
    if (-not (Test-Path $p)) {
        if (Test-Path "$p.txt") { throw "Found config.json.txt - rename it to config.json (Explorer: View > Show > File name extensions)." }
        throw "config.json not found. Looked in: $p  -  copy config.example.json to config.json in that folder and fill it in."
    }
    try { Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "config.json is not valid JSON ($($_.Exception.Message)). Check for missing quotes or commas." }
}

function Save-Data([string]$src, $out) {
    $json = $out | ConvertTo-Json -Depth 20
    $enc = New-Object Text.UTF8Encoding $false
    [IO.File]::WriteAllText((Get-LatestPath $src), $json, $enc)
    [IO.File]::WriteAllText((Join-Path $SnapDir ("$src-" + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.json')), $json, $enc)
    Write-Host "[$src] saved $(@($out.list).Count) characters."
}

# ---------------------------------------------------------------- HoYoLAB
function Get-Server([string]$uid) {
    if ($uid.StartsWith('18')) { return 'os_asia' }
    switch ($uid[0]) {
        '6' { 'os_usa' } '7' { 'os_euro' } '8' { 'os_asia' } '9' { 'os_cht' }
        default { throw "Unknown server for UID $uid" }
    }
}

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
        DS = New-DS; 'x-rpc-app_version' = '1.5.0'; 'x-rpc-client_type' = $ct; 'x-rpc-language' = 'en-us'
        Cookie = "ltuid_v2=$($cfg.ltuid_v2); ltoken_v2=$($cfg.ltoken_v2)"
        Origin = 'https://act.hoyolab.com'; Referer = 'https://act.hoyolab.com/'
    }
    $uri = "https://sg-public-api.hoyolab.com/event/game_record/genshin/api/$path"
    $r = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -ContentType 'application/json' `
         -Body ($body | ConvertTo-Json -Compress -Depth 5)
    if ($r.retcode -ne 0) { throw "HoYoLAB error $($r.retcode): $($r.message)" }
    $r.data
}

function Update-HoyoLAB {
    $cfg = Get-Config
    if (-not $cfg.ltuid_v2 -or -not $cfg.ltoken_v2) { throw "HoYoLAB needs ltuid_v2 and ltoken_v2 in config.json. Use the Enka source if you don't want to use cookies." }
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
    Save-Data 'hoyolab' ([ordered]@{ source = 'hoyolab'; fetchedAt = (Get-Date).ToString('s'); uid = "$($cfg.uid)"; property_map = $pm; list = $chars })
}

# ---------------------------------------------------------------- Enka
function ConvertFrom-BigJson([string]$t) {
    if ($PSVersionTable.PSVersion.Major -ge 7) { return $t | ConvertFrom-Json -AsHashtable }
    Add-Type -AssemblyName System.Web.Extensions
    $s = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $s.MaxJsonLength = [int]::MaxValue
    $s.DeserializeObject($t)
}

function Get-Store([string]$name) {
    $p = Join-Path $DataDir "store-$name.json"
    if (-not (Test-Path $p) -or ((Get-Date) - (Get-Item $p).LastWriteTime).TotalDays -gt 7) {
        Invoke-WebRequest "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/$name.json" -OutFile $p -UseBasicParsing
    }
    ConvertFrom-BigJson (Get-Content $p -Raw -Encoding UTF8)
}

$propNames = @{
    FIGHT_PROP_HP = 'HP'; FIGHT_PROP_HP_PERCENT = 'HP%'; FIGHT_PROP_ATTACK = 'ATK'; FIGHT_PROP_ATTACK_PERCENT = 'ATK%'
    FIGHT_PROP_DEFENSE = 'DEF'; FIGHT_PROP_DEFENSE_PERCENT = 'DEF%'; FIGHT_PROP_ELEMENT_MASTERY = 'Elemental Mastery'
    FIGHT_PROP_CHARGE_EFFICIENCY = 'Energy Recharge'; FIGHT_PROP_CRITICAL = 'Crit Rate'; FIGHT_PROP_CRITICAL_HURT = 'Crit DMG'
    FIGHT_PROP_HEAL_ADD = 'Healing Bonus'; FIGHT_PROP_FIRE_ADD_HURT = 'Pyro DMG Bonus'; FIGHT_PROP_WATER_ADD_HURT = 'Hydro DMG Bonus'
    FIGHT_PROP_ELEC_ADD_HURT = 'Electro DMG Bonus'; FIGHT_PROP_ICE_ADD_HURT = 'Cryo DMG Bonus'; FIGHT_PROP_WIND_ADD_HURT = 'Anemo DMG Bonus'
    FIGHT_PROP_ROCK_ADD_HURT = 'Geo DMG Bonus'; FIGHT_PROP_GRASS_ADD_HURT = 'Dendro DMG Bonus'; FIGHT_PROP_PHYSICAL_ADD_HURT = 'Physical DMG Bonus'
}
$flatProps = @('FIGHT_PROP_HP', 'FIGHT_PROP_ATTACK', 'FIGHT_PROP_DEFENSE', 'FIGHT_PROP_ELEMENT_MASTERY')
$slotNames = @{ EQUIP_BRACER = 'Flower'; EQUIP_NECKLACE = 'Plume'; EQUIP_SHOES = 'Sands'; EQUIP_RING = 'Goblet'; EQUIP_DRESS = 'Circlet' }
$slotOrder = @('Flower', 'Plume', 'Sands', 'Goblet', 'Circlet')

function Fmt($p, $v) {
    $n = if ($propNames.ContainsKey($p)) { $propNames[$p] } else { $p }
    if ($flatProps -contains $p) { "$n $([math]::Round($v))" } else { "$n $([math]::Round($v, 1))%" }
}
function T($h, [string]$icon = '') {
    $v = $script:names["$h"]
    if (-not $v) { $v = $script:loc["$h"] }
    if ($v) { return $v }
    $script:miss++
    if (-not $script:seen["$h"]) {
        $script:seen["$h"] = $true
        Write-Host "No name for hash '$h' (icon: $icon). To name it, add  `"$h`": `"Your Name`"  to names.json"
    }
    if ($icon) { "? ($icon)" } else { '?' }
}

function Build-Enka {
    $script:miss = 0
    $cfg = Get-Config
    $d = Invoke-RestMethod "https://enka.network/api/uid/$($cfg.uid)" -Headers @{ 'User-Agent' = 'GenshinTracker/1.0' }
    if (-not $d.avatarInfoList) { throw "No showcase characters visible. Add characters to your in-game Character Showcase and enable 'Show Character Details'." }
    $store = Get-Store 'characters'
    $script:loc = (Get-Store 'loc')['en']
    $script:seen = @{}
    $script:names = @{}
    $np = Join-Path $Root 'names.json'
    if (Test-Path $np) {
        try { (Get-Content $np -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $script:names[$_.Name] = $_.Value } }
        catch { throw "names.json is not valid JSON ($($_.Exception.Message))." }
    }
    $labels = @('Normal Attack', 'Elemental Skill', 'Elemental Burst')

    $list = @()
    foreach ($a in $d.avatarInfoList) {
        $info = $store["$($a.avatarId)-$($a.skillDepotId)"]
        if (-not $info) { $info = $store["$($a.avatarId)"] }
        if (-not $info) { continue }
        $order = @($info['SkillOrder'] | ForEach-Object { "$_" })
        $slm = $a.skillLevelMap.PSObject.Properties
        if (@($order | Where-Object { $slm[$_] }).Count -lt 3) {
            # ids don't match (e.g. Traveler): use the 3 lowest skill ids = attack, skill, burst
            $order = @($slm | Sort-Object { [long]$_.Name } | Select-Object -First 3 | ForEach-Object { $_.Name })
        }
        $tal = @()
        for ($i = 0; $i -lt [math]::Min(3, $order.Count); $i++) {
            $p = $slm[$order[$i]]
            $tal += [ordered]@{ name = $labels[$i]; lvl = $(if ($p) { [int]$p.Value } else { 0 }) }
        }
        $w = $a.equipList | Where-Object { $_.flat.itemType -eq 'ITEM_WEAPON' } | Select-Object -First 1
        $wp = $null
        if ($w) {
            $aff = if ($w.weapon.affixMap) { ($w.weapon.affixMap.PSObject.Properties | Select-Object -First 1).Value + 1 } else { 1 }
            $wp = [ordered]@{ name = (T $w.flat.nameTextMapHash $w.flat.icon); lvl = [int]$w.weapon.level; r = $aff }
        }
        $rel = @()
        foreach ($e in $a.equipList) {
            if ($e.flat.itemType -ne 'ITEM_RELIQUARY') { continue }
            $rel += [ordered]@{
                pos = $slotNames[$e.flat.equipType]; name = (T $e.flat.nameTextMapHash $e.flat.icon); set = (T $e.flat.setNameTextMapHash $e.flat.icon)
                lvl = [int]($e.reliquary.level - 1)
                main = (Fmt $e.flat.reliquaryMainstat.mainPropId $e.flat.reliquaryMainstat.statValue)
                subs = @($e.flat.reliquarySubstats | ForEach-Object { Fmt $_.appendPropId $_.statValue })
            }
        }
        $rel = @($rel | Sort-Object { $slotOrder.IndexOf($_.pos) })
        $fp = $a.fightPropMap
        $st = @(
            [ordered]@{ n = 'HP'; v = "$([math]::Round($fp.'2000'))" }
            [ordered]@{ n = 'ATK'; v = "$([math]::Round($fp.'2001'))" }
            [ordered]@{ n = 'DEF'; v = "$([math]::Round($fp.'2002'))" }
            [ordered]@{ n = 'Elemental Mastery'; v = "$([math]::Round($fp.'28'))" }
            [ordered]@{ n = 'Crit Rate'; v = "$([math]::Round($fp.'20' * 100, 1))%" }
            [ordered]@{ n = 'Crit DMG'; v = "$([math]::Round($fp.'22' * 100, 1))%" }
            [ordered]@{ n = 'Energy Recharge'; v = "$([math]::Round($fp.'23' * 100, 1))%" }
        )
        $list += [ordered]@{
            id = [long]$a.avatarId; name = (T $info['NameTextMapHash']); lvl = [int]$a.propMap.'4001'.val
            fr = [int]$a.fetterInfo.expLevel; con = $(if ($a.talentIdList) { @($a.talentIdList).Count } else { 0 })
            wp = $wp; tal = $tal; rel = $rel; st = $st
        }
    }
    return [ordered]@{ source = 'enka'; fetchedAt = (Get-Date).ToString('s'); uid = "$($cfg.uid)"; list = $list }
}

function Update-Enka {
    $out = Build-Enka
    $locFile = Join-Path $DataDir 'store-loc.json'
    if ($script:miss -gt 0 -and (Test-Path $locFile) -and ((Get-Date) - (Get-Item $locFile).LastWriteTime).TotalHours -gt 24) {
        # cached name tables may be outdated: re-download once and retry
        Write-Host "Some names were missing, refreshing name tables..."
        Remove-Item (Join-Path $DataDir 'store-*.json') -ErrorAction SilentlyContinue
        $out = Build-Enka
    }
    Save-Data 'enka' $out
}

function Update-Data([string]$src = 'hoyolab') {
    if ($src -eq 'enka') { Update-Enka } else { Update-HoyoLAB }
}

if ($Source) { Update-Data $Source }