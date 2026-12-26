# Cloud Talk / Vice Talk on a real Windows (GitHub runner), from the installers in setup-url.txt / vice-url.txt:
#  1. Cloud installer /S: files, brand.json (cloud), Start menu shortcut;
#  2. Telegram blocked for CloudTalk.exe by Windows Firewall (as from Russia), our test bypass server (VLESS + Reality)
#     on the runner, talk.json with Telegram Desktop's public development keys and that server;
#  3. CloudTalk.exe: direct attempt fails → bypass turns on by itself → connected through the xray core or, in an
#     installer that has it, the auto-pick helper talknet.exe (docs/HELPER.md); screenshot;
#  4. Vice installer over it: own folder, brand vice, Cloud removed, window title «Vice Talk», connects too;
#  5. the 12 skins (0.1.6): the New Year theme of the published 0.1.3 becomes a skin after the update, every skin on the
#     first screen, in Telegram's own preview of a theme (chat list, messages, wallpaper) and in the list «Оформление»,
#     the choice after a restart (a dark and a light one), the messenger's skin (me-open.json), the icon set, a new Vice
#     install. Screens behind the sign-in to Telegram need a real account: not checked here.
#  6. the in-app update (0.1.8): an entry of the download list without our signature, with a wrong or somebody else's one is not
#     offered; with a valid one it is; the published previous version updates itself, the skin and the account stay.
$ErrorActionPreference = 'Continue'
$R = "$PWD\results"; New-Item -ItemType Directory -Force $R | Out-Null
$SUM = "$R\summary.txt"; '' | Out-File $SUM -Encoding utf8
$script:fails = 0
function ok($t)   { "OK   $t" | Tee-Object -FilePath $SUM -Append }
function bad($t)  { "FAIL $t" | Tee-Object -FilePath $SUM -Append; $script:fails++ }
function note($t) { "--   $t" | Tee-Object -FilePath $SUM -Append }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function shot($name) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $bmp.Save("$R\$name.png"); $g.Dispose(); $bmp.Dispose()
  } catch { note "screenshot ${name}: $_" }
}
function fetch($urlFile, $shaFile, $out) {
  $u = (Get-Content $urlFile -First 1).Trim(); $s = (Get-Content $shaFile -First 1).Trim()
  # a local file (the private build repository's own release, tools/ci/talk-win-check.yml) or a link
  if (Test-Path $u) { Copy-Item $u $out -Force } else { Invoke-WebRequest $u -OutFile $out -UseBasicParsing }
  if ((Get-FileHash $out -Algorithm SHA256).Hash.ToLower() -ne $s) { bad "sha256 of $out"; return $false }
  return $true
}

# ---------- test bypass server under its own exe path (not blocked)
New-Item -ItemType Directory -Force C:\xrsrv | Out-Null
Invoke-WebRequest "https://github.com/XTLS/Xray-core/releases/download/v26.11.9/Xray-windows-64.zip" -OutFile C:\xrsrv\x.zip -UseBasicParsing
Expand-Archive C:\xrsrv\x.zip C:\xrsrv -Force
$keys = & C:\xrsrv\xray.exe x25519
$priv = (($keys | Select-String 'PrivateKey') -split ': ')[1].Trim()
$pub = (($keys | Select-String 'Password|PublicKey' | Select-Object -First 1) -split ': ')[1].Trim()
$uuid = (& C:\xrsrv\xray.exe uuid).Trim()
$sid = -join ((1..8) | ForEach-Object { '{0:x2}' -f (Get-Random -Max 256) })
@"
{"log":{"loglevel":"warning","access":"C:/xrsrv/access.log"},
 "inbounds":[{"listen":"127.0.0.1","port":7443,"protocol":"vless","settings":{"clients":[{"id":"$uuid","flow":"xtls-rprx-vision"}],"decryption":"none"},
   "streamSettings":{"network":"tcp","security":"reality","realitySettings":{"dest":"www.microsoft.com:443","serverNames":["www.microsoft.com"],"privateKey":"$priv","shortIds":["$sid"]}}}],
 "outbounds":[{"protocol":"freedom"}]}
"@ | Out-File C:\xrsrv\server.json -Encoding ascii
Start-Process C:\xrsrv\xray.exe -ArgumentList 'run','-c','C:\xrsrv\server.json' -WindowStyle Hidden
Start-Sleep 2
$outb = "{`"protocol`":`"vless`",`"settings`":{`"vnext`":[{`"address`":`"127.0.0.1`",`"port`":7443,`"users`":[{`"id`":`"$uuid`",`"flow`":`"xtls-rprx-vision`",`"encryption`":`"none`"}]}]},`"streamSettings`":{`"network`":`"tcp`",`"security`":`"reality`",`"realitySettings`":{`"serverName`":`"www.microsoft.com`",`"fingerprint`":`"chrome`",`"publicKey`":`"$pub`",`"shortId`":`"$sid`"}}}"
# Telegram Desktop's public development keys (TDESKTOP_API_TEST) — CI only, never in a published build
$ver = (Get-Content "$PSScriptRoot\..\..\..\VERSION" -First 1).Trim()
$talkcfg = "{`"api_id`":17349,`"api_hash`":`"344583e45741c457fe1862106095a5eb`",`"version`":`"$ver`",`"bypass`":{`"mode`":`"auto`",`"xray`":[$outb],`"mtproto`":[]}}"
$tgNets = '149.154.160.0/20','91.108.4.0/22','91.108.8.0/22','91.108.12.0/22','91.108.16.0/22','91.108.20.0/22','91.108.56.0/22','95.161.64.0/20','185.76.151.0/24','2001:67c:4e8::/48','2001:b28:f23d::/48','2001:b28:f23f::/48'

