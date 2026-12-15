$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
$cfg = Join-Path $root 'libs/hbb_common/src/config.rs'

if (-not (Test-Path -LiteralPath $cfg)) { throw "missing file: $cfg" }

$nl = [string][char]10
$t = Get-Content -LiteralPath $cfg -Raw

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

# 3) default settings: numeric one-time password checked by default
$oldDef = 'pub static ref DEFAULT_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
$newDef = 'pub static ref DEFAULT_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([' + $nl +
    '        ("allow-numeric-one-time-password".to_owned(), "Y".to_owned()),' + $nl +
    '    ]));'
$t = $t.Replace($oldDef, $newDef)

if (-not $t.Contains('rdp.linktek.com.cn')) { throw 'rendezvous server patch failed' }
if (-not $t.Contains('00TqTfd/BqEbI8SAMRARCrxXLdd')) { throw 'preset password patch failed' }
if (-not $t.Contains('Y5j2hI+c1KMypGA5glAJ9Eti1lworuoS9eZDFz8nf3E=')) { throw 'public key patch failed' }
if (-not $t.Contains('"allow-numeric-one-time-password".to_owned(), "Y"')) { throw 'numeric password default patch failed' }
Set-Content -LiteralPath $cfg -Value $t -NoNewline

Write-Host 'Custom client patch applied: rendezvous=rdp.linktek.com.cn, preset password, numeric OTP default=Y.'