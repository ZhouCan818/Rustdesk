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

# 5b) lite edition only: drop the "Quit" button shown when the client is incoming-only
#     (conn-type=incoming, which lite always sets). Measured on a real install: that
#     button only closes the window - the tray icon survives and the service keeps
#     serving - so it duplicates the title-bar X and just adds a confusing entry to an
#     otherwise minimal UI. full builds never enter this branch, so they are untouched.
if ($lite) {
    $hp2 = Join-Path $root 'flutter/lib/desktop/pages/desktop_home_page.dart'
    if (-not (Test-Path -LiteralPath $hp2)) { throw "missing file: $hp2" }
    $d2 = [IO.File]::ReadAllText($hp2)
    if ($d2.Contains('LITE: quit button removed')) { throw 'lite: quit button already removed' }
    $d2nl = if ($d2.Contains("`r`n")) { "`r`n" } else { "`n" }
    $quitPattern = '(?s)[ \t]*if \(bind\.isIncomingOnly\(\)\) \{.*?\.marginAll\(14\);\r?\n[ \t]*\}'
    $qm = [regex]::Matches($d2, $quitPattern)
    if ($qm.Count -ne 1) { throw "lite: expected exactly 1 incoming-only quit block, found $($qm.Count)" }
    $quitNew = '    if (bind.isIncomingOnly()) {' + $d2nl +
        '      // LITE: quit button removed (the title-bar X still closes the window)' + $d2nl +
        '      return Container();' + $d2nl +
        '    }'
    $d2 = [regex]::Replace($d2, $quitPattern, $quitNew, 1)
    if ($d2.Contains('.marginAll(14)')) { throw 'lite: quit button removal failed' }
    if (-not $d2.Contains('// LITE: quit button removed')) { throw 'lite: replaced block missing' }
    if (-not $d2.Contains('return Container();')) { throw 'lite: return Container missing' }
    [IO.File]::WriteAllText($hp2, $d2)
    Write-Host 'Lite edition: removed the "Quit" button.'
}

# 6) Windows only: the tray "Stop service" item must STOP the service instead of
#    uninstalling it.
#    Upstream maps stop-service == "Y" straight to uninstall_service(), which runs
#    "sc stop" + "sc delete", deletes the Startup tray shortcut and kills the user
#    session - so Windows has no service left to start on the next boot.
#    The option is really an install/uninstall toggle (the else-branch calls
#    install_service()), which is why the "stop service" wording never matched what
#    the button did. Keep the registration, only stop it, then exit the tray.
#    NOTE: installer_handoff's batch template runs {commands} and then "exit /b 0"
#    without per-line errorlevel checks, so a failing "sc stop" (e.g. 1062 when the
#    service is already stopped) does not abort the taskkill lines that follow.
$winPath = Join-Path $root 'src/platform/windows.rs'
if (-not (Test-Path -LiteralPath $winPath)) { throw "missing file: $winPath" }
$wt = [IO.File]::ReadAllText($winPath)
$wAnchor = 'pub fn install_service() -> bool {'
if (-not $wt.Contains($wAnchor)) { throw 'windows.rs: install_service anchor not found' }
if ($wt.Contains('pub fn stop_service_only(')) { throw 'windows.rs: stop_service_only already present' }
$wNew = @(
    'pub fn stop_service_only(_show_new_window: bool) -> bool {'
    '    log::info!("Stopping service, keeping its registration...");'
    '    let filter = format!(" /FI \"PID ne {}\"", get_current_pid());'
    '    let cmds = format!('
    '        "'
    '    chcp 65001'
    '    sc stop {app_name}'
    '    taskkill /F /IM {broker_exe}'
    '    taskkill /F /IM {app_name}.exe{filter}'
    '    ",'
    '        app_name = crate::get_app_name(),'
    '        broker_exe = WIN_TOPMOST_INJECTED_PROCESS_EXE,'
    '    );'
    '    if let Err(err) = run_cmds(cmds, false, "stop-service") {'
    '        log::debug!("{err}");'
    '        return true;'
    '    }'
    '    std::process::exit(0);'
    '}'
    ''
) -join $nl
$wt = $wt.Replace($wAnchor, $wNew + $nl + $wAnchor)
if (-not $wt.Contains('pub fn stop_service_only(')) { throw 'windows.rs: stop_service_only insert failed' }
if (([regex]::Matches($wt, [regex]::Escape('pub fn stop_service_only('))).Count -ne 1) { throw 'windows.rs: unexpected stop_service_only count' }
[IO.File]::WriteAllText($winPath, $wt)