# an older exe keeps its data next to itself for an administrator: the check can send it to AppData explicitly
function start-talk($exe) {
  if (Test-Path "$PSScriptRoot\force-workdir.txt") { return (Start-Process $exe -ArgumentList '-workdir', "`"$env:APPDATA\Cloud Talk`"" -PassThru) }
  return (Start-Process $exe -PassThru)
}
# what opens the local port in this installer: the auto-pick helper or the xray core
function core-of($dir) { if (Test-Path "$dir\talknet.exe") { 'talknet' } else { 'xray' } }
function core-alive($dir) { [bool](Get-Process xray, talknet -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$dir*" }) }
function run-line($dir, $line, $name) {
  $core = core-of $dir; $up = if ($core -eq 'talknet') { 'auto-pick up on' } else { 'xray up on' }
  $exe = "$dir\CloudTalk.exe"
  New-NetFirewallRule -DisplayName "talk-block-$line" -Direction Outbound -Program $exe -RemoteAddress $tgNets -Action Block | Out-Null
  Set-NetFirewallProfile -All -Enabled True
  $talkcfg | Out-File "$dir\talk.json" -Encoding ascii
  $data = "$env:APPDATA\Cloud Talk"
  Remove-Item "$data\log.txt", "$data\tdata\tgx\bypass.json" -ErrorAction SilentlyContinue   # direct first, nothing remembered
  New-Item -ItemType Directory -Force "$env:APPDATA\Cloud Talk" | Out-Null
  $p = start-talk $exe
  $log = "$data\log.txt"
  $deadline = (Get-Date).AddSeconds(150)
  $seen = @{}
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 3
    if (Test-Path $log) {
      $t = Get-Content $log -Raw -ErrorAction SilentlyContinue
      foreach ($k in 'Tgx: brand','enable: auto',$up,'telegram state 2 (bypass)') { if ($t -match [regex]::Escape($k)) { $seen[$k] = $true } }
      if ($seen['telegram state 2 (bypass)']) { break }
    }
  }
  Start-Sleep 4
  shot "$line-window"
  $t = if (Test-Path $log) { Get-Content $log -Raw } else { '' }
  ($t -split "`n" | Select-String 'Tgx:' | Select-Object -Last 40) | Out-File "$R\$line-tgx.txt" -Encoding utf8
  Copy-Item $log "$R\$line-log.txt" -ErrorAction SilentlyContinue
  $b = ($t -split "`n" | Select-String 'Tgx: brand' | Select-Object -First 1)
  if ($b -and "$b" -match "brand $line, api set") { ok "${name}: brand $line, api keys from talk.json" } else { bad "${name}: brand line '$b'" }
  if ($seen['enable: auto']) { ok "${name}: direct failed, bypass turned on by itself" } else { bad "${name}: bypass did not turn on" }
  if ($seen[$up]) { ok "${name}: $core running" } else { bad "${name}: $core did not start" }
  if ($seen['telegram state 2 (bypass)']) { ok "${name}: Telegram connected through the bypass" } else { bad "${name}: no connection through the bypass" }
  if (core-alive $dir) { ok "${name}: $core.exe child alive" } else { bad "${name}: no $core.exe from $dir" }
  if (Test-Path "$dir\tdata") { bad "${name}: data next to the program, not in AppData" } elseif (Test-Path "$data\tdata") { ok "${name}: data in AppData" } else { bad "${name}: no data folder" }
  $title = (Get-Process CloudTalk -ErrorAction SilentlyContinue | Select-Object -First 1).MainWindowTitle
  if ($title -like "*$name*") { ok "${name}: window title '$title'" } else { note "${name}: window title '$title'" }
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue
  Start-Sleep 3
  if (core-alive $dir) { bad "${name}: $core.exe survived the client (job object)" } else { ok "${name}: $core.exe ended with the client" }
  Remove-NetFirewallRule -DisplayName "talk-block-$line" -ErrorAction SilentlyContinue
}

# ---------- shared sign-in (only the asking side): a fake cabinet, test donors in Program Files as our programs are
$tgx = "$env:APPDATA\Cloud Talk\tdata\tgx"
$cabs = @{ cloud = "$R\cabinet.log"; vice = "$R\cabinet-vice.log" }; $ports = @{ cloud = 8081; vice = 8082 }
New-Item -ItemType Directory -Force C:\cab, C:\donor, C:\donorfake | Out-Null
"{`"xray`":[$outb],`"mtproto`":[]}" | Out-File C:\cab\talk-profile.json -Encoding ascii
$env:FAKE_CATALOG = 'C:\cab\catalog.json'   # appears in check-autopick
$env:FAKE_TELEGRAM = '1'   # the fake cabinets give a link to a bot, as the real ones do
foreach ($x in 'cloud','vice') {
  New-Item -ItemType File -Force $cabs[$x] | Out-Null
  $null = Start-Process python -ArgumentList "$PWD\..\..\..\android\ci\signin\fake_cabinet.py","$($ports[$x])",'C:\cab\talk-profile.json',$cabs[$x] -PassThru -WindowStyle Hidden
}
& C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:winexe /out:C:\donor\donor.exe "$PWD\donor.cs" | Out-String | Write-Host
if (-not (Test-Path C:\donor\donor.exe)) { bad 'sign-in: the test donor did not compile' }
function place-donor($key, $folder, $exe) {
  New-Item -ItemType Directory -Force $folder | Out-Null
  Copy-Item C:\donor\donor.exe "$folder\$exe" -Force
  $k = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$key"
  New-Item -Path $k -Force | Out-Null
  Set-ItemProperty -Path $k -Name InstallLocation -Value $folder
}
function start-donors($mode) {
  stop-donors
  Remove-Item C:\donor\*.log -ErrorAction SilentlyContinue
  Start-Process 'C:\Program Files\CI VPN\CloudVPN.exe' -ArgumentList 'cloudvpn','https://cabinet.zjd.uk','"CI VPN"','"CI Anna"',$mode,'C:\donor\cloudvpn.log'
  Start-Process 'C:\Program Files\CI Mail\CloudMail.exe' -ArgumentList 'mail','-','"CI Old"','"CI Anna"',$mode,'C:\donor\mail.log'
  Start-Process 'C:\Program Files\CI Wave\ViceWave.exe' -ArgumentList 'wave','https://vice.zjd.uk','"CI Wave"','"CI Vera"',$mode,'C:\donor\wave.log'
  # the pipe of the messenger is taken by a copy outside Program Files: not our program
  Start-Process 'C:\donorfake\CloudMessenger.exe' -ArgumentList 'messenger','https://cabinet.zjd.uk','"CI Fake"','"CI Mallory"',$mode,'C:\donor\messenger.log'
  Start-Sleep 2
}
function stop-donors { Stop-Process -Name CloudVPN, CloudMail, ViceWave, CloudMessenger -Force -ErrorAction SilentlyContinue; Start-Sleep 1 }
function cab-count($x, $re) { (Select-String -Path $cabs[$x] -Pattern $re -ErrorAction SilentlyContinue | Measure-Object).Count }
place-donor 'CloudVPN' 'C:\Program Files\CI VPN' 'CloudVPN.exe'
place-donor 'CloudMail' 'C:\Program Files\CI Mail' 'CloudMail.exe'
place-donor 'ViceWave' 'C:\Program Files\CI Wave' 'ViceWave.exe'
place-donor 'CloudMessenger' 'C:\Program Files\CI Messenger' 'CloudMessenger.exe'
Copy-Item C:\donor\donor.exe C:\donorfake\CloudMessenger.exe -Force

# Invoke-RestMethod gives a JSON array as one object: unrolled through a variable
function pending-codes($port) {
  $x = Invoke-RestMethod "http://127.0.0.1:$port/pending" -ErrorAction SilentlyContinue
  return @($x | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { "$_" })
}
# starts the client with the given TGX_CI_SIGNIN until $until is in its log; returns the log
$cabHost = '127.0.0.1'   # Qt never uses a proxy for this one; check-autopick takes the address of the network adapter
function run-signin($dir, $mode, $until, $seconds, $keep = $false, $service = 'cloud') {
  $cfg = "{`"api_id`":17349,`"api_hash`":`"344583e45741c457fe1862106095a5eb`",`"version`":`"$ver`",`"test_origin`":`"http://${cabHost}:8081`",`"test_origin_vice`":`"http://${cabHost}:8082`",`"bypass`":{`"mode`":`"auto`"}}"
  $cfg | Out-File "$dir\talk.json" -Encoding ascii
  if (-not $keep) { Remove-Item "$tgx\account*.json", "$tgx\profiles*.json", "$tgx\bypass.json", "$tgx\catalog.json", "$tgx\pick.json" -ErrorAction SilentlyContinue }
  $log = "$env:APPDATA\Cloud Talk\log.txt"
  Remove-Item $log -ErrorAction SilentlyContinue
  $before = @(pending-codes $ports[$service])   # codes of refused sign-ins stay there
  $env:TGX_CI_SIGNIN = $mode
  $env:TGX_CI_SERVICE = $service
  $null = start-talk "$dir\CloudTalk.exe"
  $env:TGX_CI_SIGNIN = ''
  $deadline = (Get-Date).AddSeconds($seconds); $t = ''; $approved = $false
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 2
    $t = Get-Content $log -Raw -ErrorAction SilentlyContinue
    if ($mode -eq 'code' -and -not $approved) {   # «confirmed in the cabinet»
      $pending = @(pending-codes $ports[$service] | Where-Object { $before -notcontains $_ })
      if ($pending.Count -gt 0) {
        Invoke-RestMethod "http://127.0.0.1:$($ports[$service])/api/cabinet/auth/device/approve" -Method Post -Headers @{ Authorization = 'Bearer donor' } -Body (@{ user_code = "$($pending[-1])" } | ConvertTo-Json) | Out-Null
        $approved = $true
      }
    }
    if ($t -match $until) { Start-Sleep 3; break }
  }
  $script:sshot++
  shot "signin-$($script:sshot)"
  $t = Get-Content $log -Raw -ErrorAction SilentlyContinue
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue
  Start-Sleep 2
  (($t -split "`n") | Select-String 'Tgx:') | Out-File "$R\signin-$($script:sshot).txt" -Encoding utf8
  return "$t"
}
$script:sshot = 0
# every way to sign in (the owner, 22.12.2026): the window with the five of them (screenshot), where each link leads
function check-ways($dir, $name, $service) {
  $t = run-signin $dir 'ways' 'sign-in: ways shown' 60 $false $service
  if ($t -match 'sign-in: ways shown 5') { ok "${name}: the window with 5 ways to sign in (signin-$($script:sshot).png)" } else { bad "${name}: the window with the ways to sign in" }
  $t = run-signin $dir 'way:telegram,google,discord,github,email' 'sign-in: opens \S+ via=email' 60 $false $service
  if ($t -match 'sign-in: opens https://t\.me/ci(\s|$)') { ok "${name}: Telegram — the link to the bot" } else { bad "${name}: Telegram — no link to the bot" }
  foreach ($via in 'google','discord','github','email') {
    if ($t -match "sign-in: opens http://\S+/device via=$via") { ok "${name}: $via — the page of the cabinet with this way" } else { bad "${name}: $via — the link" }
  }
  if ($t -split "`n" | Select-String 'Tgx:.*([0-9A-F]{4}-[0-9A-F]{4}|webauth_|[ar]-[0-9a-f]{16})') { bad "${name}: a code or a token in the log" } else { ok "${name}: no codes and no tokens in the log" }
}
function check-signin($dir, $line, $service) {
  $tag = if ($line -eq $service) { $line } else { "$line line, $service account" }
  $other = if ($service -eq 'vice') { 'cloud' } else { 'vice' }
  $first = if ($service -eq 'vice') { 'donor wave / CI Wave / CI Vera for vice' } else { 'donor cloudvpn / CI VPN / CI Anna for cloud' }
  $o0 = cab-count $other '.'
  New-NetFirewallRule -DisplayName "talk-block-signin" -Direction Outbound -Program "$dir\CloudTalk.exe" -RemoteAddress $tgNets -Action Block | Out-Null
  stop-donors
  $t = run-signin $dir 'code' 'telegram state 2 \(bypass\)' 120 $false $service
  if ($t -match 'sign-in: 0 program' -and $t -notmatch 'sign-in: donor') { ok "${tag}: no donors — nothing offered" } else { bad "${tag}: no donors" }
  if ($line -eq 'vice') {
    if ($t -match 'sign-in: code vice' -and $t -match 'sign-in: code cloud') { ok "${tag}: both accounts can be chosen" } else { bad "${tag}: no choice of account" }
  } elseif ($t -match 'sign-in: code vice') { bad "${tag}: the Vice account in the Cloud line" } else { ok "${tag}: the Cloud line has one account" }
  if ($t -match 'offer: sign in for the bypass') { ok "${tag}: Telegram blocked and no servers — the sign-in is offered" } else { bad "${tag}: no offer of the sign-in" }
  if ($t -match "sign-in: done \($service\)") { ok "${tag}: sign-in by the device code" } else { bad "${tag}: sign-in by the device code" }
  if ($t -match 'profiles from the account: 1 xray') { ok "${tag}: bypass servers of the account arrived" } else { bad "${tag}: no bypass servers" }
  if ($t -match 'telegram state 2 \(bypass\)') { ok "${tag}: Telegram connected through the account's bypass" } else { bad "${tag}: no connection through the account's bypass" }
  if ((cab-count $service 'refresh ok rotate=True') -ge 1) { ok "${tag}: session renewed with rotate" } else { bad "${tag}: no refresh with rotate" }
  $f = Get-Content "$tgx\account.json" -Raw -ErrorAction SilentlyContinue
  if ($f -match 'refresh_protected' -and $f -notmatch '"refresh":|r-[0-9a-f]{16}' -and $f -match "`"account`":\s*`"$service`"") { ok "${tag}: the saved session is protected (DPAPI) and marked with its account" } else { bad "${tag}: account.json" }
  start-donors 'deny'
  $done = cab-count $service 'poll: signed in'
  $t = run-signin $dir 'through' 'sign-in: not confirmed' 60 $false $service
  if ($t -match [regex]::Escape($first)) { ok "${tag}: offered: $first" } else { bad "${tag}: not offered: $first" }
  if ($t -match 'CI Mallory') { bad "${tag}: a copy outside Program Files accepted" } else { ok "${tag}: a copy outside Program Files — not offered" }
  if ($t -match 'not our program behind the pipe of messenger') { ok "${tag}: the log says why" } else { bad "${tag}: no line about the fake" }
  if ((Get-Content C:\donor\messenger.log -Raw) -match 'state|approve') { bad "${tag}: the fake received a request" } else { ok "${tag}: the fake received nothing" }
  if ($t -match 'donor wave[^\n]* for cloud|donor (cloudvpn|mail)[^\n]* for vice') { bad "${tag}: a program offered for the other account" } else { ok "${tag}: every program is offered only for its own account" }
  if ($line -eq 'cloud') {
    if ($t -match 'donor wave') { bad 'cloud: an account of vice.zjd.uk accepted' } else { ok 'cloud: an account of vice.zjd.uk — not offered' }
  }
  if ($t -match 'donor mail / CI Old / CI Anna for cloud') { ok "${tag}: a program older than the field answers for CloudVPN" } else { bad "${tag}: the older program is missing" }
  if ($t -match 'sign-in: not confirmed' -and $t -notmatch 'sign-in: done' -and (cab-count $service 'poll: signed in') -eq $done) { ok "${tag}: refusal — no session" } else { bad "${tag}: refusal" }
  $req = (Get-Content "C:\donor\$(if ($service -eq 'vice') { 'wave' } else { 'cloudvpn' }).log" -Raw)
  if ($req -match '"approve"' -and $req -notmatch '"pub"') { ok "${tag}: the request carries only the code and the service (no key is asked for)" } else { bad "${tag}: request: $req" }
  start-donors 'allow'
  $t = run-signin $dir 'through' 'profiles from the account' 60 $false $service
  if ($t -match 'confirmed by another program' -and $t -match "sign-in: done \($service\)") { ok "${tag}: signed in through the other program" } else { bad "${tag}: not signed in through the other program" }
  if ($t -split "`n" | Select-String 'Tgx:.*([0-9A-F]{4}-[0-9A-F]{4}|[ar]-[0-9a-f]{16})') { bad "${tag}: a code or a token in the log" } else { ok "${tag}: no codes and no tokens in the log" }
  if ((cab-count $other '.') -eq $o0) { ok "${tag}: the cabinet of the other account was not asked" } else { bad "${tag}: requests to the cabinet of the other account" }
  stop-donors
  Copy-Item "$tgx\account.json" "C:\cab\account-$service.json" -Force -ErrorAction SilentlyContinue
  Remove-Item "$tgx\account*.json", "$tgx\profiles*.json", "$tgx\bypass.json" -ErrorAction SilentlyContinue
  Remove-NetFirewallRule -DisplayName 'talk-block-signin' -ErrorAction SilentlyContinue
}

# ---------- the skins (tgx_skins.cpp; hooks TGX_CI_SKIN / TGX_CI_SKINS work with the public test key only)
$data = "$env:APPDATA\Cloud Talk"
$allSkins = 'vice-night','vice-day','vice-sunset','vice-ocean','vice-noir','vice-tropics','vice-xmas-night','vice-xmas-day','dark','ff7','xmas-night','xmas-day'
# starts the client with a hook until $until is in its log; returns the log, the client is closed unless $keep
function run-skin($dir, $one, $all, $until, $seconds, $shot = '', $keep = $false) {
  $talkcfg | Out-File "$dir\talk.json" -Encoding ascii
  Remove-Item "$data\log.txt" -ErrorAction SilentlyContinue
  $env:TGX_CI_SKIN = $one; $env:TGX_CI_SKINS = $all
  $script:skinProc = start-talk "$dir\CloudTalk.exe"
  $env:TGX_CI_SKIN = ''; $env:TGX_CI_SKINS = ''
  $deadline = (Get-Date).AddSeconds($seconds); $t = ''
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 1
    $t = Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue
    if ($t -match $until) { break }
  }
  Start-Sleep 2
  if ($shot) { shot $shot }
  $t = Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue
  if (-not $keep) { Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2 }
  (($t -split "`n") | Select-String 'Tgx: skin|Theme Error|Theme Warning') | Out-File "$R\skins-log.txt" -Append -Encoding utf8
  return "$t"
}
function check-skins($dir, $name) {
  if (Test-Path "$dir\skins.rcc") { ok "${name}: skins.rcc installed" } else { bad "${name}: no skins.rcc"; return }
  $out = "$R\skins"
  $t = run-skin $dir 'vice-ocean' $out 'skin: check done' 120
  foreach ($s in $allSkins) {
    $files = (Test-Path "$out\$s-start.png") -and (Test-Path "$out\$s-chat.png")
    if ($t -match "skin: chosen, own $s, night [01]" -and $t -match "skin: check $s ok" -and $files) { ok "${name}: skin $s — chosen, first screen and chat drawn" } else { bad "${name}: skin $s" }
  }
  if ($t -match 'skin: check list ok') { ok "${name}: the list «Оформление» drawn" } else { bad "${name}: the list" }
  if ($t -match 'Theme (Error|Warning)|NOT applied|skin: no ') { bad "${name}: errors of themes in the log" } else { ok "${name}: no errors of themes in the log" }
  $t = run-skin $dir '' '' 'skin: start' 60 "$($name -replace ' ', '')-restart-dark"
  if ($t -match 'skin: start, own vice-ocean, night 1') { ok "${name}: the dark skin is there after a restart" } else { bad "${name}: after a restart: $(($t -split "`n") | Select-String 'skin: start')" }
  $t = run-skin $dir 'vice-tropics' '' 'skin: chosen' 60
  $t = run-skin $dir '' '' 'skin: start' 60 "$($name -replace ' ', '')-restart-light"
  if ($t -match 'skin: start, own vice-tropics, night 0') { ok "${name}: the light skin is there after a restart" } else { bad "${name}: after a restart: $(($t -split "`n") | Select-String 'skin: start')" }
}

