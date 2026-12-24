/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#pragma once

#include <QtCore/QString>
#include <QtCore/QByteArray>
#include <QtCore/QJsonObject>
#include <QtCore/QJsonArray>
#include <vector>

#include <rpl/producer.h>

class QPainter;
class QImage;

namespace Tgx {

// brand.json + talk.json next to the executable (written by our installer; never in the public repository):
// {"brand":"cloud"|"vice","name":"Cloud Talk","product":"talk-win","version":"0.1.0","api_id":…,"api_hash":"…",
//  "bypass":{"mode":"auto","xray":[outbound…],"mtproto":[{"server","port","secret"}…],"profiles_url":""},
//  "downloads":"https://cabinet.zjd.uk/app/downloads.json"}
struct Brand {
	QString line;
	QString name;
	QString product;
	int apiId = 0;
	QString apiHash;
	QJsonObject json;
};

[[nodiscard]] const Brand &GetBrand();
[[nodiscard]] bool IsVice();
[[nodiscard]] bool Ru();
[[nodiscard]] QString T(const char *ru, const char *en);
[[nodiscard]] QString IntroAbout();
void PaintIntroLogo(QPainter &p, int left, int top, int width); // the icon of the line on the first screen

// Runtime replacements for the compile-time constants of config.h / version.h.
int ApiIdValue();
QString ApiHashValue();

struct AppNameValue {
	[[nodiscard]] QString utf16() const;
	[[nodiscard]] QByteArray utf8() const;
	[[nodiscard]] const char *data() const;
};

void Start(); // after the settings are read: bypass, updates
void ConnectionStateChanged(int state); // main DC of the active account

enum class BypassMode {
	Auto = 0,
	Always = 1,
	Off = 2,
};

[[nodiscard]] BypassMode GetBypassMode();
void SetBypassMode(BypassMode mode);
[[nodiscard]] std::vector<QString> BypassModeNames();
[[nodiscard]] QString BypassTitle();
[[nodiscard]] rpl::producer<QString> BypassStatusValue();
[[nodiscard]] bool BypassActive();
// the auto-pick helper (talknet, docs/HELPER.md) is next to the executable: the server is picked and can be changed
[[nodiscard]] bool AutoPickAvailable();
[[nodiscard]] QString ChangeServerTitle();
[[nodiscard]] rpl::producer<QString> ServerStatusValue();
void ChangeServer();
[[nodiscard]] QString AccountTitle();
[[nodiscard]] rpl::producer<QString> AccountStatusValue();
// sign in (device code confirmed in the cabinet) or out, boxes on the active window
void AccountClicked();
[[nodiscard]] QString AppsTitle();
void OpenApps();

// The holiday (owner's rule 03.12.2026: a theme the person picks, no dates): on while the person's own skin is one of the
// four New Year ones (tgx_skins.h). It changes the icon set of the app: window, taskbar, tray, the person's own shortcuts.
[[nodiscard]] bool Festive();
void SetFestive(bool festive);
// tdata/tgx/theme.json: the four New Year entries of 0.1.2–0.1.3 are already turned into skins.
[[nodiscard]] bool SkinsMigrated();
void SetSkinsMigrated();

[[nodiscard]] QString ProgramDir(); // the folder of the executable, with a slash
[[nodiscard]] bool TestBuild();     // the public test api key: CI hooks work

// The icon set of the theme: cloud | cloud-xmas | vice | vice-xmas (the line of this install × the holiday);
// both sets are in every build (qrc), Window::Logo() / LogoNoMargin() return the images of the current one.
[[nodiscard]] QString IconKey();
[[nodiscard]] const QImage &LogoImage(bool noMargin);

} // namespace Tgx
