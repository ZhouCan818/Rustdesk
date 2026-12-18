$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
$cfg = Join-Path $root 'libs/hbb_common/src/config.rs'
$lite = ($env:LITE -eq 'true')

if (-not (Test-Path -LiteralPath $cfg)) { throw "missing file: $cfg" }

$raw = [IO.File]::ReadAllText($cfg)
# keep whatever line ending the checkout produced (LF on linux, CRLF possible on windows)
$nl = if ($raw.Contains("`r`n")) { "`r`n" } else { "`n" }
$t = $raw

# 1) built-in rendezvous server + public key
$t = $t.Replace('pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];', 'pub const RENDEZVOUS_SERVERS: &[&str] = &["rdp.linktek.com.cn"];')
$t = $t.Replace('pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";', 'pub const RS_PUB_KEY: &str = "Y5j2hI+c1KMypGA5glAJ9Eti1lworuoS9eZDFz8nf3E=";')

# 2) factory preset permanent password (sha256(password + salt), base64)
$oldHard = 'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
$newHard = 'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([' + $nl +
    '        ("password".to_owned(), "00TqTfd/BqEbI8SAMRARCrxXLdd+x+Xcplq2zvRZgMVzo=".to_owned()),' + $nl +
    '        ("salt".to_owned(), "LinktekRustdesk2026PresetSaltAbc".to_owned()),' + $nl +
    '    ]));'
$t = $t.Replace($oldHard, $newHard)

# 3) default server-level settings: numeric one-time password on, startup update check off
#    IMPORTANT: the desktop UI reads option states through main_get_option_sync ->
#    ui_interface::get_option, which on Windows returns a cached map filled from
#    Config::get_options() (= DEFAULT_SETTINGS + CONFIG2 + OVERWRITE_SETTINGS).
#    That map does NOT include DEFAULT_LOCAL_SETTINGS, so any default that must be
#    reflected in the settings UI has to be duplicated here as well.
$oldDef = 'pub static ref DEFAULT_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
$newDef = 'pub static ref DEFAULT_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([' + $nl +
    '        ("allow-numeric-one-time-password".to_owned(), "Y".to_owned()),' + $nl +
    '        ("enable-check-update".to_owned(), "N".to_owned()),' + $nl +
    '        ("enable-udp-punch".to_owned(), "Y".to_owned()),' + $nl +
    '        ("enable-ipv6-punch".to_owned(), "Y".to_owned()),' + $nl +
    '        ("direct-server".to_owned(), "Y".to_owned()),' + $nl +
    '        ("direct-access-port".to_owned(), "21118".to_owned()),' + $nl +
    '    ]));'
$t = $t.Replace($oldDef, $newDef)

# 3b) default LOCAL settings: force UDP/IPv6 hole punching on.
#     Reason: get_local_option() returns "N" for enable-udp-punch / enable-ipv6-punch /
#     enable-webrtc when the value is empty AND the rendezvous server is not a public
#     one. With a self-hosted server that silently disables P2P, so a non-empty default
#     here is required to opt back in.
$oldLoc = 'pub static ref DEFAULT_LOCAL_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
$newLoc = 'pub static ref DEFAULT_LOCAL_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([' + $nl +
    '        ("enable-udp-punch".to_owned(), "Y".to_owned()),' + $nl +
    '        ("enable-ipv6-punch".to_owned(), "Y".to_owned()),' + $nl +
    '        ("direct-server".to_owned(), "Y".to_owned()),' + $nl +
    '        ("direct-access-port".to_owned(), "21118".to_owned()),' + $nl +
    '    ]));'
$t = $t.Replace($oldLoc, $newLoc)

if (-not $t.Contains('rdp.linktek.com.cn')) { throw 'rendezvous server patch failed' }
if (-not $t.Contains('00TqTfd/BqEbI8SAMRARCrxXLdd')) { throw 'preset password patch failed' }
if (-not $t.Contains('Y5j2hI+c1KMypGA5glAJ9Eti1lworuoS9eZDFz8nf3E=')) { throw 'public key patch failed' }
if (-not $t.Contains('"allow-numeric-one-time-password".to_owned(), "Y"')) { throw 'numeric password default patch failed' }
if (-not $t.Contains('"enable-check-update".to_owned(), "N"')) { throw 'check-update default patch failed' }
if (-not $t.Contains('"enable-udp-punch".to_owned(), "Y"')) { throw 'udp punch local default patch failed' }
if (-not $t.Contains('"enable-ipv6-punch".to_owned(), "Y"')) { throw 'ipv6 punch local default patch failed' }
if (-not $t.Contains('"direct-server".to_owned(), "Y"')) { throw 'direct IP access default patch failed' }
if (-not $t.Contains('direct-access-port".to_owned(), "21118"')) { throw 'direct IP access port default patch failed' }
# block-level checks: make sure both maps were really replaced (UI chain + runtime chain)
if (-not $t.Contains($newDef)) { throw 'DEFAULT_SETTINGS block was not applied' }
if (-not $t.Contains($newLoc)) { throw 'DEFAULT_LOCAL_SETTINGS block was not applied' }

# 4) lite edition only: incoming-only client (upstream hides the remote-connect pane
#    and the settings entry whenever conn-type is "incoming")
if ($lite) {
    $saltLine = '        ("salt".to_owned(), "LinktekRustdesk2026PresetSaltAbc".to_owned()),'
    $withConn = $saltLine + $nl + '        ("conn-type".to_owned(), "incoming".to_owned()),'
    if (-not $t.Contains($saltLine)) { throw 'lite: salt line not found' }
    $t = $t.Replace($saltLine, $withConn)
    if (-not $t.Contains('("conn-type".to_owned(), "incoming".to_owned())')) { throw 'lite: conn-type patch failed' }
}

[IO.File]::WriteAllText($cfg, $t)

# 5) lite edition only: drop the "..." button next to the ID
if ($lite) {
    $hp = Join-Path $root 'flutter/lib/desktop/pages/desktop_home_page.dart'
    if (-not (Test-Path -LiteralPath $hp)) { throw "missing file: $hp" }
    $d = [IO.File]::ReadAllText($hp)
    # line-ending agnostic: match the indented call and its trailing newline (LF or CRLF)
    $pattern = '(?m)^[ \t]*buildPopupMenu\(context\)\r?\n'
    $hits = ([regex]::Matches($d, $pattern)).Count
    if ($hits -ne 1) { throw "lite: expected exactly 1 buildPopupMenu call line, found $hits" }
    $d = [regex]::Replace($d, $pattern, '')
    if ($d -match '(?m)^[ \t]*buildPopupMenu\(context\)') { throw 'lite: popup menu removal failed' }
    [IO.File]::WriteAllText($hp, $d)
    Write-Host 'Lite edition: removed the "..." menu on the ID card.'
}

if ($lite) {
    Write-Host 'Patch summary: rendezvous=rdp.linktek.com.cn, preset password, numeric OTP=Y, check-update=N, udp/ipv6 punch=Y, direct IP access=Y (21118), edition=lite (incoming-only).'
} else {
    Write-Host 'Patch summary: rendezvous=rdp.linktek.com.cn, preset password, numeric OTP=Y, check-update=N, udp/ipv6 punch=Y, direct IP access=Y (21118), edition=full.'
}
