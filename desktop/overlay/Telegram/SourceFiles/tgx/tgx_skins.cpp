/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#include "tgx/tgx_skins.h"

#include "tgx/tgx.h"
#include "tgx/tgx_skins_data.h"

#include "base/call_delayed.h"
#include "core/application.h"
#include "core/core_settings.h"
#include "lang/lang_keys.h"
#include "ui/abstract_button.h"
#include "ui/boxes/confirm_box.h"
#include "ui/layers/generic_box.h"
#include "ui/painter.h"
#include "ui/style/style_core.h"
#include "ui/ui_utility.h"
#include "ui/vertical_list.h"
#include "ui/wrap/vertical_layout.h"
#include "window/main_window.h"
#include "window/themes/window_theme.h"
#include "window/themes/window_theme_preview.h"
#include "window/window_controller.h"
#include "styles/style_basic.h"
#include "styles/style_layers.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QResource>
#include <QtGui/QImage>
#include <QtGui/QLinearGradient>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtGui/QPixmap>

#include <rpl/rpl.h>

#include <algorithm>
#include <iterator>
#include <vector>

namespace Tgx {
namespace {

constexpr auto kCheckEvery = crl::time(900); // CI: the window repaints between two skins

bool Started = false;
bool Fresh = false;
bool ApplyingHost = false;
const SkinInfo *Host = nullptr; // the messenger's skin while Telegram is open in it

rpl::event_stream<> &Changes() {
	static auto &result = *new rpl::event_stream<>(); // lives as long as the process: themes change until the very end
	return result;
}

QString Picture(const SkinInfo &skin, const char *kind) {
	return u":/gui/tgx/skins/%1-%2.jpg"_q.arg(
		QString::fromLatin1(skin.id),
		QString::fromLatin1(kind));
}

QString ThemePath(const SkinInfo &skin) {
	return u":/gui/tgx/skins/%1.tdesktop-theme"_q.arg(QString::fromLatin1(skin.id));
}

QString Name(const SkinInfo &skin) {
	return T(skin.ru, skin.en);
}

const SkinInfo *SkinByPath(const QString &path) {
	for (const auto &skin : kSkins) {
		if (path == ThemePath(skin)) {
			return &skin;
		}
	}
	return nullptr;
}

// The icon set (window, taskbar, tray, shortcuts) is the holiday one with a New Year skin of the person's own.
void SyncIcons() {
	const auto own = OwnSkin();
	SetFestive(own && own->xmas);
}

void Note(const QString &what) {
	const auto own = OwnSkin();
	LOG(("Tgx: skin: %1, own %2, night %3").arg(
		what,
		own ? QString::fromLatin1(own->id) : u"telegram"_q,
		Window::Theme::IsNightMode() ? u"1"_q : u"0"_q));
}

// Puts the skin on and keeps it. The choice of the person is stronger than «as in the system» (as in Talk on Android).
bool Choose(const SkinInfo &skin) {
	using namespace Window::Theme;

	const auto path = ThemePath(skin);
	if (!QFile::exists(path)) {
		LOG(("Tgx: skin: no %1 (skins.rcc)").arg(path));
		return false;
	}
	if (IsNightMode() == skin.dark) {
		ApplyDefaultWithPath(path);
	} else {
		if (!Background()->nightModeChangeAllowed()) {
			Core::App().settings().setSystemDarkModeEnabled(false);
			Core::App().saveSettingsDelayed();
		}
		ToggleNightMode(path);
	}
	KeepApplied();
	const auto done = (OwnSkin() == &skin);
	Note(done ? u"chosen"_q : u"NOT applied"_q);
	return done;
}

void ApplyHost() {
	if (!Started || !Host) {
		return;
	}
	ApplyingHost = true;
	const auto done = Window::Theme::Apply(ThemePath(*Host));
	ApplyingHost = false;
	Note((done ? u"host "_q : u"NO host "_q) + QString::fromLatin1(Host->id));
	if (!done) {
		Host = nullptr; // no skins.rcc: the own theme, with its own choice
	}
	Changes().fire({});
}

class Card final : public Ui::AbstractButton {
public:
	Card(QWidget *parent, const SkinInfo &skin)
	: AbstractButton(parent)
	, _skin(skin)
	, _picture(Picture(skin, "card")) {
		setAccessibleName(Name(skin));
		setClickedCallback([=] {
			if (OwnSkin() != &_skin) {
				Choose(_skin);
			}
		});
		Changes().events() | rpl::on_next([=] {
			update();
		}, lifetime());
	}

protected:
	void paintEvent(QPaintEvent *e) override {
		auto p = QPainter(this);
		auto hq = PainterHighQualityEnabler(p);

		const auto chosen = (CurrentSkin() == &_skin);
		const auto accent = QColor(QRgb(0xFF000000U | _skin.accent));
		const auto line = style::ConvertScale(chosen ? 3 : 1);
		const auto radius = style::ConvertScale(10);
		const auto half = line / 2.;
		const auto inner = QRectF(rect()).marginsRemoved({ half, half, half, half });

		auto shape = QPainterPath();
		shape.addRoundedRect(inner, radius, radius);
		p.save();
		p.setClipPath(shape);
		paintPicture(p);
		const auto shade = style::ConvertScale(44);
		auto gradient = QLinearGradient(0, height() - shade, 0, height());
		gradient.setColorAt(0., QColor(0, 0, 0, 0));
		gradient.setColorAt(.55, QColor(0, 0, 0, 130));
		gradient.setColorAt(1., QColor(0, 0, 0, 190));
		p.fillRect(QRect(0, height() - shade, width(), shade), gradient);
		p.restore();

		const auto skip = style::ConvertScale(10);
		const auto dot = style::ConvertScale(8);
		const auto &font = st::semiboldFont;
		const auto top = height() - skip - font->height;
		p.setPen(Qt::NoPen);
		p.setBrush(accent);
		p.drawEllipse(QRect(skip, top + (font->height - dot) / 2, dot, dot));
		const auto left = skip + dot + style::ConvertScale(6);
		const auto check = style::ConvertScale(18);
		p.setFont(font);
		p.setPen(Qt::white);
		p.drawText(
			left,
			top + font->ascent,
			font->elided(Name(_skin), width() - left - skip - (chosen ? check : 0)));
		if (chosen) {
			const auto x = width() - skip - check * 2 / 3.;
			const auto y = top + font->height / 2.;
			const auto unit = check / 6.;
			const QPointF points[] = {
				QPointF(x, y),
				QPointF(x + unit, y + unit),
				QPointF(x + 3 * unit, y - unit),
			};
			p.setBrush(Qt::NoBrush);
			p.setPen(QPen(
				QColor(Qt::white),
				style::ConvertScale(2),
				Qt::SolidLine,
				Qt::RoundCap,
				Qt::RoundJoin));
			p.drawPolyline(points, 3);
		}

		p.setBrush(Qt::NoBrush);
		p.setPen(QPen((chosen || isOver()) ? accent : QColor(127, 127, 127, 90), line));
		p.drawRoundedRect(inner, radius, radius);
	}

