$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$cfg = Join-Path $root 'libs\hbb_common\src\config.rs'
$sec = Join-Path $root 'libs\hbb_common\src\password_security.rs'

foreach ($f in @($cfg, $sec)) {
    if (-not (Test-Path -LiteralPath $f)) { throw "missing file: $f" }
}

# 1) built-in rendezvous server + public key
$t = Get-Content -LiteralPath $cfg -Raw
$t = $t.Replace('pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];', 'pub const RENDEZVOUS_SERVERS: &[&str] = &["rdp.linktek.com.cn"];')
$t = $t.Replace('pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";', 'pub const RS_PUB_KEY: &str = "Y5j2hI+c1KMypGA5glAJ9Eti1lworuoS9eZDFz8nf3E=";')

# 2) factory preset permanent password (sha256(password + salt), base64)
$oldHard = 'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
$newHard = 'pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([' + "`n" +
    '        ("password".to_owned(), "00TqTfd/BqEbI8SAMRARCrxXLdd+x+Xcplq2zvRZgMVzo=".to_owned()),' + "`n" +
    '        ("salt".to_owned(), "LinktekRustdesk2026PresetSaltAbc".to_owned()),' + "`n" +
    '    ]));'
$t = $t.Replace($oldHard, $newHard)

if (-not $t.Contains('rdp.linktek.com.cn')) { throw 'rendezvous server patch failed' }
if (-not $t.Contains('00TqTfd/BqEbI8SAMRARCrxXLdd')) { throw 'preset password patch failed' }
if (-not $t.Contains('Y5j2hI+c1KMypGA5glAJ9Eti1lworuoS9eZDFz8nf3E=')) { throw 'public key patch failed' }
Set-Content -LiteralPath $cfg -Value $t -NoNewline

# 3) one-time password must be numeric only
$p = Get-Content -LiteralPath $sec -Raw
$p = $p.Replace('if Config::get_bool_option(crate::config::keys::OPTION_ALLOW_NUMERNIC_ONE_TIME_PASSWORD) {', 'if true || Config::get_bool_option(crate::config::keys::OPTION_ALLOW_NUMERNIC_ONE_TIME_PASSWORD) {')
if (-not $p.Contains('if true || Config::get_bool_option')) { throw 'numeric one-time password patch failed' }
Set-Content -LiteralPath $sec -Value $p -NoNewline

Write-Host 'Custom client patch applied: rendezvous=rdp.linktek.com.cn, preset password set, numeric OTP forced.'