# 7) Windows only: point the stop-service branch at stop_service_only() and keep the
#    upstream uninstall behaviour for Linux.
$uiPath = Join-Path $root 'src/ui_interface.rs'
if (-not (Test-Path -LiteralPath $uiPath)) { throw "missing file: $uiPath" }
$ut = [IO.File]::ReadAllText($uiPath)
$uOld = @(
    '        #[cfg(any(target_os = "windows", target_os = "linux"))]'
    '        {'
    '            if crate::platform::is_installed() {'
    '                if value == "Y" {'
    '                    if crate::platform::uninstall_service(true, false) {'
    '                        return;'
    '                    }'
    '                } else {'
    '                    if crate::platform::install_service() {'
    '                        return;'
    '                    }'
    '                }'
    '                return;'
    '            }'
    '        }'
) -join $nl
$uNew = @(
    '        #[cfg(target_os = "windows")]'
    '        {'
    '            if crate::platform::is_installed() {'
    '                if value == "Y" {'
    '                    if crate::platform::stop_service_only(true) {'
    '                        return;'
    '                    }'
    '                } else {'
    '                    if crate::platform::install_service() {'
    '                        return;'
    '                    }'
    '                }'
    '                return;'
    '            }'
    '        }'
    '        #[cfg(target_os = "linux")]'
    '        {'
    '            if crate::platform::is_installed() {'
    '                if value == "Y" {'
    '                    if crate::platform::uninstall_service(true, false) {'
    '                        return;'
    '                    }'
    '                } else {'
    '                    if crate::platform::install_service() {'
    '                        return;'
    '                    }'
    '                }'
    '                return;'
    '            }'
    '        }'
) -join $nl
if (-not $ut.Contains($uOld)) { throw 'ui_interface.rs: stop-service block not found' }
$ut = $ut.Replace($uOld, $uNew)
if (-not $ut.Contains('crate::platform::stop_service_only(true)')) { throw 'ui_interface.rs: stop_service_only call not wired' }
[IO.File]::WriteAllText($uiPath, $ut)

# 8) Windows only: hide the uninstall entries so staff cannot casually remove the app.
#    8a) stop creating "<Start Menu>\<App>\Uninstall <App>.lnk"
#    8b) mark the ARP entry SystemComponent=1 so "Settings > Apps" does not list it
#    The copy into the install directory ("{path}\Uninstall <App>.lnk") is deliberately
#    kept: it stays as the single uninstall entry point for IT (it needs UAC anyway).
#    DisplayName / InstallLocation / Version stay untouched, so is_installed(),
#    get_install_info() and the lower-version check behave exactly as before.
$wt = [IO.File]::ReadAllText($winPath)
$smLine = 'copy /Y \"{tmp_path}\\Uninstall {app_name}.lnk\" \"{start_menu}\\\"'
if (-not $wt.Contains($smLine)) { throw 'windows.rs: start-menu uninstall shortcut line not found' }
$wt = $wt.Replace($nl + $smLine, '')
if ($wt.Contains($smLine)) { throw 'windows.rs: start-menu uninstall shortcut line still present' }
$dirLine = 'copy /Y \"{tmp_path}\\Uninstall {app_name}.lnk\" \"{path}\\\"'
if (-not $wt.Contains($dirLine)) { throw 'windows.rs: install-dir uninstall shortcut line must be kept' }
$dispLine = 'reg add {subkey} /f /v DisplayName /t REG_SZ /d \"{app_name}\"'
if (-not $wt.Contains($dispLine)) { throw 'windows.rs: DisplayName line not found' }
$sysLine = 'reg add {subkey} /f /v SystemComponent /t REG_DWORD /d 1'
if ($wt.Contains($sysLine)) { throw 'windows.rs: SystemComponent already present' }
$wt = $wt.Replace($dispLine, $dispLine + $nl + $sysLine)
if (-not $wt.Contains($sysLine)) { throw 'windows.rs: SystemComponent insert failed' }
[IO.File]::WriteAllText($winPath, $wt)