	void onStateChanged(State was, StateChangeSource source) override {
		update();
	}

private:
	void paintPicture(QPainter &p) {
		const auto ratio = style::DevicePixelRatio();
		if (_scaled.size() != size() * ratio) {
			const auto full = QImage(_picture);
			if (full.isNull()) {
				p.fillRect(rect(), QColor(QRgb(0xFF000000U | _skin.accent)));
				return;
			}
			const auto wide = full.scaled(
				size() * ratio,
				Qt::KeepAspectRatioByExpanding,
				Qt::SmoothTransformation);
			_scaled = QPixmap::fromImage(wide.copy(
				(wide.width() - width() * ratio) / 2,
				(wide.height() - height() * ratio) / 2,
				width() * ratio,
				height() * ratio));
			_scaled.setDevicePixelRatio(ratio);
		}
		p.drawPixmap(0, 0, _scaled);
	}

	const SkinInfo &_skin;
	const QString _picture;
	QPixmap _scaled;

};

// Two cards in a row, as in the list of Vice Me.
class Grid final : public Ui::RpWidget {
public:
	Grid(QWidget *parent, bool vice) : RpWidget(parent) {
		for (const auto &skin : kSkins) {
			if (skin.vice == vice) {
				_cards.push_back(Ui::CreateChild<Card>(this, skin));
				_cards.back()->show();
			}
		}
	}

protected:
	int resizeGetHeight(int newWidth) override {
		const auto skip = style::ConvertScale(10);
		const auto width = std::max((newWidth - skip) / 2, 1);
		const auto height = width * 9 / 16;
		auto index = 0;
		for (const auto card : _cards) {
			card->setGeometry(
				(index % 2) * (width + skip),
				(index / 2) * (height + skip),
				width,
				height);
			++index;
		}
		const auto rows = (int(_cards.size()) + 1) / 2;
		return rows ? (rows * (height + skip) - skip) : 0;
	}

private:
	std::vector<not_null<Card*>> _cards;

};

void SkinsBox(not_null<Ui::GenericBox*> box) {
	box->setTitle(rpl::single(SkinsTitle()));
	const auto window = Core::App().activePrimaryWindow();
	const auto free = window
		? (window->widget()->width() - 2 * style::ConvertScale(16))
		: int(st::boxWideWidth);
	box->setWidth(std::clamp(
		free,
		int(st::boxWidth),
		std::max(int(st::boxWidth), style::ConvertScale(480))));
	const auto layout = box->verticalLayout();
	const auto skip = style::ConvertScale(12);
	const auto group = [&](const QString &title, bool vice) {
		Ui::AddSubsectionTitle(layout, rpl::single(title));
		layout->add(object_ptr<Grid>(layout, vice), st::boxRowPadding);
		Ui::AddSkip(layout, skip);
	};
	group(u"Vice"_q, true);
	group(T("Классические", "Classic"), false);
	box->addButton(tr::lng_close(), [=] { box->closeBox(); });
}

void Inform(const QString &text) {
	if (const auto window = Core::App().activePrimaryWindow()) {
		window->show(Ui::MakeInformBox(text));
	}
}

// 0.1.2–0.1.3 had four New Year entries: Telegram's Night / Classic theme and a holiday flag (theme.json «xmas»).
const SkinInfo *SkinOfOldHoliday(bool night) {
	return SkinById(IsVice()
		? (night ? u"vice-xmas-night"_q : u"vice-xmas-day"_q)
		: (night ? u"xmas-night"_q : u"xmas-day"_q));
}

void Migrate() {
	using namespace Window::Theme;

	if (SkinsMigrated()) {
		return;
	}
	const auto holiday = Festive();
	const auto &object = Background()->themeObject();
	const auto telegram = !object.cloud.id
		&& IsEmbeddedTheme(object.pathAbsolute)
		&& !OwnSkin();
	if (Fresh && IsVice()) {
		if (const auto skin = SkinById(u"vice-night"_q); skin && !Choose(*skin)) {
			return; // no skins.rcc: again next time
		}
	} else if (holiday && telegram) {
		if (const auto skin = SkinOfOldHoliday(IsNightMode()); skin && !Choose(*skin)) {
			return;
		}
		Note(u"New Year theme of an earlier version"_q);
	}
	SetSkinsMigrated();
}

// CI only (the public test api key, like the other TGX_CI_ hooks): pictures of every skin without a click. The chat is
// Telegram's own preview of a theme — the list, the messages, the wallpaper — the way to see them without an account.
void CheckAll(const QString &dir, int index) {
	const auto window = Core::App().activePrimaryWindow();
	if (!window) {
		return;
	}
	const auto count = int(std::size(kSkins));
	if (index < count) {
		const auto &skin = kSkins[index];
		const auto id = QString::fromLatin1(skin.id);
		const auto chosen = Choose(skin);
		const auto chat = Window::Theme::GeneratePreview(QByteArray(), ThemePath(skin));
		const auto saved = chat.save(u"%1/%2-chat.png"_q.arg(dir, id));
		base::call_delayed(kCheckEvery, qApp, [=] {
			if (const auto now = Core::App().activePrimaryWindow()) {
				Window::MainWindow *widget = now->widget().get();
				const auto grabbed = widget->grab().save(u"%1/%2-start.png"_q.arg(dir, id));
				LOG(("Tgx: skin: check %1 %2").arg(id, (chosen && saved && grabbed) ? u"ok"_q : u"FAILED"_q));
			}
			CheckAll(dir, index + 1);
		});
		return;
	}
	window->show(Box([=](not_null<Ui::GenericBox*> box) {
		SkinsBox(box);
		base::call_delayed(kCheckEvery * 2, box, [=] {
			const auto layout = box->verticalLayout();
			const auto cards = layout->grab().save(dir + u"/list-all.png"_q);
			auto whole = false;
			if (const auto now = Core::App().activePrimaryWindow()) {
				Window::MainWindow *widget = now->widget().get();
				whole = widget->grab().save(dir + u"/list-window.png"_q);
			}
			LOG(("Tgx: skin: check list %1").arg((cards && whole) ? u"ok"_q : u"FAILED"_q));
			box->closeBox();
			const auto last = qEnvironmentVariable("TGX_CI_SKIN");
			if (const auto skin = SkinById(last)) {
				Choose(*skin);
			}
			LOG(("Tgx: skin: check done"));
		});
	}));
}

void Checks() {
	const auto dir = qEnvironmentVariable("TGX_CI_SKINS");
	const auto one = qEnvironmentVariable("TGX_CI_SKIN");
	if (!TestBuild() || (dir.isEmpty() && one.isEmpty())) {
		return;
	}
	base::call_delayed(3000, qApp, [=] {
		if (!dir.isEmpty()) {
			QDir().mkpath(dir);
			CheckAll(QDir(dir).absolutePath(), 0);
		} else if (one == u"toggle"_q) { // «Night mode» of the menu
			Window::Theme::ToggleNightMode();
			Window::Theme::KeepApplied();
			Note(u"toggled"_q);
		} else if (const auto skin = SkinById(one)) {
			Choose(*skin);
		}
	});
}

} // namespace

void RegisterSkins() {
	const auto path = QString(ProgramDir() + u"skins.rcc"_q);
	if (!QFileInfo::exists(path) || !QResource::registerResource(path)) {
		LOG(("Tgx: skin: no resource %1").arg(path));
	}
}

void SkinsFreshInstall() {
	Fresh = true;
}

void SkinsStarted() {
	using namespace Window::Theme;

	if (Started) {
		return;
	}
	Started = true;
	Migrate();
	SyncIcons();
	Note(u"start"_q);

	static auto &lifetime = *new rpl::lifetime();
	Background()->updates(
	) | rpl::on_next([](const BackgroundUpdate &update) {
		const auto applied = (update.type == BackgroundUpdate::Type::ApplyingTheme);
		if (applied) {
			SyncIcons();
		}
		if (applied || update.type == BackgroundUpdate::Type::RevertingTheme) {
			Changes().fire({});
			if (Host) { // a theme chosen inside while the messenger's skin is on: kept as the own one, not shown here
				crl::on_main([] { ApplyHost(); });
			}
		}
	}, lifetime);

	if (Host) {
		ApplyHost();
	}
	Checks();
}

const SkinInfo *SkinById(const QString &id) {
	for (const auto &skin : kSkins) {
		if (id == QString::fromLatin1(skin.id)) {
			return &skin;
		}
	}
	return nullptr;
}

const SkinInfo *OwnSkin() {
	const auto &object = Window::Theme::Background()->themeObject();
	return object.cloud.id ? nullptr : SkinByPath(object.pathAbsolute);
}

const SkinInfo *CurrentSkin() {
	return !Started ? nullptr : Host ? Host : OwnSkin();
}

QString SkinsTitle() {
	return T("Оформление", "Appearance");
}

rpl::producer<QString> SkinNameValue() {
	return rpl::single(rpl::empty) | rpl::then(
		Changes().events()
	) | rpl::map([] {
		const auto skin = CurrentSkin();
		return skin ? Name(*skin) : T("тема Telegram", "Telegram theme");
	});
}

void ShowSkins() {
	const auto window = Core::App().activePrimaryWindow();
	if (!window) {
		return;
	} else if (Host) {
		Inform(T("Сейчас здесь тема Vice Me / Cloud Messenger. Поменять её можно там — Telegram повторит.",
			"The theme here is the one of Vice Me / Cloud Messenger. Change it there and Telegram follows."));
	} else if (Window::Theme::Background()->editingTheme()) {
		window->show(Ui::MakeInformBox(tr::lng_theme_editor_cant_change_theme()));
	} else {
		window->show(Box(SkinsBox));
	}
}

void FollowHostSkin(const SkinInfo *skin) {
	if (Host == skin) {
		return;
	}
	const auto was = Host;
	Host = skin;
	if (!Started) {
		return; // SkinsStarted applies it
	} else if (Host) {
		ApplyHost();
	} else if (was) {
		Window::Theme::Revert();
		Changes().fire({});
		Note(u"own again"_q);
	}
}

const SkinInfo *HostSkinFrom(
		const QString &skin,
		const QString &theme,
		const QString &season) {
	if (const auto exact = SkinById(skin)) {
		return exact;
	} else if (theme.isEmpty()) {
		return nullptr;
	}
	const auto xmas = (season == u"xmas"_q);
	for (const auto &entry : kSkins) { // the first skin with this base and holiday, as CvSkin.of in the kit
		if (theme == QString::fromLatin1(entry.base) && entry.xmas == xmas) {
			return &entry;
		}
	}
	return (theme == u"light"_q) ? SkinById(u"vice-day"_q) : nullptr;
}

bool ApplyingHostSkin() {
	return ApplyingHost;
}

std::optional<QString> OtherModeTheme(bool night) {
	const auto own = OwnSkin();
	if (!own || own->dark == night) {
		return std::nullopt;
	}
	for (const auto &skin : kSkins) { // the same group and holiday: Vice ночь — Vice день, two New Year pairs
		if (skin.vice == own->vice && skin.xmas == own->xmas && skin.dark == night) {
			return ThemePath(skin);
		}
	}
	return std::nullopt; // «Матрица», «Классика RPG» have no day: Telegram's own one
}

bool PaintSkinCover(QPainter &p, int width, int top, int height) {
	static auto cachedId = QString();
	static auto cached = QImage();

	const auto skin = CurrentSkin();
	if (!skin || width <= 0 || height <= 0) {
		return false;
	}
	const auto id = QString::fromLatin1(skin->id);
	if (cachedId != id) {
		cachedId = id;
		cached = QImage(Picture(*skin, "cover"));
	}
	if (cached.isNull()) {
		return false;
	}
	auto from = cached.rect();
	if (from.width() * height > from.height() * width) {
		const auto take = std::max(from.height() * width / height, 1);
		from = QRect((from.width() - take) / 2, 0, take, from.height());
	} else {
		const auto take = std::max(from.width() * height / width, 1);
		from = QRect(0, (from.height() - take) / 2, from.width(), take);
	}
	const auto smooth = p.testRenderHint(QPainter::SmoothPixmapTransform);
	p.setRenderHint(QPainter::SmoothPixmapTransform, true);
	p.drawImage(QRect(0, top, width, height), cached, from);
	p.setRenderHint(QPainter::SmoothPixmapTransform, smooth);
	return true;
}

QString SkinQuery() {
	const auto skin = CurrentSkin();
	return skin
		? u"?cv_theme=%1&cv_season=%2&cv_skin=%3"_q.arg(
			QString::fromLatin1(skin->base),
			skin->xmas ? u"xmas"_q : u"none"_q,
			QString::fromLatin1(skin->id))
		: QString();
}

} // namespace Tgx