# ---------- the published 0.1.3 with its New Year theme → this version over it: the New Year skin of the same half of the day
function check-migration($old, $setup, $dir) {
  Start-Process $old -ArgumentList '/S' -Wait
  $was = (Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\CloudTalk' -ErrorAction SilentlyContinue).DisplayVersion
  note "migration: installed $was"
  $talkcfg | Out-File "$dir\talk.json" -Encoding ascii
  $p = start-talk "$dir\CloudTalk.exe"; Start-Sleep 12
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
  if (Test-Path "$tgx\bypass.json") { ok "migration: $was has made its data folder" } else { bad "migration: no data of $was" }
  '{"xmas":true}' | Out-File "$tgx\theme.json" -Encoding ascii
  $p = start-talk "$dir\CloudTalk.exe"; Start-Sleep 8; shot "migration-before-$was"
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
  Start-Process $setup -ArgumentList '/S' -Wait
  $now = (Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\CloudTalk' -ErrorAction SilentlyContinue).DisplayVersion
  if ($now -eq $ver -and $was -ne $ver) { ok "migration: $was → $now over it" } else { bad "migration: version '$was' → '$now', want $ver" }
  $t = run-skin $dir '' '' 'skin: start' 60 'migration-after'
  if ($t -match 'skin: New Year theme of an earlier version, own xmas-(day|night)') { ok "migration: the New Year theme became the skin xmas-$($Matches[1])" } else { bad 'migration: the New Year theme is lost' }
  $t = run-skin $dir '' '' 'skin: start' 60
  if ($t -match 'skin: start, own xmas-(day|night)' -and $t -notmatch 'earlier version') { ok 'migration: once, the skin stays after a restart' } else { bad 'migration: the second start' }
}

# a new install of the Vice line starts in «Vice ночь»; «Night mode» of the menu goes to its pair «Vice день»
function check-fresh-vice($dir) {
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 1
  Rename-Item $data "$data (saved)"
  New-Item -ItemType Directory -Force $data | Out-Null
  $t = run-skin $dir '' '' 'skin: start' 60 'vice-fresh'
  if ($t -match 'skin: start, own vice-night, night 1') { ok 'Vice: a new install starts in «Vice ночь»' } else { bad "Vice: a new install: $(($t -split "`n") | Select-String 'Tgx: skin')" }
  $t = run-skin $dir 'toggle' '' 'skin: toggled' 60 'vice-fresh-toggled'
  if ($t -match 'skin: toggled, own vice-day, night 0') { ok 'Vice: «Night mode» goes from «Vice ночь» to «Vice день»' } else { bad "Vice: «Night mode»: $(($t -split "`n") | Select-String 'Tgx: skin')" }
  Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path $data) { bad 'Vice: the data folder of the new install is still in use' } else { Rename-Item "$data (saved)" $data }
}

# ---------- both icon sets are installed; a New Year skin → the person's own shortcut to the exe takes the holiday .ico,
# another skin → the usual one (window and taskbar: screenshots)
function check-xmas($dir, $key, $name) {
  foreach ($k in 'cloud','cloud-xmas','vice','vice-xmas') { if (Test-Path "$dir\icons\$k.ico") { ok "${name}: icons\$k.ico installed" } else { bad "${name}: no icons\$k.ico" } }
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 1
  $lnk = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\CI Talk.lnk"
  $ws = New-Object -ComObject WScript.Shell
  $s = $ws.CreateShortcut($lnk); $s.TargetPath = "$dir\CloudTalk.exe"; $s.Save()
  New-Item -ItemType Directory -Force $tgx | Out-Null
  foreach ($step in @(@{ skin = 'xmas-night'; want = "$key-xmas" }, @{ skin = 'vice-noir'; want = $key })) {
    $t = run-skin $dir $step.skin '' "skin: chosen, own $($step.skin)" 60 '' $true
    Start-Sleep 5   # the shortcuts are written by a thread of their own
    shot "$($name -replace ' ', '')-theme-$($step.want)"
    Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
    $icon = $ws.CreateShortcut($lnk).IconLocation
    if ($icon -eq "$dir\icons\$($step.want).ico,0") { ok "${name}: the person's shortcut has the $($step.want) icon" } else { bad "${name}: shortcut icon '$icon', want $($step.want)" }
    $j = Get-Content "$tgx\theme.json" -Raw
    if ($j -match "`"shortcuts`":`"$($step.want)`"") { ok "${name}: theme.json remembers $($step.want)" } else { bad "${name}: theme.json $j" }
  }
  Remove-Item $lnk -ErrorAction SilentlyContinue
}

# ---------- next to our messenger (0.1.3, TALK-IN-ME.md): its request %APPDATA%\Cloud Talk\me-open.json — Talk puts its
# window on the messenger's rectangle ({op:open, rect:[x,y,w,h]}) and hides it ({op:hide}); fresh requests only (≤ 15 s)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class MeWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
}
"@
function me-request($body) {
  $ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  "{`"v`":1,$body,`"ts`":$ts}" | Out-File "$env:APPDATA\Cloud Talk\me-open.json.tmp" -Encoding ascii
  Move-Item "$env:APPDATA\Cloud Talk\me-open.json.tmp" "$env:APPDATA\Cloud Talk\me-open.json" -Force
}
function check-me($dir, $name) {
  New-Item -ItemType Directory -Force "$env:APPDATA\Cloud Talk" | Out-Null
  $p = start-talk "$dir\CloudTalk.exe"
  $h = [IntPtr]::Zero
  for ($i = 0; $i -lt 60 -and $h -eq [IntPtr]::Zero; $i++) { Start-Sleep 1; $p.Refresh(); $h = $p.MainWindowHandle }
  if ($h -eq [IntPtr]::Zero) { bad "${name} me: no main window"; Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; return }
  Start-Sleep 3
  me-request '"op":"open","rect":[160,110,880,620],"line":"vice","cv_theme":"vice-night","cv_season":"none","cv_skin":"vice-noir"'
  Start-Sleep 4
  $wr = New-Object MeWin+RECT   # имена переменных в PowerShell без учёта регистра: прежнее имя затирало папку итогов (shot)
  [void][MeWin]::GetWindowRect($h, [ref]$wr)
  $w = $wr.Right - $wr.Left; $hh = $wr.Bottom - $wr.Top
  note "${name} me: window [$($wr.Left),$($wr.Top),$w,$hh] after the request [160,110,880,620]"
  if ([math]::Abs($wr.Left - 160) -le 40 -and [math]::Abs($wr.Top - 110) -le 60 -and [math]::Abs($w - 880) -le 60 -and [math]::Abs($hh - 620) -le 80) {
    ok "${name} me: the window took the messenger's place"
  } else { bad "${name} me: the window is not on the messenger's place" }
  shot "me-open-$name"
  me-request '"op":"hide"'
  Start-Sleep 3
  $t = Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue
  if ($t -match 'skin: host vice-noir') { ok "${name} me: the messenger's skin is on" } else { bad "${name} me: the messenger's skin" }
  $own = if ($t -match 'skin: start, own ([a-z0-9-]+)') { $Matches[1] } else { '?' }
  if ($t -match "skin: own again, own $own" -and $own -ne 'vice-noir') { ok "${name} me: the own theme ($own) is back after the messenger, not replaced" } else { bad "${name} me: the own theme after the messenger ($own)" }
  if (-not [MeWin]::IsWindowVisible($h)) { ok "${name} me: «hide» hid the window" } else { bad "${name} me: the window stayed after «hide»" }
  (("$t" -split "`n") | Select-String 'Tgx:') | Out-File "$R\me-$name.txt" -Encoding utf8
  if ((Get-Process -Id $p.Id -ErrorAction SilentlyContinue)) { ok "${name} me: Talk keeps running in the tray" } else { bad "${name} me: Talk exited on «hide»" }
  if (Test-Path "$env:APPDATA\Cloud Talk\me.json") { note "${name} me: me.json = $(Get-Content "$env:APPDATA\Cloud Talk\me.json" -Raw)" } else { note "${name} me: no me.json yet (written when the unread number changes)" }
  Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  Remove-Item "$env:APPDATA\Cloud Talk\me-open.json" -ErrorAction SilentlyContinue
  Start-Sleep 2
}