# 9) Windows only: the tray "Stop service" item calls uninstall_service() directly from
#    src/tray.rs and never goes through ui_interface::set_option, which is why patching
#    ui_interface.rs alone had no effect at runtime (confirmed against build #14).
#    src/tray.rs is compiled on every desktop platform, so the call needs a cfg split.
$trayPath = Join-Path $root 'src/tray.rs'
if (-not (Test-Path -LiteralPath $trayPath)) { throw "missing file: $trayPath" }
$tt = [IO.File]::ReadAllText($trayPath)
if ($tt.Contains('stop_service_only')) { throw 'tray.rs: already patched' }
$trayPattern = '(?m)^([ \t]*)if !crate::platform::uninstall_service\(false, false\) \{'
$tm = [regex]::Match($tt, $trayPattern)
if (-not $tm.Success) { throw 'tray.rs: stop-service call line not found' }
$ind = $tm.Groups[1].Value
$trayLines = @(
    '#[cfg(windows)]'
    'let stop_result = crate::platform::stop_service_only(false);'
    '#[cfg(not(windows))]'
    'let stop_result = crate::platform::uninstall_service(false, false);'
    'if !stop_result {'
)
$trayNew = ($trayLines | ForEach-Object { $ind + $_ }) -join $nl
$tt = $tt.Replace($tm.Value, $trayNew)
if (-not $tt.Contains('crate::platform::stop_service_only(false)')) { throw 'tray.rs: stop_service_only call not wired' }
if ($tt.Contains('if !crate::platform::uninstall_service(false, false) {')) { throw 'tray.rs: legacy call still present' }
if (([regex]::Matches($tt, 'stop_result')).Count -ne 3) { throw 'tray.rs: stop_result count unexpected' }
[IO.File]::WriteAllText($trayPath, $tt)

# 11) Windows only: the tray icon is taken from flutter_assets/assets/icon.png (512x512 for
#     this brand) and handed to the shell as an HICON without any downscale, so Windows
#     resamples 512 -> 16 by picking every 32nd pixel and the tray shows hard aliased edges
#     (confirmed on the ARGOSY build). Prefer a purpose-drawn 64x64 tray_icon.png and resize
#     it to the exact size the shell asks for, GetSystemMetrics(SM_CXSMICON) being
#     16/20/24/28/32/40/48 at 100/125/150/175/200/250/300 percent DPI.
$tt = [IO.File]::ReadAllText($trayPath)
if ($tt.Contains('tray_icon.png')) { throw 'tray.rs: tray icon already patched' }

$patA = '(?m)^([ \t]*)#\[cfg\(windows\)\]\r?\n[ \t]*let path = path\.join\(r"data\\flutter_assets\\assets\\icon\.png"\);\r?\n'
$mA = [regex]::Match($tt, $patA)
if (-not $mA.Success) { throw 'tray.rs: windows icon asset path not found' }
$indA = $mA.Groups[1].Value
$linesA = @(
    '#[cfg(windows)]'
    'let path = {'
    '    let assets = path.join(r"data\flutter_assets\assets");'
    '    let tray = assets.join("tray_icon.png");'
    '    if tray.exists() { tray } else { assets.join("icon.png") }'
    '};'
)
$tt = $tt.Replace($mA.Value, (($linesA | ForEach-Object { $indA + $_ }) -join $nl) + $nl)

