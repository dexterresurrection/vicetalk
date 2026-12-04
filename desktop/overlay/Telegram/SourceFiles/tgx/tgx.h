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
[[nodiscard]] QString AccountTitle();
[[nodiscard]] rpl::producer<QString> AccountStatusValue();
// sign in (device code confirmed in the cabinet) or out, boxes on the active window
void AccountClicked();
[[nodiscard]] QString AppsTitle();
void OpenApps();

// New Year themes (owner's rule 03.12.2026: the holiday is a theme the person picks, no dates). Settings → Chat settings
// → Themes, under the usual ones: «Новогодняя ночь» / «Новогодний день» (Vice line: «Vice: новогодняя ночь» /
// «Vice: новогодний день») = Night (tinted) / Day classic + the holiday. A usual theme turns it off. The holiday changes the icon
// set of the app (window, taskbar, tray, the person's own shortcuts) and the look of the «Vice apps» page.
[[nodiscard]] bool Festive();
void SetFestive(bool festive);
[[nodiscard]] QString XmasThemeName(bool night);
[[nodiscard]] rpl::producer<QString> XmasThemeMark(bool night); // a check mark on the chosen New Year entry
// The icon set of the theme: cloud | cloud-xmas | vice | vice-xmas (the line of this install × the holiday);
// both sets are in every build (qrc), Window::Logo() / LogoNoMargin() return the images of the current one.
[[nodiscard]] QString IconKey();
[[nodiscard]] const QImage &LogoImage(bool noMargin);

} // namespace Tgx
