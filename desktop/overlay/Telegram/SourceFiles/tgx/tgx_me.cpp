/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#include "tgx/tgx_me.h"

#include "tgx/tgx_skins.h"

#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QProcess>
#include <QtCore/QSaveFile>
#include <QtCore/QSettings>
#include <QtCore/QTimer>
#include <QtCore/QEvent>
#include <QtCore/QObject>
#include <QtGui/QIcon>
#include <QtGui/QPainter>
#include <QtGui/QMouseEvent>
#include <QtWidgets/QWidget>
#include <QtWidgets/QFileIconProvider>

namespace Tgx {
namespace {

MeWindow Window;
bool Active = false;
qint64 LastRequest = 0;
int LastUnread = -1;
QTimer *Poll = nullptr;
QWidget *Button = nullptr;

QString Dir() {
	const auto appData = QString::fromLocal8Bit(qgetenv("APPDATA"));
	return appData.isEmpty() ? QString() : (appData + u"/Cloud Talk/"_q);
}

// Our messenger: HKLM «Programs and Features» key and the exe in its folder under Program Files (an exe elsewhere could be
// put there by any process of the user), as the shared sign-in finds our programs.
QString MessengerExe() {
#ifdef Q_OS_WIN
	QSettings key(
		u"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\CloudMessenger"_q,
		QSettings::Registry64Format);
	const auto dir = key.value(u"InstallLocation"_q).toString();
	if (dir.isEmpty()) {
		return QString();
	}
	const auto exe = QDir::cleanPath(QDir::fromNativeSeparators(dir) + u"/CloudMessenger.exe"_q);
	if (!QFileInfo(exe).isFile()) {
		return QString();
	}
	for (const auto var : { "ProgramW6432", "ProgramFiles", "ProgramFiles(x86)" }) {
		const auto root = QDir::cleanPath(QDir::fromNativeSeparators(QString::fromLocal8Bit(qgetenv(var))));
		if (!root.isEmpty() && exe.startsWith(root + u"/"_q, Qt::CaseInsensitive)) {
			return exe;
		}
	}
#endif // Q_OS_WIN
	return QString();
}

class BackButton final : public QWidget {
public:
	explicit BackButton(QWidget *parent) : QWidget(parent) {
		setCursor(Qt::PointingHandCursor);
		setToolTip(u"Vice Me / Cloud Messenger"_q);
		resize(40, 40);
		const auto exe = MessengerExe();
		if (!exe.isEmpty()) {
			_icon = QFileIconProvider().icon(QFileInfo(exe));
		}
		parent->installEventFilter(this);
		place();
	}

protected:
	void paintEvent(QPaintEvent *e) override {
		QPainter p(this);
		p.setRenderHint(QPainter::Antialiasing);
		p.setPen(Qt::NoPen);
		p.setBrush(QColor(0, 0, 0, _over ? 90 : 60));
		p.drawEllipse(rect());
		if (!_icon.isNull()) {
			_icon.paint(&p, rect().adjusted(6, 6, -6, -6));
		} else {
			p.setPen(Qt::white);
			p.drawText(rect(), Qt::AlignCenter, u"‹"_q);
		}
	}
	void enterEvent(QEnterEvent *e) override {
		_over = true;
		update();
	}
	void leaveEvent(QEvent *e) override {
		_over = false;
		update();
	}
	void mouseReleaseEvent(QMouseEvent *e) override {
		if (e->button() == Qt::LeftButton && rect().contains(e->position().toPoint())) {
			MeBack();
		}
	}
	bool eventFilter(QObject *o, QEvent *e) override {
		if (o == parentWidget() && e->type() == QEvent::Resize) {
			place();
		}
		return false;
	}

private:
	void place() {
		if (const auto p = parentWidget()) {
			move(12, p->height() - height() - 12);
			raise();
		}
	}

	QIcon _icon;
	bool _over = false;
};

void ShowButton(bool show) {
	if (show && !Button && Window.body) {
		Button = new BackButton(Window.body);
	}
	if (Button) {
		Button->setVisible(show);
		if (show) {
			Button->raise();
		}
	}
}

QRect RectOf(const QJsonValue &v) {
	const auto a = v.toArray();
	if (a.size() != 4) {
		return QRect();
	}
	const auto w = a[2].toInt(), h = a[3].toInt();
	if (w < 200 || h < 200 || w > 20000 || h > 20000) {
		return QRect();
	}
	return QRect(a[0].toInt(), a[1].toInt(), w, h);
}

// A request of the messenger: fresh (≤ 15 s) and newer than the last one handled.
void CheckRequest() {
	const auto dir = Dir();
	if (dir.isEmpty()) {
		return;
	}
	QFile f(dir + u"me-open.json"_q);
	if (!f.exists() || f.size() > 4096 || !f.open(QIODevice::ReadOnly)) {
		return;
	}
	const auto o = QJsonDocument::fromJson(f.readAll()).object();
	f.close();
	const auto ts = qint64(o.value(u"ts"_q).toDouble());
	const auto now = QDateTime::currentMSecsSinceEpoch();
	if (ts <= LastRequest || now - ts > 15000 || ts - now > 15000) {
		return;
	}
	LastRequest = ts;
	const auto op = o.value(u"op"_q).toString();
	if (op == u"open"_q) {
		const auto r = RectOf(o.value(u"rect"_q));
		Active = true;
		FollowHostSkin(HostSkinFrom(
			o.value(u"cv_skin"_q).toString(),
			o.value(u"cv_theme"_q).toString(),
			o.value(u"cv_season"_q).toString()));
		ShowButton(true);
		if (Window.place) {
			Window.place(r);
		}
	} else if (op == u"hide"_q && Active) {
		Active = false;
		FollowHostSkin(nullptr);
		ShowButton(false);
		if (Window.hide) {
			Window.hide();
		}
	}
}

} // namespace

void MeAttach(MeWindow window) {
	Window = std::move(window);
	if (Poll) {
		return;
	}
	Poll = new QTimer();
	Poll->setInterval(600);
	QObject::connect(Poll, &QTimer::timeout, [] { CheckRequest(); });
	Poll->start();
	CheckRequest(); // started by the messenger: its request is already there
}

bool MeActive() {
	return Active;
}

bool MeCloseToMessenger() {
	if (!Active || MessengerExe().isEmpty()) {
		return false;
	}
	MeBack();
	return true;
}

void MeUnread(int count) {
	if (count == LastUnread) {
		return;
	}
	const auto dir = Dir();
	if (dir.isEmpty() || !QDir().mkpath(dir)) {
		return;
	}
	LastUnread = count;
	QSaveFile f(dir + u"me.json"_q);
	if (f.open(QIODevice::WriteOnly)) {
		QJsonObject o;
		o.insert(u"v"_q, 1);
		o.insert(u"unread"_q, count);
		o.insert(u"ts"_q, double(QDateTime::currentMSecsSinceEpoch()));
		f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
		f.commit();
	}
}

void MeBack() {
	const auto exe = MessengerExe();
	Active = false;
	FollowHostSkin(nullptr);
	ShowButton(false);
	if (!exe.isEmpty()) {
		const auto r = Window.geometry ? Window.geometry() : QRect();
		QProcess::startDetached(exe, { u"--me-show=%1,%2,%3,%4"_q.arg(r.x()).arg(r.y()).arg(r.width()).arg(r.height()) });
	}
	if (Window.hide) {
		Window.hide();
	}
}

} // namespace Tgx
