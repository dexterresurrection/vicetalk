/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#pragma once

#include <QtCore/QString>

#include <optional>

#include <rpl/producer.h>

class QPainter;

namespace Tgx {

struct SkinInfo; // tgx_skins_data.h

// The 12 skins of the design kit (Vice Me's set, owner 15.12.2026: «приведём все наши приложения к единому виду») as
// Telegram themes: skins.rcc next to the executable holds :/gui/tgx/skins/<id>.tdesktop-theme — every colour of the
// palette and the chat wallpaper (the skin's sky and scene) — and the pictures of the first screen and of the list.
// The prefix :/gui/ makes them built-in themes for Telegram: it keeps the choice in its own settings (one theme for day,
// one for night), reads the file again after an update of the app, and does not offer them as files of the person.
// The active Telegram theme is the truth: a skin's path — that skin, anything else — Telegram's own look.

// Application::run, before Telegram reads its settings and the theme.
void RegisterSkins();

// Application::startSettingsAndBackground, when themes can be changed: the New Year entries of 0.1.2–0.1.3 become the New
// Year skins, a new Vice install starts in «Vice ночь», the icon set follows the skin from now on.
void SkinsStarted();

// Called by Tgx::Start before anything is written to the data folder: no earlier run of the app here.
void SkinsFreshInstall();

[[nodiscard]] const SkinInfo *SkinById(const QString &id);

// The person's own skin (kept in Telegram's settings); null — one of Telegram's themes.
[[nodiscard]] const SkinInfo *OwnSkin();

// The skin on the screen: the messenger's while it shows Telegram as its part, the own one otherwise.
[[nodiscard]] const SkinInfo *CurrentSkin();

[[nodiscard]] QString SkinsTitle();                     // «Оформление»
[[nodiscard]] rpl::producer<QString> SkinNameValue();   // the name of the current one for the rows of the settings
void ShowSkins();                                       // the list: 12 cards, a click puts the skin on at once

// Opened by our messenger (tgx_me: me-open.json, cv_skin | cv_theme + cv_season as everywhere in the kit): its skin,
// without saving and without a choice here; null — back to the person's own theme. Old messengers send no skin: own theme.
void FollowHostSkin(const SkinInfo *skin);
[[nodiscard]] const SkinInfo *HostSkinFrom(
	const QString &skin,
	const QString &theme,
	const QString &season);

// Upstream hooks. The messenger's skin is on the screen but not kept: no question «keep the new theme?» (mainwindow.cpp).
[[nodiscard]] bool ApplyingHostSkin();

// «Night mode» of the menu and of the system: from a skin to its day / night pair when the person has not chosen a theme
// for the other half yet (window_theme.cpp); nullopt — as in Telegram.
[[nodiscard]] std::optional<QString> OtherModeTheme(bool night);

// The first screen's cover: the sky and scene of the skin. false — no skin, the cover as before.
bool PaintSkinCover(QPainter &p, int width, int top, int height);

// Address parameters for the pages of ours: ?cv_theme=&cv_season=&cv_skin= (kit CvHostSkin.withAll); empty — no skin.
[[nodiscard]] QString SkinQuery();

} // namespace Tgx
