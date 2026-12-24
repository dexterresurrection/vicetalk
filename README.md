# Cloud Talk / Vice Talk

**Unofficial** Telegram clients by CloudVPN for Android and Windows — a stable connection everywhere, everything works.
They use the Telegram API and are part of the Telegram ecosystem; they are not affiliated with Telegram.

- Android: [Telegram for Android](https://github.com/TelegramMessenger/Telegram-Android) (GPL-2.0-or-later) + `android/`
- Windows: [Telegram Desktop](https://github.com/telegramdesktop/tdesktop) (GPL-3.0 with the OpenSSL exception) + `desktop/`

This repository holds only our changes, applied to a pinned upstream revision by a script; the CI workflows show
the exact upstream commit/tag, how the sources are fetched and how the binaries are built. Together with the
upstream sources this is the complete corresponding source of the published builds.

## What is different from the upstream apps

- **Always connected.** When Telegram does not connect directly (8 s in «Connecting…»), the app starts an embedded
  [Xray](https://github.com/XTLS/Xray-core) core (MPL-2.0, unmodified release binary, separate process) — or, in a
  build that has it, the separate auto-pick program described below — with a local SOCKS5 proxy protected by a random login, and points Telegram's own proxy support at it — messages, files
  and calls of this app only, no system VPN. The choice is remembered per network type for 6 hours; the direct path
  is re-checked every 30 minutes. Our MTProto proxies are added to the proxy list as a fallback. Modes: automatic,
  always, off (Settings → «Всегда на связи» / «Always connected»; on Windows: Settings → Advanced → Connection).
  A proxy the user set up himself is never touched. When our VPN app (Cloud VPN / Vice VPN) already carries
  Telegram, this stays off; if Telegram then stays in «Connecting…», Android asks the VPN app to check its link
  (its content provider, call «wake», at most once per 30 s).
- **Server auto-pick (optional).** The app can start a separate program, `libtalknet.so` / `talknet.exe`, instead of
  the Xray core. It picks a working server from the account's list, changes it when Telegram gets stuck and keeps the
  local port open. That program is not derived from Telegram's sources and is not part of this repository; the app runs
  it as a child process and talks to it in lines of JSON over stdin/stdout. The protocol is open: [docs/HELPER.md](docs/HELPER.md),
  any program that speaks it can take its place. Without the file the app works with the Xray core as before.
- **Names and logos.** «Cloud Talk» / «Vice Talk», own icons; Telegram's logo and the word «Telegram» as the app name
  are removed (Telegram API terms 2.3–2.4). The intro says that this is an unofficial client on the Telegram API.
- **Keys.** Our own `api_id`; it is not in this repository — release builds get it from `brand.json` / `talk.json`
  at packaging time. No fallback to Telegram's official keys.
- **Updates** from our `downloads.json` (the store/Telegram updaters and crash reports to Telegram are off).
- **«Vice apps» / «Our apps»** page in Settings with a download list of our other apps and an advertising plate.
  Ads are shown only there and, on Android, as a low plate in the top bar of the chat list (only while the bar shows
  its plain title; the ad panel can switch it off) — never in chats. Telegram's sponsored messages in channels are
  untouched (Telegram API terms 3.3).
- Two lines from one build: the Vice APK is the Cloud APK with another `assets/brand.json` and launcher alias,
  signed with the same key; on Windows the line comes from the installer (`brand.json` next to the exe).
- **12 themes of our design kit** (Android and Windows; the same set as in our other apps): Settings → «Тема» opens the sheet
  «Оформление» with live cards in two groups, «Vice» and «Классические». Each one is a Telegram theme
  (`tools/make_skins.py`: colours of the theme, texts checked for 4.5:1 contrast), the chat list has the theme's live
  sky behind it and chats have its sky and scene as a still wallpaper. Four of them are the New Year themes (a choice,
  no dates). Inside our messenger the app follows the messenger's theme. Windows — the same 12
  themes and wallpapers (`tools/make_skins_desktop.py`; `skins.rcc` next to the exe): the list «Оформление» in the main
  menu, in Settings → Chat settings and on the first screen; Telegram's own themes stay under it. The app icon follows the theme while the app runs: Android launcher aliases (switched only
  when the app is in the background), Windows window / taskbar / tray icons and the person's own shortcuts. Every
  build carries both icon sets.

## Build

- Android: `.github/workflows/tgx-android.yml` — native libraries from the pinned sources
  (`TMessagesProj/jni/prebuild/build_all.sh` + CMake, per ABI), then `android/apply.py` and Gradle; emulator check
  with Telegram blocked on the runner. Release signing: `tools/release-android.sh`.
- Windows: `.github/workflows/tgx-desktop-win.yml` — Telegram Desktop libraries (`Telegram/build/prepare`),
  `desktop/apply.py`, CMake Release x64; installer `desktop/installer/cloudtalk.nsi` (NSIS, both lines).
- Linux (compile check): `.github/workflows/tgx-desktop-linux.yml`; only the files the patch touches:
  `.github/workflows/tgx-desktop-linux-check.yml`; Windows-only files alone: `.github/workflows/tgx-win-syntax.yml`.

## Licences

Our changes are under the licence of the code they change: GPL-2.0-or-later for `android/`, GPL-3.0 with the
OpenSSL exception for `desktop/`. Xray-core is MPL-2.0. The auto-pick program is a separate work with its own licence. «Telegram» is a trademark of Telegram FZ-LLC.