function wait-log($re, $seconds) {
  $d = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $d) { Start-Sleep 1; if ("$(Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue)" -match $re) { return $true } }
  return $false
}
# With the bypass on: our VPN is noticed (an older client of ours is known by the name of its adapter, so the adapter of the
# runner gets this name for a while), and the direct path is asked directly, not through the bypass itself
function check-around($dir) {
  Remove-Item "$data\log.txt" -ErrorAction SilentlyContinue
  Remove-Item "$tgx\catalog.json" -ErrorAction SilentlyContinue   # lost: it must come again by itself
  $env:TGX_CI_PROBE = '15000'; $null = start-talk "$dir\CloudTalk.exe"; $env:TGX_CI_PROBE = ''
  if (-not (wait-log 'telegram state 2 \(bypass\)' 90)) { bad 'bypass: no connection before the checks of our VPN and the direct path' }
  if (wait-log 'catalogue: saved' 20) { ok 'auto-pick: a lost catalogue is downloaded again at the start' } else { bad 'auto-pick: a lost catalogue is not downloaded at the start' }
  Start-Sleep 32   # two probes, Telegram is blocked
  if (wait-log 'direct path answers again' 1) { bad 'bypass: the direct path «answers» while Telegram is blocked' } else { ok 'bypass: Telegram is blocked — the bypass stays on' }
  $was = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric })[0].InterfaceAlias
  $named = $false
  try {
    Rename-NetAdapter -Name $was -NewName 'Vice VPN' -ErrorAction Stop; $named = $true
    if ((wait-log 'our vpn: on' 25) -and (wait-log 'disable: our VPN is on' 5)) { ok 'our VPN: turned on over the working bypass — the bypass is off' } else { bad 'our VPN: not noticed while the bypass is on' }
  } catch { bad "our VPN: not checked, the adapter «${was}» was not renamed: $_" } finally { Rename-NetAdapter -Name 'Vice VPN' -NewName $was -ErrorAction SilentlyContinue }
  if (-not $named) { } elseif (wait-log 'our vpn: off[\s\S]*enable: our VPN is off[\s\S]*auto-pick up on' 40) { ok 'our VPN: turned off — the bypass is back' } else { bad 'our VPN: turned off, the bypass is not back' }
  Remove-NetFirewallRule -DisplayName 'talk-block-autopick' -ErrorAction SilentlyContinue
  if (wait-log 'disable: auto: direct path answers again' 60) { ok 'bypass: Telegram is open again — the bypass is off' } else { bad 'bypass: Telegram is open again, the bypass stays' }
  (("$(Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue)" -split "`n") | Select-String 'Tgx:') | Out-File "$R\around-$(Split-Path $dir -Leaf).txt" -Encoding utf8
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
}

