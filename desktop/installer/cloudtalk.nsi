; Cloud Talk / Vice Talk for Windows — installer on the shared CloudVPN kit (cloudinstaller.nsh, copy of
; /root/cloudvpn-windows/installer/kit, commit in kit-commit.txt).
;   makensis -DSTAGE=<dir with CloudTalk.exe, xray.exe or talknet.exe, talk.json, skins.rcc> -DVERSION=0.1.0 -DOUTFILE=CloudTalk-Setup.exe cloudtalk.nsi
;   makensis -DCI_BRAND=vice … -DOUTFILE=ViceTalk-Setup.exe cloudtalk.nsi
; talk.json (api keys, bypass profiles) is made on our side at release time and is never in the repository.
Unicode true
ManifestDPIAware true
SetCompressor /SOLID lzma
RequestExecutionLevel admin

!ifndef VERSION
  !define VERSION "0.1.0"
!endif
!define CI_APPNAME "Cloud Talk"
!define CI_VICENAME "Vice Talk"
!define CI_EXE "CloudTalk.exe"
!define CI_RUNVALUE "CloudTalk"
!define CI_RUNARGS "-autostart"
!define CI_REGKEY "Software\CloudTalk"
; картинки установщика — обычные (установщик один на все темы); значки обоих наборов — в $INSTDIR\icons (ниже)
!ifndef CI_ASSETS
  !define CI_ASSETS "${__FILEDIR__}\assets"
!endif
!ifndef CI_ASSETS_VICE
  !define CI_ASSETS_VICE "${__FILEDIR__}\assets-vice"
!endif
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\CloudTalk"
!include "FileFunc.nsh"
!include "${__FILEDIR__}\cloudinstaller.nsh"

Name "${CI_APPNAME}"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\${CI_APPNAME}"
BrandingText "${CI_APPNAME} ${VERSION}"
ShowInstDetails nevershow
ShowUninstDetails nevershow
VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=1049 "ProductName" "${CI_APPNAME}"
VIAddVersionKey /LANG=1049 "CompanyName" "CloudVPN"
VIAddVersionKey /LANG=1049 "FileDescription" "${CI_APPNAME} — неофициальный клиент Telegram"
VIAddVersionKey /LANG=1049 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=1049 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=1049 "LegalCopyright" "GPL-3.0; based on Telegram Desktop"

!define MUI_WELCOMEPAGE_TITLE "Установка ${CI_APPNAME} ${VERSION}"
!define MUI_WELCOMEPAGE_TEXT "${CI_APPNAME} — неофициальный клиент Telegram от CloudVPN на открытом коде Telegram Desktop.$\r$\n$\r$\nСтабильный интернет везде: если в вашей сети Telegram отвечает с перебоями, сообщения, файлы и звонки сами пойдут через серверы CloudVPN — только трафик этой программы.$\r$\n$\r$\nНажмите «Далее»."
!insertmacro CI_PAGES
!insertmacro CI_UNPAGES
!insertmacro MUI_LANGUAGE "Russian"

Function .onInit
  SetRegView 64
  !insertmacro CI_ONINIT "${UNKEY}"
FunctionEnd

Section "main"
  SetShellVarContext all
  ; the running client and its xray core (the core dies with the client: job object)
  nsExec::Exec 'taskkill /F /IM "${CI_EXE}"'
  Sleep 800
  !insertmacro CI_TAKEOVER
  SetOutPath "$INSTDIR"
  File "${STAGE}\${CI_EXE}"
  ; the bypass: the auto-pick helper (docs/HELPER.md) when the release has it, otherwise the xray core
!if /FileExists "${STAGE}\talknet.exe"
  File "${STAGE}\talknet.exe"
  Delete "$INSTDIR\xray.exe"
!else
  File "${STAGE}\xray.exe"
  Delete "$INSTDIR\talknet.exe"
!endif
  File "${STAGE}\talk.json"
  File "${STAGE}\skins.rcc"   ; the 12 skins (tools/pack_skins_rcc.py)
  ; both icon sets (usual and New Year, both lines): the app points the person's own shortcuts at the set of its theme
  SetOutPath "$INSTDIR\icons"
  File "${__FILEDIR__}\icons\cloud.ico"
  File "${__FILEDIR__}\icons\cloud-xmas.ico"
  File "${__FILEDIR__}\icons\vice.ico"
  File "${__FILEDIR__}\icons\vice-xmas.ico"
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  !insertmacro CI_APPLY_OPTIONS
  WriteRegStr HKLM "${UNKEY}" "DisplayName" "${CI_APPNAME}"
  WriteRegStr HKLM "${UNKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNKEY}" "Publisher" "CloudVPN"
  WriteRegStr HKLM "${UNKEY}" "DisplayIcon" '"${CI_ICON}",${CI_ICONIDX}'
  WriteRegStr HKLM "${UNKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKLM "${UNKEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  ; /RUN — silent update from the program itself: open it again
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/RUN" $R1
  ${IfNot} ${Errors}
    Call CI_RunApp
  ${EndIf}
SectionEnd

Function un.onInit
  SetRegView 64
FunctionEnd

Section "Uninstall"
  SetShellVarContext all
  nsExec::Exec 'taskkill /F /IM "${CI_EXE}"'
  Sleep 800
  Delete "$INSTDIR\${CI_EXE}"
  Delete "$INSTDIR\xray.exe"
  Delete "$INSTDIR\talknet.exe"
  Delete "$INSTDIR\talk.json"
  Delete "$INSTDIR\skins.rcc"
  Delete "$INSTDIR\uninstall.exe"
  RMDir /r "$INSTDIR\icons"
  !insertmacro CI_REMOVE_SHORTCUTS
  DeleteRegKey HKLM "${UNKEY}"
SectionEnd