$patB = '(?m)^([ \t]*)let image = load_icon_from_asset\(\)\r?\n[ \t]*\.unwrap_or\(image::load_from_memory\(icon\)\.context\("Failed to open icon path"\)\?\)\r?\n[ \t]*\.into_rgba8\(\);\r?\n'
$mB = [regex]::Match($tt, $patB)
if (-not $mB.Success) { throw 'tray.rs: tray icon load block not found' }
$indB = $mB.Groups[1].Value
$linesB = @(
    'let image = load_icon_from_asset()'
    '    .unwrap_or(image::load_from_memory(icon).context("Failed to open icon path")?);'
    '#[cfg(windows)]'
    'let image = {'
    '    let s = unsafe { winapi::um::winuser::GetSystemMetrics(winapi::um::winuser::SM_CXSMICON) };'
    '    let s = if (16..=64).contains(&s) { s as u32 } else { 16 };'
    '    image.resize_exact(s, s, image::imageops::FilterType::Lanczos3)'
    '};'
    'let image = image.into_rgba8();'
)
$tt = $tt.Replace($mB.Value, (($linesB | ForEach-Object { $indB + $_ }) -join $nl) + $nl)

if (-not $tt.Contains('tray_icon.png')) { throw 'tray.rs: tray icon path not wired' }
if (-not $tt.Contains('SM_CXSMICON')) { throw 'tray.rs: tray icon size lookup missing' }
if (([regex]::Matches($tt, 'into_rgba8\(\)')).Count -ne 1) { throw 'tray.rs: into_rgba8 count unexpected' }
[IO.File]::WriteAllText($trayPath, $tt)
Write-Host 'Windows: tray icon prefers 64x64 tray_icon.png, resized to SM_CXSMICON.'

# 12) desktop default view style = adaptive ("适应窗口") instead of upstream's original
#     ("原始尺寸").
#     This option does NOT live in DEFAULT_SETTINGS. The settings page reads and writes it
#     through main_get_user_default_option / main_set_user_default_option, i.e.
#     UserDefaultConfig (_default.toml), so what a fresh install starts with is decided only
#     by the hard-coded fallback inside UserDefaultConfig::get().
#     get_string(key, default, others) returns `default` both when nothing is stored and when
#     the stored value is not listed in `others`. Swapping the two arguments therefore keeps
#     the accepted set as {original, adaptive} while flipping which value a fresh install
#     gets. Users can still select "Scale original" afterwards - this is a default, not a lock.
$cfgV = [IO.File]::ReadAllText($cfg)
$vsOld = 'keys::OPTION_VIEW_STYLE => self.get_string(key, "original", vec!["adaptive"]),'
$vsNew = 'keys::OPTION_VIEW_STYLE => self.get_string(key, "adaptive", vec!["original"]),'
$vsCnt = ([regex]::Matches($cfgV, [regex]::Escape($vsOld))).Count
if ($vsCnt -ne 1) { throw "config.rs: expected exactly 1 desktop view_style default line, found $vsCnt" }
$cfgV = $cfgV.Replace($vsOld, $vsNew)
if (([regex]::Matches($cfgV, [regex]::Escape($vsOld))).Count -ne 0) { throw 'config.rs: old view_style default still present' }
# the android/ios branch already reads adaptive/original, so after the swap the line exists twice
if (([regex]::Matches($cfgV, [regex]::Escape($vsNew))).Count -ne 2) { throw 'config.rs: unexpected view_style line count after patch' }
$vsCtx = '#\[cfg\(not\(any\(target_os = "android", target_os = "ios"\)\)\)\]\s+keys::OPTION_VIEW_STYLE => self\.get_string\(key, "adaptive", vec!\["original"\]\),'
if (([regex]::Matches($cfgV, $vsCtx)).Count -ne 1) { throw 'config.rs: desktop view_style branch not confirmed' }
[IO.File]::WriteAllText($cfg, $cfgV)
Write-Host 'Desktop: default view style = adaptive.'

if ($lite) {
    Write-Host 'Patch summary: rendezvous=rdp.linktek.com.cn, preset password, numeric OTP=Y, check-update=N, udp/ipv6 punch=Y, direct IP access=Y (21118), stop-service=stop-only (tray), uninstall-entries=hidden, quit-button=hidden, tray-icon=scaled(SM_CXSMICON), view-style=adaptive, edition=lite (incoming-only).'
} else {
    Write-Host 'Patch summary: rendezvous=rdp.linktek.com.cn, preset password, numeric OTP=Y, check-update=N, udp/ipv6 punch=Y, direct IP access=Y (21118), stop-service=stop-only (tray), uninstall-entries=hidden, tray-icon=scaled(SM_CXSMICON), view-style=adaptive, edition=full.'
}