# The server auto-pick: the catalogue of the account, a server is picked, a dead one is replaced by itself, nothing stays
# after the sign-out. helper\test\mkcatalog.exe and test keys in talknet.exe — the private CI only.
function check-autopick($dir, $service) {
  $mk = "$PSScriptRoot\..\..\..\helper\test\mkcatalog.exe"
  if ((core-of $dir) -ne 'talknet' -or -not (Test-Path $mk)) { note 'auto-pick: no helper in this installer — not checked'; return }
  $srv = @{}
  foreach ($x in @('CI Berlin', 7451), @('CI Oslo', 7452)) {
    (Get-Content C:\xrsrv\server.json -Raw).Replace('"port":7443', "`"port`":$($x[1])").Replace('access.log', "access-$($x[1]).log") | Out-File "C:\xrsrv\server-$($x[1]).json" -Encoding ascii
    $srv[$x[0]] = Start-Process C:\xrsrv\xray.exe -ArgumentList 'run','-c',"C:\xrsrv\server-$($x[1]).json" -WindowStyle Hidden -PassThru
  }
  # the cabinet at an address the proxy of the application matters for: the requests must not depend on a bypass that is not there
  $lan = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
    ForEach-Object { Get-NetIPAddress -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue })[0].IPAddress
  if ($lan) { $script:cabHost = $lan } else { bad 'auto-pick: no address of the network adapter' }
  # one of the servers is given by its name, as most of the real ones
  $hosts = "$env:windir\System32\drivers\etc\hosts"
  if (-not (Select-String -Path $hosts -Pattern 'ci-oslo.test' -Quiet)) { Add-Content $hosts "`r`n127.0.0.1 ci-oslo.test" }
  $link = { param($p, $at = '127.0.0.1') "vless://$uuid@${at}:${p}?type=tcp&encryption=none&security=reality&flow=xtls-rprx-vision&sni=www.microsoft.com&fp=chrome&pbk=$pub&sid=$sid#x" }
  $items = @(@{ id = 's1'; n = 'CI Berlin'; u = (& $link 7451); cc = 'DE' }, @{ id = 's2'; n = 'CI Oslo'; u = (& $link 7452 'ci-oslo.test'); cc = 'NO' },
    @{ id = 's3'; n = 'CI Dead'; u = (& $link 7459); cc = 'NL' }, @{ id = 's4'; n = 'CI Moscow'; u = (& $link 7451); cc = 'RU' })
  [IO.File]::WriteAllText('C:\cab\items.json', ($items | ConvertTo-Json -Depth 4))
  cmd /c "`"$mk`" < C:\cab\items.json > C:\cab\catalog.json"
  # Telegram is blocked for the client: with a direct connection the bypass is not needed and nothing is picked
  New-NetFirewallRule -DisplayName 'talk-block-autopick' -Direction Outbound -Program "$dir\CloudTalk.exe" -RemoteAddress $tgNets -Action Block | Out-Null
  $t = run-signin $dir 'code' 'auto-pick: ready, auto' 150 $false $service
  if ($t -match 'catalogue: saved' -and (cab-count $service "companion-sub ok brand=$service") -ge 1) { ok 'auto-pick: the catalogue is downloaded after the sign-in' } else { bad 'auto-pick: no catalogue' }
  if ($t -match 'auto-pick: ready, auto (CI Berlin|CI Oslo)') { ok "auto-pick: picked $($Matches[1])" } else { bad 'auto-pick: nothing was picked' }
  # the next start: the remembered server, then it dies
  $log = "$env:APPDATA\Cloud Talk\log.txt"; Remove-Item $log -ErrorAction SilentlyContinue
  $null = start-talk "$dir\CloudTalk.exe"
  $first = ''; $second = ''; $deadline = (Get-Date).AddSeconds(240)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 2
    $t = "$(Get-Content $log -Raw -ErrorAction SilentlyContinue)"
    $all = @([regex]::Matches($t, 'auto-pick: ready, auto (CI \w+)') | ForEach-Object { $_.Groups[1].Value })
    if (-not $first -and $all.Count -gt 0 -and $t -match 'telegram state 2 \(bypass\)') {
      $first = $all[-1]; Start-Sleep 12; Stop-Process -Id $srv[$first].Id -Force -ErrorAction SilentlyContinue
    } elseif ($first -and $all[-1] -ne $first) { $second = $all[-1]; break }
  }
  if ($first) { ok "auto-pick: after a restart — $first, Telegram connected" } else { bad 'auto-pick: no connection after a restart' }
  if ($second) { ok "auto-pick: the dead server was replaced by itself: $second" } else { bad 'auto-pick: the dead server was not replaced' }
  Start-Sleep 10; shot "autopick-$service"
  $t = "$(Get-Content $log -Raw -ErrorAction SilentlyContinue)"
  $st = @([regex]::Matches($t, 'telegram state (-?\d+)') | ForEach-Object { $_.Groups[1].Value })
  if ($st[-1] -eq '2') { ok 'auto-pick: Telegram is connected again' } else { bad "auto-pick: Telegram state $($st[-1]) after the change" }
  (($t -split "`n") | Select-String 'Tgx:') | Out-File "$R\autopick-$service.txt" -Encoding utf8
  if ($t -match 'profiles from the account: 1 xray') { ok 'auto-pick: after a restart the account is asked although the bypass is not up yet' } else { bad 'auto-pick: after a restart the account did not answer' }
  # the start with the local proxy of the last run still in the settings: 0.1.9 before the fix hung here for 2 minutes
  $e = [regex]::Match($t, '\[([\d. :]+)\] Tgx: enable: start'); $u = [regex]::Match($t, '\[([\d. :]+)\] Tgx: auto-pick up on')
  if ($e.Success -and $u.Success) {
    $f = 'yyyy.MM.dd HH:mm:ss'; $s = ([datetime]::ParseExact($u.Groups[1].Value, $f, $null) - [datetime]::ParseExact($e.Groups[1].Value, $f, $null)).TotalSeconds
    if ($s -le 5 -and $t -notmatch 'the port \d+ is taken') { ok "auto-pick: after a restart the helper is up in $s s, the port is the same" } else { bad "auto-pick: after a restart the helper is up in $s s, another port: $($t -match 'the port \d+ is taken')" }
  } else { bad "auto-pick: no start with the remembered bypass (enable: $($e.Success), up: $($u.Success))" }
  if ($t -match 'vless://|cvx1:|127\.0\.0\.1:745') { bad 'auto-pick: a link or an address in the log' } else { ok 'auto-pick: no links and no addresses in the log' }
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
  check-around $dir
  $null = run-signin $dir 'logout' 'account: signed out' 40 $true
  Remove-NetFirewallRule -DisplayName 'talk-block-autopick' -ErrorAction SilentlyContinue
  $left = @('account.json','profiles.json','catalog.json','pick.json' | Where-Object { Test-Path "$tgx\$_" })
  if ($left.Count -eq 0) { ok 'auto-pick: nothing stays after the sign-out' } else { bad "auto-pick: left after the sign-out: $left" }
  $srv.Values | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
  $script:cabHost = '127.0.0.1'
  Remove-Item C:\cab\catalog.json -ErrorAction SilentlyContinue
}

# ---------- in-app update. The list and the installer come from a web server on the runner; the entry is signed by the check's own
# TEST key (dlsign_test.py), which only CI builds accept, through talk.json «test_dlsign_key». live-entry.json — the entries of the
# published version with OUR signature, as they are in the public list.
$sign = "$PSScriptRoot\dlsign_test.py"
$testpub = "$(& python $sign pub)".Trim()
New-Item -ItemType Directory -Force C:\updsrv | Out-Null
$web = Start-Process python -ArgumentList '-m','http.server','8080','--bind','127.0.0.1' -WorkingDirectory C:\updsrv -PassThru -WindowStyle Hidden
function put-list($product, $version, $flavor, $file, $sha, $size, $dsig) {
  $f = @{ label = 'Windows'; flavor = $flavor; name = $file; sha256 = $sha; size = $size; server = "http://127.0.0.1:8080/$file" }
  if ($dsig) { $f.dsig = $dsig }
  @{ products = @{ $product = @{ title = 'CI'; version = $version; notes = 'CI'; files = @($f) } } } | ConvertTo-Json -Depth 8 | Out-File C:\updsrv\downloads.json -Encoding ascii
}
# starts the client as version $mine with the list above until $until is in its log; the client is left running
function run-update($dir, $cfg, $mine, $until, $seconds) {
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
  $c = $cfg | ConvertFrom-Json
  $c.version = $mine
  $c | Add-Member -NotePropertyName downloads -NotePropertyValue 'http://127.0.0.1:8080/downloads.json' -Force
  $c | Add-Member -NotePropertyName test_dlsign_key -NotePropertyValue $testpub -Force
  ($c | ConvertTo-Json -Depth 20 -Compress) | Out-File "$dir\talk.json" -Encoding ascii
  Remove-Item "$data\log.txt" -ErrorAction SilentlyContinue
  Remove-Item "$tgx\update" -Recurse -Force -ErrorAction SilentlyContinue
  $env:TGX_CI_AUTO_UPDATE = '1'
  $script:updProc = start-talk "$dir\CloudTalk.exe"
  $env:TGX_CI_AUTO_UPDATE = ''
  $deadline = (Get-Date).AddSeconds($seconds); $t = ''
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 2
    $t = Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue
    if ($t -match $until) { break }
  }
  Start-Sleep 4
  $t = Get-Content "$data\log.txt" -Raw -ErrorAction SilentlyContinue
  (@("== $($script:updWhat)") + (($t -split "`n") | Select-String 'Tgx: update')) | Out-File "$R\update-log.txt" -Append -Encoding utf8
  return "$t"
}
function refused($name, $t) {
  $files = @(Get-ChildItem "$tgx\update" -ErrorAction SilentlyContinue)
  if ($t -match 'is not signed in the download list, skipped' -and $t -notmatch 'update downloaded|update installer started|sha256 mismatch' -and $files.Count -eq 0) { ok "${name}: not offered, nothing downloaded — $($script:updWhat)" }
  else { bad "${name}: NOT refused — $($script:updWhat): $(($t -split "`n") | Select-String 'Tgx: update')" }
}
# the installer started by the client: the version in the system, the program is open again by itself
function check-updated($name, $t, $was) {
  if ($t -match "update check: mine $([regex]::Escape($was)), latest $([regex]::Escape($ver))") { ok "${name}: $was sees $ver" } else { bad "${name}: no update check in the log of $was" }
  if ($t -match 'update installer started') { ok "${name}: signed entry — downloaded inside the client, sha256 checked, installer started" } else { bad "${name}: the installer was not started: $(($t -split "`n") | Select-String 'Tgx: update')" }
  $deadline = (Get-Date).AddSeconds(90); $again = $false
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 3
    if (Get-Process CloudTalk -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $script:updProc.Id }) { $again = $true; break }
  }
  $dv = (Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\CloudTalk' -ErrorAction SilentlyContinue).DisplayVersion
  if ($dv -eq $ver) { ok "${name}: version in the system: $dv" } else { bad "${name}: version in the system: $dv" }
  if ($again) { ok "${name}: the program opened again by itself" } else { bad "${name}: the program did not open again" }
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 3
}
function check-update($dir, $name, $product, $other, $setup, $setupPath, $relcfg) {
  Copy-Item $setupPath "C:\updsrv\$setup" -Force
  $sha = (Get-FileHash "C:\updsrv\$setup" -Algorithm SHA256).Hash.ToLower()
  $size = (Get-Item "C:\updsrv\$setup").Length
  $good = "$(& python $sign sign $product $ver $product $setup $sha $size)".Trim()
  if ($good.Length -ne 88) { bad "${name}: the test signature was not made: '$good'"; return }
  $wait = 'is not signed in the download list, skipped|update downloaded|update installer started'
  foreach ($c in @(
      @{ what = 'no signature at all'; sig = '' },
      @{ what = 'a signature over another size'; sig = "$(& python $sign sign $product $ver $product $setup $sha ($size + 1))".Trim() },
      @{ what = 'a right signature by a key that is not ours'; sig = "$(& python $sign foreign $product $ver $product $setup $sha $size)".Trim() },
      @{ what = "the signature of the other program ($other)"; sig = "$(& python $sign sign $other $ver $other $setup $sha $size)".Trim() })) {
    $script:updWhat = $c.what
    put-list $product $ver $product $setup $sha $size $c.sig
    refused $name (run-update $dir $talkcfg '0.0.9' $wait 90)
  }
  # the build as people have it (talk.json of the installer: our api key) knows only our key, whatever talk.json says
  if ($relcfg -match '"api_id":\d+' -and $relcfg -notmatch '"api_id":17349\b') {
    $script:updWhat = "a published build, the entry signed by the check's test key"
    put-list $product $ver $product $setup $sha $size $good
    refused $name (run-update $dir $relcfg '0.0.9' $wait 90)
    # our own signature of the published entry is accepted; the file behind the link is a different one → sha256 mismatch, not run
    $live = (Get-Content "$PSScriptRoot\live-entry.json" -Raw | ConvertFrom-Json).$product
    $script:updWhat = "a published build, OUR signature of $($live.version), another file behind the link"
    'not an installer' | Out-File "C:\updsrv\$($live.file.name)" -Encoding ascii
    put-list $product $live.version $live.file.flavor $live.file.name $live.file.sha256 $live.file.size $live.file.dsig
    $t = run-update $dir $relcfg '0.0.9' 'skipped|update sha256 mismatch|update downloaded' 90
    if ($t -match 'update sha256 mismatch' -and $t -notmatch 'skipped|update downloaded|update installer started') { ok "${name}: our signature of $($live.version) is accepted; a swapped file is not run" } else { bad "${name}: our signature / swapped file: $(($t -split "`n") | Select-String 'Tgx: update')" }
    Remove-Item "C:\updsrv\$($live.file.name)" -ErrorAction SilentlyContinue
  } else { bad "${name}: talk.json of the installer has no api key of its own" }
  $script:updWhat = 'a valid signature'
  put-list $product $ver $product $setup $sha $size $good
  check-updated $name (run-update $dir $talkcfg '0.0.9' 'update installer started|skipped|sha256 mismatch' 240) '0.0.9'
}
# the published previous version updates itself to this one: the chosen skin and the account stay
function account-state {
  $f = Get-Content "$tgx\account.json" -Raw -ErrorAction SilentlyContinue
  if (-not $f) { return 'signed out (no account.json)' }
  return "signed in (account.json, protected: $($f -match 'refresh_protected'))"
}
function check-over($prev, $dir, $name, $product, $setup, $setupPath, $closed = $true) {
  Stop-Process -Name CloudTalk -Force -ErrorAction SilentlyContinue; Start-Sleep 2
  Start-Process "$dir\uninstall.exe" -ArgumentList '/S' -Wait
  $deadline = (Get-Date).AddSeconds(40)
  while ((Test-Path "$dir\CloudTalk.exe") -and (Get-Date) -lt $deadline) { Start-Sleep 2 }
  Start-Sleep 3
  Start-Process $prev -ArgumentList '/S' -Wait
  $was = (Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\CloudTalk' -ErrorAction SilentlyContinue).DisplayVersion
  if ($was -and $was -ne $ver -and (Test-Path "$dir\CloudTalk.exe")) { ok "${name}: the published $was installed" } else { bad "${name}: the previous version: '$was'"; return }
  $h0 = (Get-FileHash "$dir\CloudTalk.exe").Hash
  $t = run-skin $dir 'vice-ocean' '' 'skin: chosen, own vice-ocean' 60
  Remove-Item "$tgx\account*.json", "$tgx\profiles*.json" -ErrorAction SilentlyContinue
  $tok = (Invoke-RestMethod http://127.0.0.1:8081/issue -Method Post -Body '{}').refresh_token
  "{`"refresh`":`"$tok`",`"name`":`"CI Anna`"}" | Out-File "$tgx\account.json" -Encoding ascii
  $t = run-signin $dir 'list' 'profiles from the account|profiles:' 40 $true
  if ($t -match 'profiles from the account: 1 xray') { ok "${name}: $was is signed in" } else { bad "${name}: $was is not signed in" }
  # The session of the check is known only to the fake cabinet; the real one answers 401, and that is a sign-out (an outage is not).
  # The names of the real cabinets lead nowhere on this computer for the time of the check: a rule of the firewall for the program is not
  # enough, with the bypass on its requests leave through xray. $closed = $false — the control: the same with the real cabinet in reach.
  $hosts = "$env:SystemRoot\System32\drivers\etc\hosts"; $hosts0 = Get-Content $hosts -Raw
  if ($closed) { "`r`n127.0.0.1 cabinet.zjd.uk`r`n127.0.0.1 cabinet.0nn.us`r`n127.0.0.1 vice.zjd.uk`r`n" | Out-File $hosts -Append -Encoding ascii }
  ipconfig /flushdns | Out-Null
  note "${name}: the account in ${was}: $(account-state)"
  $sha = (Get-FileHash $setupPath -Algorithm SHA256).Hash.ToLower(); $size = (Get-Item $setupPath).Length
  Copy-Item $setupPath "C:\updsrv\$setup" -Force
  $script:updWhat = "$name $was → $ver"
  put-list $product $ver $product $setup $sha $size "$(& python $sign sign $product $ver $product $setup $sha $size)".Trim()
  check-updated $name (run-update $dir $talkcfg $was 'update installer started|sha256 mismatch' 240) $was
  if ((Get-FileHash "$dir\CloudTalk.exe").Hash -ne $h0) { ok "${name}: the program file is the new one" } else { bad "${name}: the program file is still that of $was" }
  Copy-Item "$data\log.txt" "$R\over-$($name -replace ' ', '')-$(if ($closed) { 'closed' } else { 'control' }).txt" -ErrorAction SilentlyContinue
  note "${name}: the account after the update, the program opened by the installer: $(account-state)"
  if (-not $closed) { Set-Content $hosts $hosts0 -NoNewline -Encoding ascii; return }
  $t = run-skin $dir '' '' 'skin: start' 60 "$($name -replace ' ', '')-over-$was"
  if ($t -match 'skin: start, own vice-ocean') { ok "${name}: $was → $ver, the chosen skin stays" } else { bad "${name}: the skin after ${was}: $(($t -split "`n") | Select-String 'skin: start')" }
  $t = run-signin $dir 'list' 'profiles from the account|profiles:' 40 $true
  Set-Content $hosts $hosts0 -NoNewline -Encoding ascii; ipconfig /flushdns | Out-Null
  if ($t -match 'profiles from the account: 1 xray') { ok "${name}: $was → $ver, the account stays signed in" } else { bad "${name}: the account after $was" }
}

# ---------- Cloud
# only «over the previous version» (talk-win-over.yml, a few minutes): both lines, and the control with the real cabinet in reach
if ($env:TALK_CHECK -eq 'over') {
  if ((fetch 'setup-url.txt' 'setup-sha.txt' "$env:TEMP\CloudTalk-Setup.exe") -and (fetch 'vice-url.txt' 'vice-sha.txt' "$env:TEMP\ViceTalk-Setup.exe")) {
    $prev = (Get-Content 'prev-url.txt' -First 1).Trim(); $vprev = (Get-Content 'vice-prev-url.txt' -First 1).Trim()
    Start-Process "$env:TEMP\CloudTalk-Setup.exe" -ArgumentList '/S' -Wait
    check-over $prev 'C:\Program Files\Cloud Talk' 'Cloud Talk' 'talk-win' "CloudTalk-Setup-$ver.exe" "$env:TEMP\CloudTalk-Setup.exe" $false
    check-over $prev 'C:\Program Files\Cloud Talk' 'Cloud Talk' 'talk-win' "CloudTalk-Setup-$ver.exe" "$env:TEMP\CloudTalk-Setup.exe"
    Start-Process "$env:TEMP\ViceTalk-Setup.exe" -ArgumentList '/S' -Wait
    check-over $vprev 'C:\Program Files\Vice Talk' 'Vice Talk' 'vice-talk-win' "ViceTalk-Setup-$ver.exe" "$env:TEMP\ViceTalk-Setup.exe"
  }
  "FAILS=$script:fails" | Tee-Object -FilePath $SUM -Append
  exit ([int]($script:fails -gt 0))
}
if (fetch 'setup-url.txt' 'setup-sha.txt' "$env:TEMP\CloudTalk-Setup.exe") {
  $dir = 'C:\Program Files\Cloud Talk'
  if (Test-Path 'old-url.txt') { check-migration (Get-Content 'old-url.txt' -First 1).Trim() "$env:TEMP\CloudTalk-Setup.exe" $dir } else { bad 'migration: no published installer to update from' }
  Start-Process "$env:TEMP\CloudTalk-Setup.exe" -ArgumentList '/S' -Wait
  foreach ($f in 'CloudTalk.exe',"$(core-of $dir).exe",'talk.json','brand.json','skins.rcc','uninstall.exe') { if (Test-Path "$dir\$f") { ok "Cloud: $f installed" } else { bad "Cloud: no $f" } }
  $relcfg = Get-Content "$dir\talk.json" -Raw   # the one people get
  if ((Get-Content "$dir\brand.json" -Raw) -match '"brand":"cloud"') { ok 'Cloud: brand.json cloud' } else { bad "Cloud: brand.json $(Get-Content "$dir\brand.json" -Raw)" }
  if (Test-Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Cloud Talk.lnk") { ok 'Cloud: Start menu shortcut' } else { note 'Cloud: no Start menu shortcut in ProgramData' }
  run-line $dir 'cloud' 'Cloud Talk'
  check-skins $dir 'Cloud Talk'
  check-me $dir 'Cloud Talk'
  check-ways $dir 'Cloud Talk' 'cloud'
  check-signin $dir 'cloud' 'cloud'
  check-autopick $dir 'cloud'
  check-xmas $dir 'cloud' 'Cloud Talk'
}
# ---------- in-app update: only with a valid signature (dsig) of the entry of the download list
if ($dir -and (Test-Path "$dir\CloudTalk.exe")) {
  check-update $dir 'Cloud Talk' 'talk-win' 'vice-talk-win' "CloudTalk-Setup-$ver.exe" "$env:TEMP\CloudTalk-Setup.exe" $relcfg
  if (Test-Path 'prev-url.txt') { check-over (Get-Content 'prev-url.txt' -First 1).Trim() $dir 'Cloud Talk' 'talk-win' "CloudTalk-Setup-$ver.exe" "$env:TEMP\CloudTalk-Setup.exe" } else { bad 'Cloud Talk: no published installer for «over the previous version»' }
}
$n = (Select-String -Path C:\xrsrv\access.log -Pattern '(149\.154\.|91\.108\.)[0-9.]+:(443|80|5222)' -ErrorAction SilentlyContinue | Measure-Object).Count
if ($n -gt 0) { ok "test server: $n connections to Telegram data centers went through it" } else { bad 'test server: no Telegram connections in its log' }

# ---------- Vice over Cloud
if ((Test-Path 'vice-url.txt') -and (fetch 'vice-url.txt' 'vice-sha.txt' "$env:TEMP\ViceTalk-Setup.exe")) {
  Start-Process "$env:TEMP\ViceTalk-Setup.exe" -ArgumentList '/S' -Wait
  $vdir = 'C:\Program Files\Vice Talk'
  $vrelcfg = Get-Content "$vdir\talk.json" -Raw
  if (Test-Path "$vdir\CloudTalk.exe") { ok 'Vice: installed into its own folder' } else { bad 'Vice: not in C:\Program Files\Vice Talk' }
  if (-not (Test-Path 'C:\Program Files\Cloud Talk\CloudTalk.exe')) { ok 'Vice: Cloud line removed' } else { bad 'Vice: Cloud line still installed' }
  if ((Get-Content "$vdir\brand.json" -Raw) -match '"brand":"vice"') { ok 'Vice: brand.json vice' } else { bad 'Vice: brand.json' }
  run-line $vdir 'vice' 'Vice Talk'
  $t = run-skin $vdir '' '' 'skin: start' 60
  if ($t -match 'skin: start, own (?!telegram)[a-z0-9-]+') { ok "Vice: the skin chosen in the Cloud line stays ($(($t -split "`n") | Select-String 'skin: start'))" } else { bad 'Vice: the skin of the Cloud line is lost' }
  check-skins $vdir 'Vice Talk'
  check-me $vdir 'Vice Talk'
  check-fresh-vice $vdir
  # who was signed in as the Cloud line stays signed in, with the account and its servers
  Copy-Item C:\cab\account-cloud.json "$tgx\account.json" -Force -ErrorAction SilentlyContinue
  $v0 = cab-count 'vice' '.'
  $t = run-signin $vdir 'list' 'profiles from the account|profiles:' 40 $true
  if ($t -match 'profiles from the account: 1 xray' -and (cab-count 'vice' '.') -eq $v0) { ok 'vice over cloud: the CloudVPN session stays, the Vice cabinet was not asked' } else { bad 'vice over cloud: the CloudVPN session' }
  $t = run-signin $vdir 'logout' 'account: signed out' 40 $true
  if ($t -match 'account: signed out' -and -not (Test-Path "$tgx\account.json") -and -not (Test-Path "$tgx\profiles.json")) { ok 'sign-out leaves no token and no servers' } else { bad 'sign-out left files' }
  # a session saved by 0.1.0 (plain text) keeps working and becomes protected
  $tok = (Invoke-RestMethod http://127.0.0.1:8081/issue -Method Post -Body '{}').refresh_token
  "{`"refresh`":`"$tok`",`"name`":`"CI Anna`"}" | Out-File "$tgx\account.json" -Encoding ascii
  $t = run-signin $vdir 'list' 'profiles from the account|profiles:' 40 $true
  $f = Get-Content "$tgx\account.json" -Raw -ErrorAction SilentlyContinue
  if ($t -match 'profiles from the account: 1 xray' -and $f -match 'refresh_protected' -and $f -notmatch '"refresh":|r-[0-9a-f]{16}') { ok 'a session saved by 0.1.0 works and becomes protected' } else { bad 'a session saved by 0.1.0' }
  # a file from another Windows account is not readable: the program asks Windows a few times (about 5 s), then it is just signed
  # out; the file stays as it is, a key that is late is not a reason to lose the session
  '{"account":"cloud","name":"X","refresh_protected":"AAECAwQFBgcICQ=="}' | Out-File "$tgx\account.json" -Encoding ascii
  $t = run-signin $vdir 'list' 'not readable on this Windows account' 60 $true
  if ($t -match 'Windows does not open the saved session yet[\s\S]*not readable on this Windows account' -and $t -notmatch 'profiles from the account') { ok 'an unreadable session is just a sign-out' } else { bad 'an unreadable session' }
  if ("$(Get-Content "$tgx\account.json" -Raw -ErrorAction SilentlyContinue)" -match 'AAECAwQFBgcICQ==') { ok 'an unreadable session: the file is not touched' } else { bad 'an unreadable session: the file is changed' }
  check-ways $vdir 'Vice Talk' 'vice'
  check-signin $vdir 'vice' 'vice'
  check-signin $vdir 'vice' 'cloud'
  check-autopick $vdir 'vice'
  check-xmas $vdir 'vice' 'Vice Talk'
  foreach ($x in 'cloud','vice') {
    if ((cab-count $x ' 401|refused') -eq 0) { ok "no token and no code of the other account ever reached the $x cabinet" } else { bad "$x cabinet: $(cab-count $x ' 401|refused') foreign tokens or codes" }
  }
  check-update $vdir 'Vice Talk' 'vice-talk-win' 'talk-win' "ViceTalk-Setup-$ver.exe" "$env:TEMP\ViceTalk-Setup.exe" $vrelcfg
  if (Test-Path 'vice-prev-url.txt') { check-over (Get-Content 'vice-prev-url.txt' -First 1).Trim() $vdir 'Vice Talk' 'vice-talk-win' "ViceTalk-Setup-$ver.exe" "$env:TEMP\ViceTalk-Setup.exe" } else { bad 'Vice Talk: no published installer for «over the previous version»' }
  Start-Process "$vdir\uninstall.exe" -ArgumentList '/S' -Wait
  Start-Sleep 3
  if (-not (Test-Path "$vdir\CloudTalk.exe")) { ok 'uninstall /S removed the program' } else { bad 'uninstall left the program' }
  if (-not (Test-Path "$vdir\skins.rcc")) { ok 'uninstall /S removed the skins' } else { bad 'uninstall left skins.rcc' }
  if (-not (Test-Path "$vdir\icons")) { ok 'uninstall /S removed the icons folder' } else { bad 'uninstall left the icons folder' }
  if (Test-Path "$env:APPDATA\Cloud Talk") { ok 'uninstall kept the user data folder' } else { note 'no user data folder after uninstall' }
}
Stop-Process -Id $web.Id -Force -ErrorAction SilentlyContinue
Copy-Item C:\xrsrv\access.log "$R\server-access.log" -ErrorAction SilentlyContinue
"FAILS=$script:fails" | Tee-Object -FilePath $SUM -Append
exit ([int]($script:fails -gt 0))
