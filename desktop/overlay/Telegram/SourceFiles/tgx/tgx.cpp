/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#include "tgx/tgx.h"

#include "tgx/tgx_protect.h"
#include "tgx/tgx_signin.h"
#include "tgx/tgx_ourvpn.h"
#include "tgx/tgx_shortcuts.h"
#include "tgx/tgx_skins.h"

#include "base/call_delayed.h"
#include "base/timer.h"
#include "core/application.h"
#include "core/core_settings.h"
#include "core/file_utilities.h"
#include "mtproto/facade.h"
#include "mtproto/mtproto_proxy_data.h"
#include "ui/boxes/confirm_box.h"
#include "ui/boxes/single_choice_box.h"
#include "ui/style/style_core.h"
#include "tray.h"
#include "window/main_window.h"
#include "window/themes/window_theme.h"
#include "window/window_controller.h"
#include "settings.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QCryptographicHash>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonDocument>
#include <QtCore/QLocale>
#include <QtCore/QProcess>
#include <QtCore/QRandomGenerator>
#include <QtCore/QRegularExpression>
#include <QtCore/QSaveFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QUrl>
#include <QtCore/QUrlQuery>
#include <QtGui/QImage>
#include <QtGui/QPainter>
#include <QtGui/QPixmap>
#include <QtNetwork/QHostAddress>
#include <QtNetwork/QHostInfo>

#include <openssl/evp.h>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QNetworkProxy>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QNetworkRequest>
#include <QtNetwork/QTcpServer>
#include <QtNetwork/QTcpSocket>
#include <QtNetwork/QUdpSocket>

#ifdef Q_OS_WIN
#include <windows.h>
#include <shellapi.h>
#endif // Q_OS_WIN

#include <rpl/variable.h>

#include <algorithm>
#include <array>
#include <optional>
#include <thread>

namespace Tgx {
namespace {

constexpr auto kDirectGrace = crl::time(8000);
constexpr auto kRemember = crl::time(6 * 3600 * 1000);
constexpr auto kProbeEvery = crl::time(30 * 60 * 1000);
const auto kLocal = QString::fromLatin1("127.0.0.1");

QString ExeDir() {
	// the brand is read before QApplication exists (AppName, ApiId): ask the system, not Qt
	static const auto result = [] {
#ifdef Q_OS_WIN
		auto buffer = std::vector<wchar_t>(32768);
		const auto n = GetModuleFileNameW(nullptr, buffer.data(), DWORD(buffer.size()));
		const auto path = QString::fromWCharArray(buffer.data(), int(n));
#else // Q_OS_WIN
		const auto path = QFileInfo(QString::fromLatin1("/proc/self/exe")).symLinkTarget();
#endif // Q_OS_WIN
		const auto dir = path.isEmpty()
			? QCoreApplication::applicationDirPath()
			: QFileInfo(path).absolutePath();
		return dir + '/';
	}();
	return result;
}

QString StateDir() {
	const auto dir = cWorkingDir() + QString::fromLatin1("tdata/tgx/");
	QDir().mkpath(dir);
	return dir;
}

QJsonObject ReadJson(const QString &path) {
	auto f = QFile(path);
	if (!f.open(QIODevice::ReadOnly)) {
		return {};
	}
	return QJsonDocument::fromJson(f.readAll()).object();
}

void WriteJson(const QString &path, const QJsonObject &o) {
	auto f = QFile(path);
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
		f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
	}
}

QString RandomHex(int bytes) {
	auto result = QByteArray(bytes, Qt::Uninitialized);
	for (auto &c : result) {
		c = char(QRandomGenerator::system()->generate() & 0xFF);
	}
	return QString::fromLatin1(result.toHex());
}

// Our local proxy of this or an earlier run (the login is random, its look is ours: «tg» and 12 hex digits): it must be
// recognised even when bypass.json was lost, otherwise a dead local port would pass for the person's own proxy.
bool OurLocalProxy(const MTP::ProxyData &proxy) {
	static const auto look = QRegularExpression(u"^tg[0-9a-f]{12}$"_q);
	return proxy.type == MTP::ProxyData::Type::Socks5
		&& proxy.host == kLocal
		&& look.match(proxy.user).hasMatch();
}

bool PortOpen(int port) {
	if (port <= 0) {
		return false;
	}
	auto socket = QTcpSocket();
	socket.setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
	socket.connectToHost(QHostAddress(kLocal), quint16(port));
	return socket.waitForConnected(300);
}

// Both halves of SOCKS5 can be opened. Asking only whether somebody answers there is not enough: a port may be taken
// silently (on Windows also by a reserved range). Without the proxy of the application: at the start it is still our local
// one of the last run with nobody behind it, a UDP socket would go to it, wait for 5 s and call every port taken.
bool PortFree(int port) {
	if (port <= 0 || PortOpen(port)) {
		return false;
	}
	auto tcp = QTcpServer();
	auto udp = QUdpSocket();
	tcp.setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
	udp.setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
	return tcp.listen(QHostAddress(kLocal), quint16(port))
		&& udp.bind(QHostAddress(kLocal), quint16(port), QAbstractSocket::DontShareAddress);
}

void OfferSignIn();
bool SignedIn(); // to our account
crl::time ProbeEvery();
void RefreshCatalog(bool force);

// Past our own bypass, as the system says. What brings the bypass back (the account, its servers, an update) must not depend
// on it: at the start its port is not open yet, and with old servers only a new list helps.
class SystemProxies final : public QNetworkProxyFactory {
public:
	QList<QNetworkProxy> queryProxy(const QNetworkProxyQuery &query) override {
		return systemProxyForQuery(query);
	}

};

// ---------------------------------------------------------------- the auto-pick helper: a separate program next to ours that
// opens the local SOCKS5 instead of the xray core, picks a working server from the catalogue of the account (as Vice VPN does)
// and changes it without closing the port. Lines of JSON over its stdin and stdout: docs/HELPER.md. It is not a part of these
// sources: a build without the file works as before, with the xray core and the servers of the subscription.
constexpr auto kStuck = crl::time(10 * 1000);
constexpr auto kStuckPause = crl::time(20 * 1000);
constexpr auto kCatalogFresh = 6 * 3600; // seconds
constexpr auto kCatalogIdle = 48 * 3600;
constexpr auto kCatalogNone = qint64(1) << 40;

QString HelperPath() {
#ifdef Q_OS_WIN
	return ExeDir() + u"talknet.exe"_q;
#else // Q_OS_WIN
	return ExeDir() + u"talknet"_q;
#endif // Q_OS_WIN
}

bool HelperExists() {
	static const auto result = QFile::exists(HelperPath());
	return result;
}

QString CatalogPath() {
	return StateDir() + u"catalog.json"_q;
}

qint64 CatalogAge() { // seconds
	const auto info = QFileInfo(CatalogPath());
	return info.exists()
		? std::clamp(info.lastModified().secsTo(QDateTime::currentDateTime()), qint64(0), kCatalogNone)
		: kCatalogNone;
}

void ForgetCatalog() {
	QFile::remove(CatalogPath());
	QFile::remove(StateDir() + u"pick.json"_q);
}

class Bypass final : public QObject {
public:
	static Bypass &Instance() {
		static auto result = new Bypass();
		return *result;
	}

	void start();
	void connectionState(int state);
	BypassMode mode() const {
		return _mode;
	}
	void setMode(BypassMode mode);
	bool active() const {
		return _active;
	}
	rpl::producer<QString> statusValue() const {
		return _status.value();
	}
	void stopXray();
	void profilesUpdated(bool signedOut = false);
	void catalogUpdated();
	bool catalogNeeded() const; // now or in this network lately
	rpl::producer<QString> serverValue() const {
		return _server.value();
	}
	bool changeServer(); // false — there is nothing to change
	void notifyStatus() {
		updateStatus();
	}
	// the proxy of the whole application is our local port: of a bypass that works, of one that does not or of the last run
	bool appProxyOurs() const {
		return ourProxyCurrent();
	}

private:
	Bypass() = default;

	void tick();
	void checkOurVpn(Fn<void()> then = nullptr);
	void enable(const QString &why);
	void disable(const QString &why);
	bool startXray();
	QJsonObject profiles() const;
	QJsonObject config(const QJsonArray &outbounds) const;
	void useTelegramProxy(const MTP::ProxyData &proxy);
	MTP::ProxyData localProxy() const;
	bool ourProxyCurrent() const;
	bool ourMtproto(const MTP::ProxyData &proxy) const;
	bool userProxyInUse() const;
	bool hasServers() const;
	void addMtprotoFallbacks();
	void save();
	void updateStatus();
	void note(const QString &text);

	struct Pick { // what the helper has said
		bool ready = false;
		bool picking = false;
		bool kept = false;
		QString via, name, stage, why;
		qint64 ms = 0;
		qint64 kbps = 0;
		crl::time readyAt = 0;
		crl::time stuckAt = 0;
		crl::time strayedSince = 0;
	};
	bool startHelper();
	bool waitForPort(const QString &what);
	void attachToJob();
	void choosePort();
	QString writeConfig();
	void tell(const QJsonObject &command);
	void helperSaid(const QJsonObject &event);
	void watchStuck();
	QString pickLine() const;

	BypassMode _mode = BypassMode::Auto;
	QJsonObject _state;
	QString _user, _pass;
	int _port = 0;
	bool _started = false;
	bool _active = false;
	// наш VPN (tgx_ourvpn.h) уже везёт трафик Telegram: свой обход не нужен
	bool _ourVpn = false;
	bool _vpnChecking = false;
	QString _ourVpnWhy;
	int _lastState = -1;
	crl::time _connectingSince = 0;
	crl::time _lastProbe = 0;
	int _restarts = 0;
	QProcess *_xray = nullptr; // the xray core or the helper
	bool _helper = false; // _xray is the helper
	QString _fallbackSent;
	Pick _pick;
	base::Timer _timer;
	rpl::variable<QString> _status;
	rpl::variable<QString> _server;
#ifdef Q_OS_WIN
	HANDLE _job = nullptr;
#endif // Q_OS_WIN

};

void Bypass::note(const QString &text) {
	LOG(("Tgx: %1").arg(text));
}

void Bypass::start() {
	if (_started) {
		return;
	}
	_started = true;
	_state = ReadJson(StateDir() + QString::fromLatin1("bypass.json"));
	if (!_state.contains(u"mode"_q)) {
		const auto m = GetBrand().json.value(u"bypass"_q).toObject().value(u"mode"_q).toString();
		_state.insert(u"mode"_q, (m == u"always"_q) ? 1 : (m == u"off"_q) ? 2 : 0);
	}
	_mode = BypassMode(std::clamp(_state.value(u"mode"_q).toInt(), 0, 2));
	_user = _state.value(u"user"_q).toString();
	_pass = _state.value(u"pass"_q).toString();
	if (_user.isEmpty() || _pass.isEmpty()) {
		_user = u"tg"_q + RandomHex(6);
		_pass = RandomHex(16);
		_state.insert(u"user"_q, _user);
		_state.insert(u"pass"_q, _pass);
	}
	save();
	addMtprotoFallbacks();
	QObject::connect(qApp, &QCoreApplication::aboutToQuit, [=] { stopXray(); });
	// наш VPN включён — обход не нужен: сначала спросить его (до 2 с, не на UI-потоке), потом решать
	checkOurVpn([=] {
		const auto key = u"need_until"_q;
		const auto remembered = qint64(_state.value(key).toDouble()) > QDateTime::currentMSecsSinceEpoch();
		if (!_ourVpn && (_mode == BypassMode::Always || (_mode == BypassMode::Auto && remembered))) {
			enable(u"start"_q);
		} else if (ourProxyCurrent()) {
			disable(u"stale local proxy from the last run"_q);
		}
	});
	_timer.setCallback([=] { tick(); });
	_timer.callEach(2000);
	updateStatus();
	note(u"brand %1, api %2, mode %3"_q.arg(GetBrand().line).arg(GetBrand().apiId > 0 ? u"set"_q : u"MISSING"_q).arg(int(_mode)));
}

void Bypass::save() {
	WriteJson(StateDir() + QString::fromLatin1("bypass.json"), _state);
}

void Bypass::setMode(BypassMode mode) {
	_mode = mode;
	_state.insert(u"mode"_q, int(mode));
	save();
	if (mode == BypassMode::Always) {
		enable(u"mode"_q);
	} else if (mode == BypassMode::Off) {
		disable(u"mode"_q);
	} else {
		_connectingSince = 0;
	}
	updateStatus();
}

void Bypass::connectionState(int state) {
	if (state != _lastState) {
		_lastState = state;
		note(u"telegram state %1 (%2)"_q.arg(state).arg(_active ? u"bypass"_q : u"direct"_q));
	}
	if (state == MTP::ConnectedState) {
		_connectingSince = 0;
	} else if (!_connectingSince) {
		_connectingSince = crl::now();
	}
	updateStatus();
}

// Наш VPN включили — обход выключается, Telegram идёт напрямую (через VPN); выключили или VPN чужой — обход
// возвращается по режиму: «всегда» — сразу, «авто» — как обычно, когда Telegram не дозвонится напрямую.
void Bypass::checkOurVpn(Fn<void()> then) {
	if (_vpnChecking) {
		return;
	}
	_vpnChecking = true;
	crl::async([=] {
		const auto state = CheckOurVpn();
		crl::on_main([=] {
			_vpnChecking = false;
			_ourVpnWhy = state.why;
			if (state.ours != _ourVpn) {
				_ourVpn = state.ours;
				note(u"our vpn: %1 (%2)"_q.arg(state.ours ? u"on"_q : u"off"_q).arg(state.why));
				_connectingSince = 0;
				if (!then) {
					if (_ourVpn && _active) {
						disable(u"our VPN is on"_q);
					} else if (!_ourVpn) {
						const auto remembered = qint64(_state.value(u"need_until"_q).toDouble()) > QDateTime::currentMSecsSinceEpoch();
						if (_mode == BypassMode::Always || (_mode == BypassMode::Auto && remembered)) {
							enable(u"our VPN is off"_q);
						}
					}
				}
				updateStatus();
			}
			if (then) {
				then();
			}
		});
	});
}

void Bypass::tick() {
	const auto now = crl::now();
	checkOurVpn();
	if (_mode == BypassMode::Auto && !_ourVpn) {
		if (!_active
			&& _connectingSince
			&& !userProxyInUse()
			&& now - _connectingSince >= kDirectGrace
			&& !hasServers()) {
			OfferSignIn(); // nothing to bypass with until the sign-in to our account
		} else if (!_active
			&& _connectingSince
			&& !userProxyInUse()
			&& now - _connectingSince >= kDirectGrace) {
			_state.insert(u"need_until"_q, double(QDateTime::currentMSecsSinceEpoch() + kRemember));
			save();
			enable(u"auto: no direct connection for %1 s"_q.arg((now - _connectingSince) / 1000));
		} else if (_active && now - _lastProbe >= ProbeEvery()) {
			_lastProbe = now;
			// off the UI thread: up to 4 TCP connects of 3 s each
			crl::async([=] {
				auto ok = 0;
				for (const auto ip : { "149.154.175.50", "149.154.167.51", "149.154.175.100", "149.154.167.91" }) {
					auto socket = QTcpSocket();
					// the proxy of the application is our bypass now: through it every address answers
					socket.setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
					socket.connectToHost(QHostAddress(QString::fromLatin1(ip)), 443);
					if (socket.waitForConnected(3000) && ++ok >= 2) {
						break;
					}
				}
				crl::on_main([=] {
					if (ok >= 2 && _active && _mode == BypassMode::Auto) {
						_state.insert(u"need_until"_q, 0.);
						save();
						disable(u"auto: direct path answers again"_q);
					}
				});
			});
		}
	}
	if (_active && !_ourVpn && _mode != BypassMode::Off && (!_xray || _xray->state() == QProcess::NotRunning) && _restarts < 20) {
		++_restarts;
		if (startXray()) {
			useTelegramProxy(localProxy());
		}
	} else if (_active && !_ourVpn && _helper && !userProxyInUse()) {
		watchStuck();
	}
}

MTP::ProxyData Bypass::localProxy() const {
	auto result = MTP::ProxyData();
	result.type = MTP::ProxyData::Type::Socks5;
	result.host = kLocal;
	result.port = uint32(_port);
	result.user = _user;
	result.password = _pass;
	return result;
}

bool Bypass::ourProxyCurrent() const {
	const auto &proxy = Core::App().settings().proxy();
	const auto &selected = proxy.selected();
	return proxy.isEnabled()
		&& OurLocalProxy(selected);
}

bool Bypass::ourMtproto(const MTP::ProxyData &proxy) const {
	if (proxy.type != MTP::ProxyData::Type::Mtproto) {
		return false;
	}
	for (const auto &v : profiles().value(u"mtproto"_q).toArray()) {
		const auto o = v.toObject();
		if (o.value(u"server"_q).toString() == proxy.host
			&& uint32(o.value(u"port"_q).toInt()) == proxy.port) {
			return true;
		}
	}
	return false;
}

bool Bypass::userProxyInUse() const {
	const auto &proxy = Core::App().settings().proxy();
	return proxy.isEnabled() && !ourProxyCurrent() && !ourMtproto(proxy.selected());
}

void Bypass::profilesUpdated(bool signedOut) {
	_state.remove(u"mtproto_added"_q);
	addMtprotoFallbacks();
	if (signedOut) { // nothing goes on through the servers of the account that has left
		stopXray();
		ForgetCatalog();
	}
	if (_active && !hasServers()) {
		disable(u"no bypass servers any more"_q);
	} else if (_active && _helper && _xray) { // only its fallback changes, the picked server works on
		const auto was = _fallbackSent;
		const auto cfg = writeConfig();
		if (_fallbackSent != was) {
			tell({ { u"cmd"_q, u"fallback"_q }, { u"fallback"_q, cfg } });
		}
	} else if (_active) {
		stopXray();
		if (startXray()) {
			useTelegramProxy(localProxy());
		}
	} else if (_mode == BypassMode::Always) {
		enable(u"profiles arrived"_q);
	}
	updateStatus();
}

void Bypass::addMtprotoFallbacks() {
	const auto list = profiles().value(u"mtproto"_q).toArray();
	const auto version = u"%1:%2"_q.arg(profiles().value(u"version"_q).toString()).arg(list.size());
	if (_state.value(u"mtproto_added"_q).toString() == version) {
		return;
	}
	auto &settings = Core::App().settings().proxy();
	for (const auto &v : list) {
		const auto o = v.toObject();
		auto proxy = MTP::ProxyData();
		proxy.type = MTP::ProxyData::Type::Mtproto;
		proxy.host = o.value(u"server"_q).toString();
		proxy.port = uint32(o.value(u"port"_q).toInt(443));
		proxy.password = o.value(u"secret"_q).toString();
		if (proxy.valid() && settings.indexInList(proxy) < 0) {
			settings.addToList(proxy);
		}
	}
	settings.setProxyRotationEnabled(true);
	Core::App().saveSettingsDelayed();
	_state.insert(u"mtproto_added"_q, version);
	save();
}

void Bypass::enable(const QString &why) {
	if (userProxyInUse()) {
		return;
	} else if (_ourVpn) { // наш VPN уже везёт трафик: обход не включаем (вернётся, когда VPN выключат)
		note(u"enable skipped (%1): our VPN is on"_q.arg(why));
		return;
	} else if (!hasServers()) {
		if (ourProxyCurrent()) {
			disable(u"no bypass servers, stale local proxy"_q);
		}
		return;
	}
	note(u"enable: "_q + why);
	_active = true;
	_restarts = 0;
	RefreshCatalog(false); // an old one: the helper starts with it and gets the new one when it is here
	_lastProbe = crl::now();
	if (startXray()) {
		useTelegramProxy(localProxy());
	} else {
		// no profiles or the core did not start: our MTProto proxies with Telegram's own rotation
		for (const auto &proxy : Core::App().settings().proxy().list()) {
			if (ourMtproto(proxy)) {
				useTelegramProxy(proxy);
				break;
			}
		}
	}
	updateStatus();
}

void Bypass::disable(const QString &why) {
	note(u"disable: "_q + why);
	_active = false;
	const auto &proxy = Core::App().settings().proxy();
	if (ourProxyCurrent() || (proxy.isEnabled() && ourMtproto(proxy.selected()))) {
		Core::App().setCurrentProxy(proxy.selected(), MTP::ProxyData::Settings::System);
		Core::App().saveSettingsDelayed();
	}
	stopXray();
	updateStatus();
}

void Bypass::useTelegramProxy(const MTP::ProxyData &value) {
	auto &settings = Core::App().settings().proxy();
	// the local port changes between runs: drop our old local entries
	auto &list = settings.list();
	list.erase(ranges::remove_if(list, [&](const MTP::ProxyData &p) {
		return OurLocalProxy(p) && (p != value);
	}), end(list));
	if (settings.indexInList(value) < 0) {
		settings.insertToList(0, value);
	}
	settings.setUseProxyForCalls(true);
	Core::App().setCurrentProxy(value, MTP::ProxyData::Settings::Enabled);
	Core::App().saveSettingsDelayed();
}

bool Bypass::hasServers() const {
	const auto list = profiles();
	return !list.value(u"xray"_q).toArray().isEmpty()
		|| !list.value(u"mtproto"_q).toArray().isEmpty()
		|| (HelperExists() && SignedIn()); // the helper waits for the catalogue
}

QJsonObject Bypass::profiles() const {
	const auto cached = ReadJson(StateDir() + QString::fromLatin1("profiles.json"));
	if (!cached.value(u"xray"_q).toArray().isEmpty()) {
		return cached;
	}
	return GetBrand().json.value(u"bypass"_q).toObject();
}

QJsonObject Bypass::config(const QJsonArray &outbounds) const {
	auto outs = QJsonArray();
	const auto resolve = !HelperExists(); // it finds them itself; here a DNS that does not answer holds the window
	for (auto i = 0; i != outbounds.size(); ++i) {
		auto o = outbounds[i].toObject();
		o.insert(u"tag"_q, u"px-%1"_q.arg(i));
		// server names are resolved here (Go on Windows does it too, but this keeps one path for all platforms)
		auto settings = o.value(u"settings"_q).toObject();
		for (const auto key : { u"vnext"_q, u"servers"_q }) {
			auto servers = settings.value(key).toArray();
			for (auto j = 0; j != servers.size(); ++j) {
				auto s = servers[j].toObject();
				const auto host = s.value(u"address"_q).toString();
				if (resolve && !host.isEmpty() && QHostAddress(host).isNull()) {
					const auto info = QHostInfo::fromName(host);
					for (const auto &a : info.addresses()) {
						if (a.protocol() == QAbstractSocket::IPv4Protocol) {
							s.insert(u"address"_q, a.toString());
							break;
						}
					}
				}
				servers[j] = s;
			}
			if (!servers.isEmpty()) {
				settings.insert(key, servers);
			}
		}
		o.insert(u"settings"_q, settings);
		outs.append(o);
	}
	outs.append(QJsonObject{ { u"tag"_q, u"block"_q }, { u"protocol"_q, u"blackhole"_q } });
	const auto socks = QJsonObject{
		{ u"tag"_q, u"in"_q },
		{ u"listen"_q, kLocal },
		{ u"port"_q, _port },
		{ u"protocol"_q, u"socks"_q },
		{ u"settings"_q, QJsonObject{
			{ u"auth"_q, u"password"_q },
			{ u"udp"_q, true },
			{ u"ip"_q, kLocal },
			{ u"accounts"_q, QJsonArray{ QJsonObject{ { u"user"_q, _user }, { u"pass"_q, _pass } } } },
		} },
	};
	auto routing = QJsonObject{ { u"domainStrategy"_q, u"AsIs"_q } };
	auto result = QJsonObject{
		{ u"log"_q, QJsonObject{ { u"loglevel"_q, u"warning"_q }, { u"access"_q, u"none"_q } } },
		{ u"inbounds"_q, QJsonArray{ socks } },
		{ u"outbounds"_q, outs },
		{ u"dns"_q, QJsonObject{ { u"servers"_q, QJsonArray{ u"1.1.1.1"_q, u"8.8.8.8"_q, u"77.88.8.8"_q } } } },
	};
	if (outbounds.size() > 1) {
		routing.insert(u"balancers"_q, QJsonArray{ QJsonObject{
			{ u"tag"_q, u"bal"_q },
			{ u"selector"_q, QJsonArray{ u"px-"_q } },
			{ u"strategy"_q, QJsonObject{ { u"type"_q, u"leastPing"_q } } },
		} });
		routing.insert(u"rules"_q, QJsonArray{ QJsonObject{
			{ u"type"_q, u"field"_q },
			{ u"inboundTag"_q, QJsonArray{ u"in"_q } },
			{ u"balancerTag"_q, u"bal"_q },
		} });
		result.insert(u"observatory"_q, QJsonObject{
			{ u"subjectSelector"_q, QJsonArray{ u"px-"_q } },
			{ u"probeUrl"_q, u"https://www.gstatic.com/generate_204"_q },
			{ u"probeInterval"_q, u"3m"_q },
			{ u"enableConcurrency"_q, true },
		});
	} else {
		routing.insert(u"rules"_q, QJsonArray{ QJsonObject{
			{ u"type"_q, u"field"_q },
			{ u"inboundTag"_q, QJsonArray{ u"in"_q } },
			{ u"outboundTag"_q, u"px-0"_q },
		} });
	}
	result.insert(u"routing"_q, routing);
	return result;
}

bool Bypass::startXray() {
	if (_xray && _xray->state() != QProcess::NotRunning && PortOpen(_port)) {
		return true;
	}
	stopXray();
	if (HelperExists()) {
		return startHelper();
	}
	const auto outbounds = profiles().value(u"xray"_q).toArray();
	if (outbounds.isEmpty()) {
		note(u"no xray profiles"_q);
		return false;
	}
#ifdef Q_OS_WIN
	const auto bin = ExeDir() + u"xray.exe"_q;
#else // Q_OS_WIN
	const auto bin = ExeDir() + u"xray"_q;
#endif // Q_OS_WIN
	if (!QFile::exists(bin)) {
		note(u"no xray core next to the executable: "_q + bin);
		return false;
	}
	choosePort();
	const auto cfg = writeConfig();
	_xray = new QProcess(this);
	_xray->setProgram(bin);
	_xray->setArguments({ u"run"_q, u"-c"_q, cfg });
	_xray->setWorkingDirectory(StateDir());
	_xray->setProcessChannelMode(QProcess::MergedChannels);
	QObject::connect(_xray, &QProcess::readyRead, [=] {
		while (_xray && _xray->canReadLine()) {
			note(u"xray: "_q + QString::fromUtf8(_xray->readLine()).trimmed());
		}
	});
	_xray->start();
	if (!_xray->waitForStarted(5000)) {
		note(u"xray did not start: "_q + _xray->errorString());
		return false;
	}
	attachToJob();
	return waitForPort(u"xray"_q);
}

void Bypass::choosePort() {
	_port = _state.value(u"port"_q).toInt();
	if (_port && PortFree(_port)) {
		return;
	} else if (_port) {
		note(u"the port %1 is taken, choosing another one"_q.arg(_port));
	}
	for (auto i = 0; i != 20; ++i) {
		// below the ranges the systems give to outgoing connections
		_port = 20000 + int(QRandomGenerator::system()->bounded(12000));
		if (PortFree(_port)) {
			break;
		}
	}
	_state.insert(u"port"_q, _port);
	save();
}

// xray.json with the servers of the subscription; empty — there are none
QString Bypass::writeConfig() {
	const auto cfg = StateDir() + u"xray.json"_q;
	const auto outbounds = profiles().value(u"xray"_q).toArray();
	if (outbounds.isEmpty()) {
		QFile::remove(cfg);
		_fallbackSent = QString();
		return QString();
	}
	const auto json = config(outbounds);
	WriteJson(cfg, json);
	QFile::setPermissions(cfg, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
	_fallbackSent = QString::fromUtf8(QJsonDocument(json).toJson(QJsonDocument::Compact));
	return cfg;
}

void Bypass::attachToJob() {
#ifdef Q_OS_WIN
	// the core dies with us even after a crash: a job object closed with the last handle
	if (!_job) {
		_job = CreateJobObjectW(nullptr, nullptr);
		auto info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
		info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
		SetInformationJobObject(_job, JobObjectExtendedLimitInformation, &info, sizeof(info));
	}
	if (const auto process = OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, DWORD(_xray->processId()))) {
		AssignProcessToJobObject(_job, process);
		CloseHandle(process);
	}
#endif // Q_OS_WIN
}

bool Bypass::waitForPort(const QString &what) {
	for (auto i = 0; i != 40; ++i) {
		if (PortOpen(_port)) {
			note(u"%1 up on %2, outbounds %3"_q.arg(what).arg(_port).arg(profiles().value(u"xray"_q).toArray().size()));
			return true;
		}
		if (_xray->state() == QProcess::NotRunning) {
			break;
		}
		_xray->waitForFinished(100);
	}
	note(what + u" did not open its port"_q);
	_state.remove(u"port"_q); // whatever it was, the next try is with another port
	save();
	return false;
}

bool Bypass::startHelper() {
	choosePort();
	const auto fallback = writeConfig();
	_xray = new QProcess(this);
	_helper = true;
	_pick = Pick();
	_pick.picking = true;
	_xray->setProgram(HelperPath());
	_xray->setArguments({ u"auto"_q });
	_xray->setWorkingDirectory(StateDir());
	QObject::connect(_xray, &QProcess::readyReadStandardOutput, [=] {
		// a line may stop the process (a sign-out in the cabinet): _xray is looked at every time
		while (_xray && _helper && _xray->canReadLine()) {
			helperSaid(QJsonDocument::fromJson(_xray->readLine()).object());
		}
	});
	QObject::connect(_xray, &QProcess::readyReadStandardError, [=] {
		if (_xray) {
			const auto text = QString::fromUtf8(_xray->readAllStandardError()).trimmed();
			if (!text.isEmpty()) {
				note(u"auto-pick: "_q + text);
			}
		}
	});
	_xray->start();
	if (!_xray->waitForStarted(5000)) {
		note(u"auto-pick did not start: "_q + _xray->errorString());
		return false;
	}
	attachToJob();
	tell({
		{ u"cmd"_q, u"start"_q },
		{ u"port"_q, _port },
		{ u"user"_q, _user },
		{ u"pass"_q, _pass },
		{ u"dir"_q, QDir::toNativeSeparators(QDir(StateDir()).absolutePath()) },
		{ u"catalog"_q, QDir::toNativeSeparators(QFileInfo(CatalogPath()).absoluteFilePath()) },
		{ u"fallback"_q, fallback.isEmpty() ? QString() : QDir::toNativeSeparators(QFileInfo(fallback).absoluteFilePath()) },
		{ u"net"_q, u"ethernet"_q }, // a computer: the servers for mobile networks are not needed
		{ u"watch"_q, true }, // the helper notices a change of the network itself
	});
	return waitForPort(u"auto-pick"_q);
}

void Bypass::tell(const QJsonObject &command) {
	if (_xray && _helper && _xray->state() == QProcess::Running) {
		_xray->write(QJsonDocument(command).toJson(QJsonDocument::Compact) + '\n');
	}
}

void Bypass::helperSaid(const QJsonObject &e) {
	const auto ev = e.value(u"ev"_q).toString();
	const auto name = e.value(u"name"_q).toString();
	const auto why = e.value(u"why"_q).toString();
	if (ev == u"hello"_q) {
		note(u"auto-pick: helper %1, catalogue keys %2"_q.arg(e.value(u"ver"_q).toString(), e.value(u"keys"_q).toString()));
	} else if (ev == u"stage"_q) {
		_pick.stage = e.value(u"stage"_q).toString();
		_pick.picking = true;
		if (_pick.stage != u"ping"_q) {
			note(u"auto-pick: %1 %2 %3"_q.arg(_pick.stage).arg(e.value(u"total"_q).toInt()).arg(name));
		}
	} else if (ev == u"ready"_q) {
		const auto kept = e.value(u"kept"_q).toBool();
		_pick.ready = true;
		_pick.picking = _pick.kept = false;
		_pick.stage = _pick.why = QString();
		_pick.via = e.value(u"via"_q).toString();
		_pick.name = name;
		_pick.ms = qint64(e.value(u"ms"_q).toDouble());
		_pick.kbps = qint64(e.value(u"kbps"_q).toDouble(kept ? double(_pick.kbps) : 0.));
		_pick.readyAt = crl::now();
		_pick.strayedSince = 0;
		note(u"auto-pick: ready, %1 %2, %3 ms, %4 kbit/s%5"_q.arg(_pick.via, name).arg(_pick.ms).arg(_pick.kbps).arg(kept ? u", kept"_q : QString()));
		if (_active && !_ourVpn && !userProxyInUse()) {
			_connectingSince = (_lastState == MTP::ConnectedState) ? 0 : crl::now();
			// also back from an MTProto proxy, where the rotation of Telegram went while there was no server
			if (!ourProxyCurrent() || Core::App().settings().proxy().selected() != localProxy()) {
				useTelegramProxy(localProxy());
			}
		}
	} else if (ev == u"keep"_q) {
		_pick.picking = false;
		_pick.kept = true;
		_pick.stage = QString();
		note(u"auto-pick: no other server (%1)"_q.arg(why));
	} else if (ev == u"fail"_q) {
		_pick.ready = _pick.picking = false;
		_pick.stage = QString();
		_pick.why = why;
		note(u"auto-pick: failed, "_q + why);
		if (_active && !_ourVpn && ourProxyCurrent()) {
			for (const auto &proxy : Core::App().settings().proxy().list()) {
				if (ourMtproto(proxy)) {
					useTelegramProxy(MTP::ProxyData(proxy));
					break;
				}
			}
		}
	} else if (ev == u"catalog"_q) {
		note(u"auto-pick: catalogue needed (%1)"_q.arg(why));
		RefreshCatalog(true);
	} else if (ev == u"log"_q) {
		note(u"auto-pick: "_q + e.value(u"text"_q).toString());
	}
	updateStatus();
}

// Telegram cannot connect through a server that was ready, or its rotation has left our port: ask the helper to look.
void Bypass::watchStuck() {
	const auto now = crl::now();
	if (ourProxyCurrent()) {
		_pick.strayedSince = 0;
	} else if (!_pick.strayedSince) {
		_pick.strayedSince = now;
	}
	if (!_pick.ready
		|| _pick.picking
		|| now - _pick.readyAt < kStuck
		|| (_pick.stuckAt && now - _pick.stuckAt < kStuckPause)) {
		return;
	}
	if ((_connectingSince && now - _connectingSince >= kStuck)
		|| (_pick.strayedSince && now - _pick.strayedSince >= kStuck)) {
		_pick.stuckAt = now;
		note(u"auto-pick: Telegram is stuck, asking about the server"_q);
		tell({ { u"cmd"_q, u"stuck"_q } });
	}
}

bool Bypass::changeServer() {
	if (!_active || !_helper || !_xray) {
		return false;
	} else if (!_pick.picking) {
		note(u"change the server"_q);
		_pick.picking = true;
		_pick.kept = false;
		tell({ { u"cmd"_q, u"change"_q } });
		updateStatus();
	}
	return true;
}

void Bypass::catalogUpdated() {
	tell({ { u"cmd"_q, u"catalog"_q } });
	if (!_active && _mode == BypassMode::Always) {
		enable(u"the catalogue arrived"_q);
	}
}

bool Bypass::catalogNeeded() const {
	return _active
		|| _mode == BypassMode::Always
		|| qint64(_state.value(u"need_until"_q).toDouble()) > QDateTime::currentMSecsSinceEpoch();
}

QString Bypass::pickLine() const {
	if (_pick.ready) {
		const auto line = (_pick.via == u"fallback"_q)
			? T("серверы подписки", "servers of the subscription")
			: (_pick.name + (_pick.ms > 0 ? u" · %1 "_q.arg(_pick.ms) + T("мс", "ms") : QString()));
		return line + (_pick.picking
			? T(" · подбираем другой…", " · picking another…")
			: _pick.kept
			? T(" · другого рабочего нет", " · no other working one")
			: QString());
	} else if (_pick.picking || _pick.why.isEmpty()) {
		return (_pick.stage == u"offline"_q)
			? T("ждём интернет", "waiting for the internet")
			: T("подбираем…", "picking…");
	}
	return (_pick.why == u"no_catalog"_q)
		? T("список серверов ещё не загружен", "the list of servers is not downloaded yet")
		: (_pick.why == u"old_app"_q)
		? T("обновите программу", "update the program")
		: (_pick.why == u"network"_q)
		? T("ни один не отвечает — проверьте интернет", "none answers — check the internet")
		: T("рабочий не нашёлся, скоро попробуем снова", "none works, trying again soon");
}

void Bypass::stopXray() {
	if (const auto xray = base::take(_xray)) {
		xray->disconnect();
		xray->kill();
		xray->waitForFinished(2000);
		xray->deleteLater();
	}
	_helper = false;
	_pick = Pick();
}

void Bypass::updateStatus() {
	const auto m = (_mode == BypassMode::Always)
		? T("всегда", "always")
		: (_mode == BypassMode::Off)
		? T("выключен", "off")
		: T("авто", "auto");
	_status = m + u" · "_q + (_ourVpn
		? T("включён наш VPN — Telegram идёт через него", "our VPN is on — Telegram goes through it")
		: _active
		? T("сейчас через наши серверы", "now via our servers")
		: T("сейчас напрямую", "now direct"));
	_server = _ourVpn
		? T("включён наш VPN", "our VPN is on")
		: (_active && _helper)
		? pickLine()
		: _active
		? T("подбираем…", "picking…")
		: !SignedIn()
		? T("нужен вход в аккаунт", "sign in to the account first")
		: (_mode == BypassMode::Off)
		? T("обход выключен", "the bypass is off")
		: T("не нужен — Telegram идёт напрямую", "not needed — Telegram goes directly");
}


// ---------------------------------------------------------------- CloudVPN account (the bypass is part of the subscription)

constexpr auto kTestApiId = 17349; // Telegram Desktop's public development key: CI builds only

crl::time ProbeEvery() { // half an hour; the check on the runner does not wait for it
	static const auto result = [] {
		const auto ci = qEnvironmentVariableIntValue("TGX_CI_PROBE");
		return (ci > 0 && GetBrand().apiId == kTestApiId) ? crl::time(ci) : kProbeEvery;
	}();
	return result;
}

// The accounts the bypass can come from: CloudVPN (cabinet.zjd.uk) or, in the Vice line, a choice of Vice VPN (vice.zjd.uk)
// and CloudVPN. A token goes only to the addresses of its own account.
enum class Service {
	Cloud,
	Vice,
};

std::vector<Service> Services() {
	return IsVice()
		? std::vector<Service>{ Service::Vice, Service::Cloud }
		: std::vector<Service>{ Service::Cloud };
}

// Windows (DPAPI) sometimes does not give the key for a while, mostly right after the start of the computer. Pauses between the
// attempts: a few quick ones, then 3 s, 6 s … 5 min.
constexpr auto kKeysQuick = 3;

crl::time KeysPause(int attempt) {
	constexpr auto kQuick = std::array<crl::time, kKeysQuick>{ 200, 500, 1000 };
	return (attempt < kKeysQuick)
		? kQuick[attempt]
		: std::min(crl::time(3000) << std::min(attempt - kKeysQuick, 7), crl::time(5 * 60 * 1000));
}

// Does DPAPI answer at all: a trial with a value of its own.
bool KeysAlive() {
	const auto value = QByteArray("probe");
	return Unprotect(Protect(value)) == value;
}

QString ServiceId(Service service) {
	return (service == Service::Vice) ? u"vice"_q : u"cloud"_q;
}

QString ServiceName(Service service) {
	return (service == Service::Vice) ? u"Vice VPN"_q : u"CloudVPN"_q;
}

QString ServiceOrigin(Service service) {
	return QString::fromLatin1((service == Service::Vice) ? kAccountVice : kAccountCloud);
}

// The mirror of CloudVPN is reachable through the Russian relay.
QStringList Origins(Service service) {
	const auto key = (service == Service::Vice) ? u"test_origin_vice"_q : u"test_origin"_q;
	const auto test = GetBrand().json.value(key).toString();
	if (!test.isEmpty() && GetBrand().apiId == kTestApiId) {
		return { test };
	}
	return (service == Service::Vice)
		? QStringList{ QString::fromLatin1(kAccountVice) }
		: QStringList{ QString::fromLatin1(kAccountCloud), QString::fromLatin1(kAccountCloudMirror) };
}

const auto kCatalog = QString::fromLatin1("/cabinet/app/companion-sub");

// One session at a time, its account is written next to it. The account changes only through a sign-out, which leaves
// nothing of the former one: no token, no servers. A key that Windows does not give is not a sign-out: the file stays as it
// is and the program asks again by itself.
class Account final : public QObject {
public:
	static Account &Instance() {
		static auto result = new Account();
		return *result;
	}
	bool loggedIn() const {
		return !_refresh.isEmpty() || !_sealed.isEmpty();
	}
	Service service() const {
		return _service;
	}
	rpl::producer<QString> statusValue() const {
		return _status.value();
	}
	void load() {
		_keys.setCallback([=] { askKeys(); });
		const auto o = ReadJson(path());
		const auto box = QByteArray::fromBase64(o.value(u"refresh_protected"_q).toString().toLatin1());
		const auto plain = o.value(u"refresh"_q).toString(); // version 0.1.0 and Linux
		_refresh = box.isEmpty() ? plain : QString::fromUtf8(Unprotect(box));
		_service = (o.value(u"account"_q).toString() == u"vice"_q) ? Service::Vice : Service::Cloud;
		_name = o.value(u"name"_q).toString();
		if (!box.isEmpty() && _refresh.isEmpty()) {
			LOG(("Tgx: account: Windows does not open the saved session yet"));
			_sealed = box;
			keysLater();
		}
#ifdef Q_OS_WIN
		if (!plain.isEmpty()) {
			save(); // protected from now on
		}
#endif // Q_OS_WIN
		updateStatus();
		Bypass::Instance().notifyStatus();
		_timer.setCallback([=] { fetchProfile(nullptr); fetchCatalog(false); });
		_timer.callEach(6 * 3600 * 1000);
		if (loggedIn()) {
			fetchProfile(nullptr);
			fetchCatalog(false);
		}
	}
	// The sealed catalogue of the auto-pick (about 2 MB), saved as it came — only the helper opens it. Fresh while the bypass
	// is on or was needed lately, otherwise once in two days: it has to be there when the direct connection stops.
	void fetchCatalog(bool force) {
		const auto limit = Bypass::Instance().catalogNeeded() ? kCatalogFresh : kCatalogIdle;
		const auto now = crl::now();
		if (!HelperExists()
			|| !loggedIn()
			|| (!force && CatalogAge() < limit)
			|| (_catalogAsked && now - _catalogAsked < 60 * 1000)) {
			return;
		}
		_catalogAsked = now;
		const auto gen = _gen;
		withAccess([=](QString access) {
			if (gen != _gen) {
				return;
			} else if (access.isEmpty()) {
				catalogLater(gen);
				return;
			}
			request(_service, u"GET"_q, kCatalog, QByteArray(), access, [=](int code, QByteArray body) {
				if (gen != _gen) {
					return; // signed out or another account meanwhile: this catalogue is not kept
				} else if (!code) {
					catalogLater(gen);
				}
				const auto o = QJsonDocument::fromJson(body).object();
				if (code != 200 || !o.value(u"body"_q).toString().startsWith(u"cvx1:"_q)) {
					LOG(("Tgx: catalogue: %1 %2").arg(code).arg(o.value(u"error"_q).toString()));
					return;
				}
				auto f = QSaveFile(CatalogPath());
				if (!f.open(QIODevice::WriteOnly) || f.write(body) != body.size() || !f.commit()) {
					LOG(("Tgx: catalogue: not saved"));
					return;
				}
				LOG(("Tgx: catalogue: saved"));
				Bypass::Instance().catalogUpdated();
			});
		});
	}
	void logout() {
		++_run;
		forget();
	}
	// no callbacks after cancelLogin()
	void startLogin(Service service, Fn<void(QString code, QString url, QString telegram)> onCode, Fn<void(bool ok, QString error)> onDone) {
		const auto run = ++_run;
		request(service, u"POST"_q, u"/cabinet/auth/device/request"_q, QByteArray("{}"), QString(), [=](int code, QByteArray body) {
			if (_run != run) {
				return;
			}
			const auto d = QJsonDocument::fromJson(body).object();
			if (code != 200 || d.value(u"token"_q).toString().isEmpty()) {
				onDone(false, T("Кабинет не отвечает", "The cabinet does not answer"));
				return;
			}
			onCode(d.value(u"user_code"_q).toString(), d.value(u"verification_url"_q).toString(), d.value(u"telegram_url"_q).toString());
			poll(run, service, d.value(u"token"_q).toString(), crl::now() + d.value(u"expires_in"_q).toInt(600) * crl::time(1000), onDone);
		});
	}
	void cancelLogin() {
		++_run;
	}
	void fetchProfile(Fn<void(QString error)> done) {
		const auto gen = _gen;
		const auto service = _service;
		withAccess([=](QString access) {
			if (gen != _gen) {
				return; // signed out or another account meanwhile
			} else if (access.isEmpty()) {
				if (done) done(T("Войдите в аккаунт ", "Sign in to ") + ServiceName(service));
				return;
			}
			request(service, u"GET"_q, u"/cabinet/app/talk-profile"_q, QByteArray(), access, [=](int code, QByteArray body) {
				if (gen != _gen) {
					return; // these servers are not used
				}
				auto error = QString();
				if (code == 200 && QJsonDocument::fromJson(body).object().contains(u"xray"_q)) {
					auto f = QFile(StateDir() + u"profiles.json"_q);
					if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
						f.write(body);
						f.close();
					}
					LOG(("Tgx: profiles from the account: %1 xray").arg(QJsonDocument::fromJson(body).object().value(u"xray"_q).toArray().size()));
					Bypass::Instance().profilesUpdated();
				} else {
					const auto e = QJsonDocument::fromJson(body).object().value(u"error"_q).toString();
					error = (e == u"no_device"_q)
						? T("Сначала подключитесь к VPN на любом устройстве — связь идёт через серверы вашей подписки ", "Connect the VPN on any device first: ") + ServiceName(service)
						: (e == u"subscription_inactive"_q || e == u"no_subscription"_q)
						? T("Подписка не активна — стабильная связь входит в подписку ", "The subscription is not active: ") + ServiceName(service)
						: T("Кабинет ответил ", "The cabinet answered ") + QString::number(code);
					LOG(("Tgx: profiles: %1").arg(error));
				}
				updateStatus();
				if (done) done(error);
			});
		});
	}

private:
	Account() {
		_aside.setProxyFactory(new SystemProxies());
	}

	// no connection (the computer has just started): not in six hours, but as soon as there may be one
	void catalogLater(int gen) {
		if (_catalogLater) {
			return;
		}
		_catalogLater = true;
		base::call_delayed(5 * 60 * 1000, this, [=] {
			_catalogLater = false;
			if (gen == _gen) {
				fetchCatalog(false);
			}
		});
	}
	static QString path() {
		return StateDir() + u"account.json"_q;
	}
	void forget() {
		++_gen;
		_refresh = _access = _name = QString();
		_sealed.clear();
		_lost = _unsaved = false;
		_keys.cancel();
		for (const auto &old : QDir(StateDir()).entryList({ u"account.json.old-*"_q }, QDir::Files)) {
			QFile::remove(StateDir() + old);
		}
		QFile::remove(path());
		QFile::remove(StateDir() + u"profiles.json"_q);
		_catalogAsked = 0;
		Bypass::Instance().profilesUpdated(true);
		updateStatus();
	}
	void save() {
		auto o = QJsonObject{ { u"account"_q, ServiceId(_service) }, { u"name"_q, _name } };
#ifdef Q_OS_WIN
		const auto box = Protect(_refresh.toUtf8());
		if (box.isEmpty()) { // the file stays as it was: the former token in it works till the end of its term
			LOG(("Tgx: account: the session could not be protected, it will be written later"));
			_unsaved = true;
			keysLater();
			return;
		}
		_unsaved = false;
		if (_lost || !_sealed.isEmpty()) { // a new sign-in over a session that Windows has not opened: that one is put aside
			QFile::rename(path(), path() + u".old-"_q + QString::number(QDateTime::currentMSecsSinceEpoch()));
			_sealed.clear();
			_lost = false;
		}
		o.insert(u"refresh_protected"_q, QString::fromLatin1(box.toBase64()));
#else // Q_OS_WIN
		o.insert(u"refresh"_q, _refresh);
#endif // Q_OS_WIN
		WriteJson(path(), o);
		QFile::setPermissions(path(), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
	}
	void keysLater() {
		if (!_keys.isActive()) {
			_keys.callOnce(KeysPause(_keysAsked++));
		}
	}
	void askKeys() {
		if (_refresh.isEmpty() && !_sealed.isEmpty()) {
			openSealed();
		}
		if (_unsaved) {
			save();
			if (!_unsaved) {
				LOG(("Tgx: account: the session is written"));
				updateStatus();
			}
		}
		if (_unsaved || !_sealed.isEmpty()) {
			keysLater();
		} else {
			_keysAsked = 0;
		}
	}
	void openSealed() {
		// alive, but exactly this value does not open (another Windows account, a reset password) — it never will
		const auto lost = (_keysAsked > kKeysQuick) && KeysAlive();
		const auto plain = Unprotect(_sealed);
		if (!plain.isEmpty()) {
			LOG(("Tgx: account: Windows has opened the saved session"));
			_refresh = QString::fromUtf8(plain);
			_sealed.clear();
			updateStatus();
			fetchProfile(nullptr);
			_catalogAsked = 0; // asked in vain while there was no session
			fetchCatalog(false);
		} else if (lost) {
			LOG(("Tgx: account: the saved session is not readable on this Windows account"));
			_sealed.clear();
			_lost = true;
			updateStatus();
			Bypass::Instance().profilesUpdated(); // it does not wait for a catalogue that will not come
		}
	}
	void apply(const QJsonObject &a) {
		if (!a.value(u"refresh_token"_q).toString().isEmpty()) {
			_refresh = a.value(u"refresh_token"_q).toString();
		}
		_access = a.value(u"access_token"_q).toString();
		_accessUntil = crl::now() + (a.value(u"expires_in"_q).toInt(900) - 60) * crl::time(1000);
		const auto user = a.value(u"user"_q).toObject();
		if (!user.isEmpty()) {
			_name = user.value(u"first_name"_q).toString(user.value(u"username"_q).toString());
		}
		save();
	}
	void withAccess(Fn<void(QString)> then) {
		if (!_access.isEmpty() && crl::now() < _accessUntil) {
			then(_access);
			return;
		}
		if (_refresh.isEmpty()) {
			then(QString());
			return;
		}
		// the refresh token changes with every use: a second request with the same one would be a sign-out
		if (_refreshing == _gen + 1) {
			_waiting.push_back(std::move(then));
			return;
		}
		_refreshing = _gen + 1;
		_waiting.clear(); // these were waiting for a session that is gone
		_waiting.push_back(std::move(then));
		const auto gen = _gen;
		const auto body = QJsonDocument(QJsonObject{ { u"refresh_token"_q, _refresh }, { u"rotate"_q, true } }).toJson(QJsonDocument::Compact);
		request(_service, u"POST"_q, u"/cabinet/auth/refresh"_q, body, QString(), [=](int code, QByteArray answer) {
			if (gen != _gen) {
				return; // signed out or another account meanwhile: nothing of it is kept
			}
			_refreshing = 0;
			const auto waiting = base::take(_waiting);
			if (code == 200) {
				apply(QJsonDocument::fromJson(answer).object());
			} else if (code == 401) { // signed out in the cabinet; no connection or its fault is not a sign-out
				forget();
			}
			const auto access = (code == 200) ? _access : QString();
			for (const auto &one : waiting) {
				one(access);
			}
		});
	}
	void poll(int run, Service service, QString token, crl::time until, Fn<void(bool, QString)> onDone) {
		if (_run != run) {
			return;
		} else if (crl::now() > until) {
			onDone(false, T("Код устарел, попробуйте ещё раз", "The code expired, try again"));
			return;
		}
		base::call_delayed(2000, this, [=] {
			if (_run != run) {
				return;
			}
			const auto body = QJsonDocument(QJsonObject{ { u"token"_q, token } }).toJson(QJsonDocument::Compact);
			request(service, u"POST"_q, u"/cabinet/auth/deeplink/poll"_q, body, QString(), [=](int code, QByteArray answer) {
				if (_run != run) {
					return; // cancelled meanwhile: the new session is not kept
				} else if (code == 200) {
					++_gen;
					_refresh = _access = _name = QString();
					_service = service;
					apply(QJsonDocument::fromJson(answer).object());
					LOG(("Tgx: sign-in: done (%1)").arg(ServiceId(service)));
					updateStatus();
					_catalogAsked = 0;
					fetchProfile([=](QString error) { onDone(true, error); fetchCatalog(true); });
				} else if (code == 410) {
					onDone(false, T("Код устарел, попробуйте ещё раз", "The code expired, try again"));
				} else {
					poll(run, service, token, until, onDone);
				}
			});
		});
	}
	// Every address past our bypass, then every address through it; what has worked last time is the first.
	void request(Service service, QString method, QString path, QByteArray body, QString bearer, Fn<void(int, QByteArray)> done, int attempt = 0) {
		const auto origins = Origins(service);
		const auto count = int(origins.size());
		const auto ours = Bypass::Instance().appProxyOurs();
		const auto second = (attempt >= count);
		const auto aside = ours && (second == _throughBypass);
		auto req = QNetworkRequest(QUrl(origins[attempt % count] + u"/api"_q + path));
		req.setHeader(QNetworkRequest::ContentTypeHeader, u"application/json"_q);
		req.setRawHeader("User-Agent", (GetBrand().name + u" Windows"_q).toUtf8());
		req.setRawHeader("x-device-os", "Windows");
		// a token never follows a redirect to another address
		req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
		if (!bearer.isEmpty()) {
			req.setRawHeader("Authorization", "Bearer " + bearer.toUtf8());
		}
		if (path == kCatalog) {
			req.setRawHeader("X-Cv-Caps", "cvx1");
			req.setRawHeader("X-Cv-Brand", ServiceId(service).toUtf8());
		}
		req.setTransferTimeout(20000);
		auto &net = aside ? _aside : _net;
		const auto reply = (method == u"GET"_q) ? net.get(req) : net.post(req, body);
		QObject::connect(reply, &QNetworkReply::finished, this, [=] {
			reply->deleteLater();
			const auto code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
			// an answer with a fault of the server is the same whichever way it is asked
			const auto limit = (ours && (second || !code)) ? (2 * count) : count;
			if ((code == 0 || code >= 500) && attempt + 1 < limit) {
				request(service, method, path, body, bearer, done, attempt + 1);
				return;
			} else if (ours && code) {
				_throughBypass = !aside;
			}
			done(code, reply->readAll());
		});
	}
	void updateStatus() {
		_status = (_refresh.isEmpty() && !_sealed.isEmpty())
			? (ServiceName(_service) + u" · "_q + T("вход сохранён, но Windows пока не отдаёт ключ. Программа попробует снова сама", "the sign-in is saved, but Windows does not give the key yet. The app will try again by itself"))
			: (_lost && !loggedIn())
			? T("Windows больше не открывает сохранённый вход — войдите снова", "Windows can no longer open the saved sign-in — please sign in again")
			: loggedIn()
			? (ServiceName(_service) + u" · "_q + (_name.isEmpty() ? T("вход выполнен", "signed in") : _name)
				+ (_unsaved ? T(" · вход пока не записан: Windows не отдаёт ключ", " · the sign-in is not written yet: Windows does not give the key") : QString()))
			: T("не выполнен — стабильная связь входит в подписку", "not signed in — the stable connection is part of the subscription");
	}

	QNetworkAccessManager _net; // the proxy of the application
	QNetworkAccessManager _aside; // past our bypass
	bool _throughBypass = false; // the way that has answered last time
	Service _service = Service::Cloud;
	QString _refresh, _access, _name;
	QByteArray _sealed; // the saved session while Windows does not open it
	bool _lost = false; // the file keeps a session that will not open any more
	bool _unsaved = false; // the session is newer than the one in the file
	int _keysAsked = 0;
	base::Timer _keys;
	crl::time _accessUntil = 0;
	int _run = 0;
	int _gen = 0; // grows with every sign-in and sign-out
	crl::time _catalogAsked = 0;
	bool _catalogLater = false;
	int _refreshing = 0; // _gen + 1 while the session is being refreshed
	std::vector<Fn<void(QString)>> _waiting; // for that refresh
	base::Timer _timer;
	rpl::variable<QString> _status;

};

bool SignedIn() {
	return Account::Instance().loggedIn();
}

void RefreshCatalog(bool force) {
	Account::Instance().fetchCatalog(force);
}

// ---------------------------------------------------------------- in-app update: the installer is downloaded here (resume,
// three mirrors), its sha256 is checked against downloads.json, then it runs silently and opens the program again

// The entry of the download list carries our signature (field dsig): the list sits in a bucket and on GitHub, and whoever gets
// to them could swap the installer together with its sha256 next to it. Ed25519 over the same message as the other programs
// (cloudvpn-design/go/dlsign): the signature is bound to the product, version, flavor and file name. CI builds (the public
// test API key) also accept the check's own key from talk.json «test_dlsign_key»; a release build knows only ours.
constexpr auto kDownloadKey = "PmNMCGPJJmrmpD4Dhi0ETkIwiGc5Bu4ZDo+ppEdFM6Y=";

bool Ed25519Valid(const QByteArray &key, const QByteArray &message, const QByteArray &signature) {
	if (key.size() != 32 || signature.size() != 64) {
		return false;
	}
	const auto pkey = EVP_PKEY_new_raw_public_key(EVP_PKEY_ED25519, nullptr, reinterpret_cast<const unsigned char*>(key.constData()), key.size());
	if (!pkey) {
		return false;
	}
	const auto ctx = EVP_MD_CTX_new();
	const auto ok = ctx
		&& EVP_DigestVerifyInit(ctx, nullptr, nullptr, nullptr, pkey) == 1
		&& EVP_DigestVerify(
			ctx,
			reinterpret_cast<const unsigned char*>(signature.constData()),
			signature.size(),
			reinterpret_cast<const unsigned char*>(message.constData()),
			message.size()) == 1;
	EVP_MD_CTX_free(ctx);
	EVP_PKEY_free(pkey);
	return ok;
}

bool DownloadSigned(const QString &product, const QString &version, const QString &flavor, const QString &name, const QString &sha, qint64 size, const QString &dsig) {
	if (!QRegularExpression(u"^[0-9a-fA-F]{64}$"_q).match(sha).hasMatch() || size <= 0) {
		return false;
	}
	for (const auto &field : { product, version, flavor, name }) {   // a line break inside a field would shift the fields
		if (field.isEmpty() || field.contains('\n') || field.contains('\r')) {
			return false;
		}
	}
	const auto message = QStringList{ u"cloudvpn-download/1"_q, product, version, flavor, name, sha.toLower(), QString::number(size) }.join('\n').toUtf8();
	const auto signature = QByteArray::fromBase64(dsig.trimmed().toLatin1());
	auto keys = QStringList{ QString::fromLatin1(kDownloadKey) };
	if (TestBuild()) {
		keys.push_back(GetBrand().json.value(u"test_dlsign_key"_q).toString());
	}
	for (const auto &key : keys) {
		if (!key.isEmpty() && Ed25519Valid(QByteArray::fromBase64(key.toLatin1()), message, signature)) {
			return true;
		}
	}
	return false;
}

class UpdateDownload final : public QObject {
public:
	UpdateDownload(QStringList urls, QString name, QString sha256)
	: _urls(std::move(urls))
	, _path(StateDir() + u"update/"_q + name)
	, _sha256(sha256.toLower()) {
		QDir().mkpath(StateDir() + u"update/"_q);
		_aside.setProxyFactory(new SystemProxies());
	}
	void start() {
		next();
	}

private:
	void next() {
		if (_index >= _urls.size()) {
			finish(T("Не удалось скачать обновление. Его можно взять на странице загрузок.", "Could not download the update. You can get it on the download page."));
			return;
		}
		_part.setFileName(_path + u".part"_q);
		if (!_part.open(QIODevice::ReadWrite)) {
			finish(T("Нет места для обновления", "No room for the update"));
			return;
		}
		_part.seek(_part.size());
		const auto have = _part.size();
		auto req = QNetworkRequest(QUrl(_urls[_index]));
		req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
		req.setTransferTimeout(60000);
		if (have > 0) {
			req.setRawHeader("Range", "bytes=" + QByteArray::number(have) + "-");
		}
		// through our bypass, the next try past it: it may be the update that repairs the bypass
		_reply = ((_tries % 2) && Bypass::Instance().appProxyOurs()) ? _aside.get(req) : _net.get(req);
		QObject::connect(_reply, &QNetworkReply::readyRead, this, [=] {
			const auto code = _reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
			if (code == 200 && _part.size() > 0 && have > 0 && !_restarted) {
				_restarted = true;   // the server ignored Range: start over
				_part.resize(0);
			}
			_part.write(_reply->readAll());
		});
		QObject::connect(_reply, &QNetworkReply::finished, this, [=] {
			const auto code = _reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
			const auto ok = (_reply->error() == QNetworkReply::NoError) || code == 416;
			_reply->deleteLater();
			_part.close();
			_restarted = false;
			if (!ok) {
				if (_tries++ < 4) {
					base::call_delayed(3000, this, [=] { next(); });
				} else {
					_tries = 0;
					++_index;
					next();
				}
				return;
			}
			auto file = QFile(_path + u".part"_q);
			auto hash = QCryptographicHash(QCryptographicHash::Sha256);
			if (file.open(QIODevice::ReadOnly)) {
				hash.addData(&file);
				file.close();
			}
			if (!_sha256.isEmpty() && QString::fromLatin1(hash.result().toHex()) == _sha256) {   // signed together with the entry
				QFile::remove(_path);
				QFile::rename(_path + u".part"_q, _path);
				install();
			} else {
				LOG(("Tgx: update sha256 mismatch from %1").arg(_urls[_index]));
				QFile::remove(_path + u".part"_q);
				++_index;
				next();
			}
		});
	}
	void install() {
		LOG(("Tgx: update downloaded: %1").arg(_path));
#ifdef Q_OS_WIN
		const auto path = QDir::toNativeSeparators(_path).toStdWString();
		const auto result = reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"runas", path.c_str(), L"/S /RUN", nullptr, SW_SHOWNORMAL));
		if (result <= 32) {
			finish(T("Установка отменена", "The installation was cancelled"));
			return;
		}
		LOG(("Tgx: update installer started"));
		Core::Quit();
#else // Q_OS_WIN
		File::OpenUrl(u"file://"_q + _path);
#endif // Q_OS_WIN
		deleteLater();
	}
	void finish(QString text) {
		if (const auto window = Core::App().activePrimaryWindow()) {
			window->show(Ui::MakeInformBox(text));
		}
		deleteLater();
	}

	QNetworkAccessManager _net;
	QNetworkAccessManager _aside; // past our bypass
	QNetworkReply *_reply = nullptr;
	QStringList _urls;
	QString _path, _sha256;
	QFile _part;
	int _index = 0;
	int _tries = 0;
	bool _restarted = false;

};

void CheckUpdates(bool throughBypass = false) {
	const auto url = GetBrand().json.value(u"downloads"_q).toString(u"https://cabinet.zjd.uk/app/downloads.json"_q);
	const auto manager = new QNetworkAccessManager(qApp);
	const auto aside = !throughBypass && Bypass::Instance().appProxyOurs();
	if (aside) {
		manager->setProxyFactory(new SystemProxies());
	}
	auto req = QNetworkRequest(QUrl(url));
	req.setTransferTimeout(20000);
	const auto reply = manager->get(req);
	QObject::connect(reply, &QNetworkReply::finished, [=] {
		reply->deleteLater();
		manager->deleteLater();
		if (aside && reply->error() != QNetworkReply::NoError) {
			CheckUpdates(true);
			return;
		}
		const auto root = QJsonDocument::fromJson(reply->readAll()).object();
		const auto product = root.value(u"products"_q).toObject().value(GetBrand().product).toObject();
		const auto latest = product.value(u"version"_q).toString();
		const auto mine = GetBrand().json.value(u"version"_q).toString();
		LOG(("Tgx: update check: mine %1, latest %2").arg(mine).arg(latest));
		if (latest.isEmpty() || mine.isEmpty()) {
			return;
		}
		const auto a = latest.split('.'), b = mine.split('.');
		auto newer = false;
		for (auto i = 0; i != int(std::max(a.size(), b.size())); ++i) {
			const auto x = (i < a.size()) ? a[i].toInt() : 0;
			const auto y = (i < b.size()) ? b[i].toInt() : 0;
			if (x != y) {
				newer = (x > y);
				break;
			}
		}
		if (!newer) {
			return;
		}
		auto urls = QStringList();
		auto name = QString();
		auto sha = QString();
		auto signedEntry = false;
		for (const auto &v : product.value(u"files"_q).toArray()) {
			const auto f = v.toObject();
			if (f.value(u"name"_q).toString().endsWith(u".exe"_q)) {
				name = f.value(u"name"_q).toString();
				sha = f.value(u"sha256"_q).toString();
				signedEntry = DownloadSigned(
					GetBrand().product,
					latest,
					f.value(u"flavor"_q).toString(),
					name,
					sha,
					qint64(f.value(u"size"_q).toDouble()),
					f.value(u"dsig"_q).toString());
				for (const auto key : { u"bucket"_q, u"server"_q, u"github"_q }) {   // the RU mirror first
					const auto link = f.value(key).toString();
					if (!link.isEmpty()) {
						urls.push_back(link);
					}
				}
				break;
			}
		}
		if (urls.isEmpty() || !name.contains(QRegularExpression(u"^[A-Za-z0-9._-]+\\.exe$"_q))) {
			return;
		}
		if (!signedEntry) {   // not offered at all: such a file is neither downloaded nor run
			LOG(("Tgx: update %1 is not signed in the download list, skipped").arg(latest));
			return;
		}
#ifdef Q_OS_WIN
		if (qEnvironmentVariable("TGX_CI_AUTO_UPDATE") == u"1"_q) {   // the runner check cannot press our custom-drawn buttons
			(new UpdateDownload(urls, name, sha))->start();
			return;
		}
#endif // Q_OS_WIN
		if (const auto window = Core::App().activePrimaryWindow()) {
			window->show(Ui::MakeConfirmBox({
				.text = GetBrand().name + u" "_q + latest + u"\n\n"_q + product.value(u"notes"_q).toString()
					+ u"\n\n"_q + T("Программа сама скачает обновление и перезапустится.", "The program downloads the update itself and restarts."),
				.confirmed = [=](Fn<void()> close) {
					close();
#ifdef Q_OS_WIN
					(new UpdateDownload(urls, name, sha))->start();
#else // Q_OS_WIN
					File::OpenUrl(urls[0]);
#endif // Q_OS_WIN
				},
				.confirmText = T("Обновить", "Update"),
				.cancelText = T("Позже", "Later"),
				.title = T("Доступно обновление", "Update available"),
			}));
		}
	});
}

} // namespace

const Brand &GetBrand() {
	static const auto result = [] {
		auto b = Brand();
		// brand.json — line, name, theme (written by the shared installer kit on every install/update);
		// talk.json — api keys, bypass profiles, product (built on our side at release time, never in the repository)
		b.json = ReadJson(ExeDir() + QString::fromLatin1("brand.json"));
		const auto gram = ReadJson(ExeDir() + QString::fromLatin1("talk.json"));
		for (auto i = gram.begin(); i != gram.end(); ++i) {
			b.json.insert(i.key(), i.value());
		}
		b.line = (b.json.value(u"brand"_q).toString() == u"vice"_q) ? u"vice"_q : u"cloud"_q;
		b.name = b.json.value(u"name"_q).toString((b.line == u"vice"_q) ? u"Vice Talk"_q : u"Cloud Talk"_q);
		b.product = b.json.value(u"product"_q).toString((b.line == u"vice"_q) ? u"vice-talk-win"_q : u"talk-win"_q);
		b.apiId = b.json.value(u"api_id"_q).toInt();
		b.apiHash = b.json.value(u"api_hash"_q).toString();
		if (b.apiHash.size() != 32) {
			b.apiId = 0;
			b.apiHash = QString();
		}
		return b;
	}();
	return result;
}

bool IsVice() {
	return GetBrand().line == u"vice"_q;
}

bool Ru() {
	const auto l = QLocale::system().language();
	return l == QLocale::Russian || l == QLocale::Ukrainian || l == QLocale::Belarusian || l == QLocale::Kazakh;
}

QString T(const char *ru, const char *en) {
	return QString::fromUtf8(Ru() ? ru : en);
}

QString IntroAbout() {
	return T(
		"Неофициальный клиент Telegram от CloudVPN.\nСтабильный интернет везде — с нами работает всё.",
		"Unofficial Telegram client by CloudVPN.\nA stable connection everywhere — everything works with us.");
}

void PaintIntroLogo(QPainter &p, int left, int top, int width) {
	const auto size = style::ConvertScale(112);
	const auto ratio = style::DevicePixelRatio();
	static auto cached = QPixmap();
	static auto cachedKey = QString();
	if (cached.width() != size * ratio || cachedKey != IconKey()) {
		cachedKey = IconKey();
		auto image = Window::LogoNoMargin().scaled(
			size * ratio,
			size * ratio,
			Qt::IgnoreAspectRatio,
			Qt::SmoothTransformation);
		image.setDevicePixelRatio(ratio);
		cached = QPixmap::fromImage(std::move(image));
	}
	p.drawPixmap(left + (width - size) / 2, top, cached);
}

int ApiIdValue() {
	return GetBrand().apiId;
}

QString ApiHashValue() {
	return GetBrand().apiHash;
}

QString AppNameValue::utf16() const {
	return GetBrand().name;
}

QByteArray AppNameValue::utf8() const {
	return GetBrand().name.toUtf8();
}

const char *AppNameValue::data() const {
	static const auto result = GetBrand().name.toUtf8();
	return result.constData();
}

namespace {
void SignInForChecks();
void SyncShortcutIcons();
} // namespace

void Start() {
	if (!QFile::exists(StateDir() + u"bypass.json"_q)) {
		SkinsFreshInstall(); // Bypass writes it at the very first start
	}
	Bypass::Instance().start();
	// the person's shortcuts follow the New Year skins (also after an update or a change of the line)
	base::call_delayed(5000, qApp, [] { SyncShortcutIcons(); });
	Account::Instance().load();
	base::call_delayed(15000, qApp, [] { CheckUpdates(); });
	base::call_delayed(14000, qApp, [] { SignInForChecks(); });
}

void ConnectionStateChanged(int state) {
	Bypass::Instance().connectionState(state);
}

BypassMode GetBypassMode() {
	return Bypass::Instance().mode();
}

void SetBypassMode(BypassMode mode) {
	Bypass::Instance().setMode(mode);
}

std::vector<QString> BypassModeNames() {
	return {
		T("Автоматически (рекомендуется)", "Automatic (recommended)"),
		T("Всегда через наши серверы", "Always via our servers"),
		T("Выключен — только напрямую", "Off — direct only"),
	};
}

QString BypassTitle() {
	return T("Всегда на связи", "Always connected");
}

rpl::producer<QString> BypassStatusValue() {
	return Bypass::Instance().statusValue();
}

bool BypassActive() {
	return Bypass::Instance().active();
}

bool AutoPickAvailable() {
	return HelperExists();
}

QString ChangeServerTitle() {
	return T("Сменить сервер", "Change the server");
}

rpl::producer<QString> ServerStatusValue() {
	return Bypass::Instance().serverValue();
}


QString AccountTitle() {
	const auto &account = Account::Instance();
	return account.loggedIn()
		? (T("Аккаунт ", "Account ") + ServiceName(account.service()))
		: IsVice()
		? T("Аккаунт Vice VPN или Cloud VPN", "Vice VPN or Cloud VPN account")
		: T("Аккаунт CloudVPN", "CloudVPN account");
}

rpl::producer<QString> AccountStatusValue() {
	return Account::Instance().statusValue();
}

namespace {

Window::Controller *ActiveWindow() {
	return Core::App().activePrimaryWindow();
}

void Inform(const QString &text) {
	if (const auto w = ActiveWindow(); w && !text.isEmpty()) {
		w->show(Ui::MakeInformBox(text));
	}
}

// every way to sign in (the owner, 22.12.2026): the cabinet page puts the chosen one first, Telegram goes to the bot
struct SignInWay {
	QString via;
	QString title;
};
std::vector<SignInWay> SignInWays() {
	return {
		{ u"telegram"_q, u"Telegram"_q },
		{ u"google"_q, u"Google"_q },
		{ u"discord"_q, u"Discord"_q },
		{ u"github"_q, u"GitHub"_q },
		{ u"email"_q, T("Почта", "E-mail") },
	};
}

// CI: where a sign-in link leads — never its code or token (they are in the query)
QString LinkForLog(const QString &link) {
	const auto url = QUrl(link);
	const auto via = QUrlQuery(url).queryItemValue(u"via"_q);
	const auto suffix = via.isEmpty() ? QString() : QString(u" via="_q + via);
	return QString(url.scheme() + u"://"_q + url.host() + url.path() + suffix);
}

// the code is confirmed in the cabinet (or in the bot)
void SignInByCode(Service service, QString via = QString()) {
	const auto url = std::make_shared<QString>();
	const auto box = std::make_shared<base::weak_qptr<Ui::GenericBox>>();
	Account::Instance().startLogin(service, [=](QString code, QString verification, QString telegram) {
		const auto bot = (via == u"telegram"_q) && telegram.startsWith(u"https://t.me/"_q);
		*url = bot
			? telegram
			: via.isEmpty()
			? verification
			: (verification + (verification.contains('?') ? '&' : '?') + u"via="_q + via);
		if (TestBuild()) {
			LOG(("Tgx: sign-in: opens %1").arg(LinkForLog(*url)));
		}
		File::OpenUrl(*url);
		if (const auto w = ActiveWindow()) {
			*box = w->show(Ui::MakeConfirmBox({
				.text = T("Код для входа: ", "Sign-in code: ") + code + u"\n\n"_q
					+ (bot
						? T("Подтвердите вход в боте. Окно закроется само.",
							"Confirm the sign-in in the bot. This window closes by itself.")
						: T("Войдите на открывшейся странице и сверьте код. Окно закроется само.",
							"Sign in on the page that has opened and compare the code. This window closes by itself.")),
				.confirmed = [=](Fn<void()>) { File::OpenUrl(*url); },
				.cancelled = [=](Fn<void()> close) { Account::Instance().cancelLogin(); close(); },
				.confirmText = T("Открыть ещё раз", "Open again"),
				.cancelText = T("Отмена", "Cancel"),
				.title = T("Аккаунт ", "Account ") + ServiceName(service),
			}));
		}
	}, [=](bool ok, QString error) {
		if (*box) {
			(*box)->closeBox();
		}
		Inform(error);
	});
}

// the code is confirmed by another program of ours: it asks the person
void SignInThrough(Service service, SignInDonor donor) {
	const auto box = std::make_shared<base::weak_qptr<Ui::GenericBox>>();
	const auto over = std::make_shared<bool>(false);
	const auto hide = [=] {
		*over = true;
		if (*box) {
			(*box)->closeBox();
		}
	};
	const auto cancel = [=](Fn<void()> close) {
		if (!*over) {
			*over = true;
			Account::Instance().cancelLogin();
		}
		close();
	};
	if (const auto w = ActiveWindow()) {
		*box = w->show(Ui::MakeConfirmBox({
			.text = T("Подтвердите вход в программе «", "Confirm the sign-in in “") + donor.title + T("».", "”."),
			.confirmed = cancel,
			.cancelled = cancel,
			.confirmText = T("Отмена", "Cancel"),
			.title = T("Аккаунт ", "Account ") + ServiceName(service),
			.inform = true,
		}));
	}
	const auto origin = ServiceOrigin(service);
	Account::Instance().startLogin(service, [=](QString code, QString, QString) {
		crl::async([=] {
			const auto answer = SignInApprove(donor.id, code, origin);
			crl::on_main([=] {
				LOG(("Tgx: sign-in: %1").arg(answer.approved ? u"confirmed by another program"_q : u"not confirmed"_q));
				if (!answer.approved && !*over) {
					Account::Instance().cancelLogin();
					hide();
					Inform(answer.error.isEmpty() ? T("Вход не подтверждён", "The sign-in was not confirmed") : answer.error);
				}
			});
		});
	}, [=](bool ok, QString error) {
		hide();
		Inform(error);
	});
}

struct SignInOption {
	Service service = Service::Cloud;
	SignInDonor donor; // without an id — by the code
};

// Never on the main thread: asks the running programs.
std::vector<SignInOption> SignInOptions(const std::vector<Service> &services) {
	auto result = std::vector<SignInOption>();
	for (const auto service : services) {
		for (const auto &donor : SignInDonors(ServiceOrigin(service))) {
			result.push_back({ service, donor });
		}
	}
	for (const auto service : services) {
		result.push_back({ service, {} });
	}
	return result;
}

void ChooseWay(Service service) {
	const auto window = ActiveWindow();
	if (!window) {
		SignInByCode(service);
		return;
	}
	auto options = std::vector<QString>();
	for (const auto &way : SignInWays()) {
		options.push_back(way.title);
	}
	window->show(Box([=](not_null<Ui::GenericBox*> box) {
		SingleChoiceBox(box, {
			.title = rpl::single(T("Чем войти: ", "Sign in with: ") + ServiceName(service)),
			.options = options,
			.initialSelection = -1,
			.callback = [=](int index) {
				if (index >= 0 && index < int(SignInWays().size())) {
					SignInByCode(service, SignInWays()[index].via);
				}
			},
		});
	}));
}

void SignInWith(const SignInOption &option) {
	if (option.donor.id.isEmpty()) {
		ChooseWay(option.service);
	} else {
		SignInThrough(option.service, option.donor);
	}
}

void ChooseSignIn(std::vector<SignInOption> list) {
	const auto window = ActiveWindow();
	if (list.size() < 2 || !window) {
		SignInWith(list.front());
		return;
	}
	auto options = std::vector<QString>();
	for (const auto &option : list) {
		const auto &donor = option.donor;
		const auto service = ServiceName(option.service);
		options.push_back(donor.id.isEmpty()
			? (T("Войти в аккаунт ", "Sign in to ") + service)
			: ((donor.name.isEmpty()
				? (T("Войти через «", "Sign in through “") + donor.title + T("»", "”"))
				: (T("Продолжить как ", "Continue as ") + donor.name + T(" — через «", " — through “") + donor.title + T("»", "”")))
				+ (IsVice() ? (u" · "_q + service) : QString())));
	}
	window->show(Box([=](not_null<Ui::GenericBox*> box) {
		SingleChoiceBox(box, {
			.title = rpl::single(AccountTitle()),
			.options = options,
			.initialSelection = -1,
			.callback = [=](int index) {
				if (index >= 0 && index < int(list.size())) {
					SignInWith(list[index]);
				}
			},
		});
	}));
}

// Telegram does not answer and there are no bypass servers yet: one offer per start
void OfferSignIn() {
	static auto offered = false;
	const auto window = ActiveWindow();
	if (offered || !window || Account::Instance().loggedIn()) {
		return;
	}
	offered = true;
	LOG(("Tgx: offer: sign in for the bypass"));
	window->show(Ui::MakeConfirmBox({
		.text = T("Telegram не отвечает: похоже, в этой сети связь с ним нестабильна. Войдите в аккаунт — программа сама подключится через наши серверы. ",
			"Telegram does not answer: the connection to it looks unstable on this network. Sign in and the app connects through our servers by itself. ") + AccountTitle() + '.',
		.confirmed = [=](Fn<void()> close) { close(); AccountClicked(); },
		.confirmText = T("Войти", "Sign in"),
		.cancelText = T("Не сейчас", "Not now"),
		.title = BypassTitle(),
	}));
}

// CI only (the public test api key): no clicks on the runner
void SignInForChecks() {
	const auto mode = qEnvironmentVariable("TGX_CI_SIGNIN");
	if (mode.isEmpty() || GetBrand().apiId != kTestApiId) {
		return;
	}
	const auto wanted = qEnvironmentVariable("TGX_CI_SERVICE");
	const auto service = (wanted == u"cloud"_q)
		? Service::Cloud
		: (wanted == u"vice"_q)
		? Service::Vice
		: Services().front();
	if (mode == u"ways"_q) { // the window with every way to sign in
		ChooseWay(service);
		LOG(("Tgx: sign-in: ways shown %1").arg(int(SignInWays().size())));
		return;
	} else if (mode.startsWith(u"way:"_q)) { // «way:telegram,google,…» — one after another: where each link leads
		auto delay = crl::time(0);
		for (const auto &via : mode.mid(4).split(',')) {
			base::call_delayed(delay, qApp, [=] { SignInByCode(service, via); });
			delay += 3000;
		}
		return;
	}
	if (mode == u"logout"_q) {
		Account::Instance().logout();
		LOG(("Tgx: account: signed out"));
		return;
	}
	crl::async([=] {
		const auto all = SignInOptions(Services());
		crl::on_main([=] {
			auto through = std::optional<SignInOption>();
			for (const auto &option : all) {
				if (option.donor.id.isEmpty()) {
					LOG(("Tgx: sign-in: code %1").arg(ServiceId(option.service)));
				} else {
					LOG(("Tgx: sign-in: donor %1 / %2 / %3 for %4").arg(option.donor.id, option.donor.title, option.donor.name, ServiceId(option.service)));
					if (option.service == service && !through) {
						through = option;
					}
				}
			}
			if (Account::Instance().loggedIn()) {
				return;
			} else if (mode == u"through"_q && through) {
				SignInWith(*through);
			} else if (mode == u"code"_q) {
				SignInByCode(service);
			}
		});
	});
}

} // namespace

void ChangeServer() {
	if (Bypass::Instance().changeServer()) {
		return;
	} else if (!Account::Instance().loggedIn()) {
		AccountClicked();
	} else if (!Bypass::Instance().active()) {
		Inform(T("Сервер подбирается, когда Telegram идёт через наш обход. Сейчас обход не включён.",
			"A server is picked while Telegram goes through our bypass. It is not on now."));
	}
}

void AccountClicked() {
	auto &account = Account::Instance();
	if (account.loggedIn()) {
		if (const auto w = ActiveWindow()) {
			w->show(Ui::MakeConfirmBox({
				.text = T("Выйти из аккаунта? Связь через наши серверы прервётся до следующего входа.",
					"Sign out? The connection through our servers stops until you sign in again."),
				.confirmed = [=](Fn<void()> close) { Account::Instance().logout(); close(); },
				.confirmText = T("Выйти", "Sign out"),
			}));
		}
		return;
	}
	crl::async([] {
		auto options = SignInOptions(Services());
		crl::on_main([=] { ChooseSignIn(options); });
	});
}

QString AppsTitle() {
	return IsVice() ? u"Vice apps"_q : T("Наши приложения", "Our apps");
}

void OpenApps() {
	// the apps of the line on our site; it follows the app's look: the skin (?cv_theme=&cv_season=&cv_skin=), with a theme
	// of Telegram — only light or dark
	const auto night = Window::Theme::IsNightMode();
	const auto theme = IsVice()
		? (night ? u"vice-night"_q : u"vice-day"_q)
		: (night ? u"dark"_q : u"light"_q);
	const auto site = IsVice() ? u"https://vice.0nn.us/"_q : u"https://cloudvpn.zjd.uk/"_q;
	const auto skin = SkinQuery();
	File::OpenUrl(QString(site
		+ (skin.isEmpty() ? QString(u"?cv_theme="_q + theme + u"&cv_season=none"_q) : skin)
		+ u"#apps"_q));
}

QString ProgramDir() {
	return ExeDir();
}

bool TestBuild() {
	return (GetBrand().apiId == kTestApiId);
}

namespace {

// The holiday flag of the person's own skin (tdata/tgx/theme.json): known before Telegram has read its theme, so that the
// first icon is already the right one
struct ThemeState {
	bool loaded = false;
	rpl::variable<bool> festive = false;
};

ThemeState &Themes() {
	static auto result = ThemeState();
	return result;
}

QString ThemeFile() {
	return StateDir() + u"theme.json"_q;
}

void LoadThemeState() {
	auto &state = Themes();
	if (state.loaded || cWorkingDir().isEmpty()) {
		return; // before the data folder is known: the usual set
	}
	state.loaded = true;
	state.festive = ReadJson(ThemeFile()).value(u"xmas"_q).toBool(false);
}

// The person's own shortcuts to this exe (Start menu, desktop, pinned to the taskbar) get the .ico of the set from the
// installer's icons folder; the shortcuts the installer made for all users stay as they are (no rights to change them).
void SyncShortcutIcons() {
#ifdef Q_OS_WIN
	const auto key = IconKey();
	auto json = ReadJson(ThemeFile());
	const auto applied = json.value(u"shortcuts"_q).toString(
		IsVice() ? u"vice"_q : u"cloud"_q); // a fresh install: the usual icon of the line
	if (applied == key) {
		return;
	}
	const auto ico = QString(ExeDir() + u"icons/"_q + key + u".ico"_q);
	if (!QFileInfo::exists(ico)) {
		return;
	}
	json.insert(u"shortcuts"_q, key);
	WriteJson(ThemeFile(), json);
	std::thread([path = QDir::toNativeSeparators(ico)] {
		UpdateShortcutIcons(path);
	}).detach();
#endif // Q_OS_WIN
}

// The window, its taskbar button and the tray take the icon of the set at once (Qt's application icon, then
// Telegram's own WM_SETICON with the unread counter, both drawn from Window::Logo()).
void RefreshIcons() {
	if (!Core::IsAppLaunched()) {
		return;
	}
	Core::App().refreshApplicationIcon();
	Core::App().enumerateWindows([](not_null<Window::Controller*> window) {
		Window::MainWindow *widget = window->widget().get();
		widget->updateWindowIcon();
	});
	Core::App().tray().updateIconCounters();
	SyncShortcutIcons();
}

} // namespace

bool Festive() {
	LoadThemeState();
	return Themes().festive.current();
}

void SetFestive(bool festive) {
	LoadThemeState();
	auto &state = Themes();
	if (state.festive.current() == festive) {
		return;
	}
	state.festive = festive;
	auto json = ReadJson(ThemeFile());
	json.insert(u"xmas"_q, festive);
	WriteJson(ThemeFile(), json);
	crl::on_main([] { RefreshIcons(); }); // also from the start of the app, when there is no tray yet
}

bool SkinsMigrated() {
	return ReadJson(ThemeFile()).contains(u"skins"_q);
}

void SetSkinsMigrated() {
	auto json = ReadJson(ThemeFile());
	json.insert(u"skins"_q, 1);
	WriteJson(ThemeFile(), json);
}

QString IconKey() {
	return QString((IsVice() ? u"vice"_q : u"cloud"_q)
		+ (Festive() ? u"-xmas"_q : QString()));
}

const QImage &LogoImage(bool noMargin) {
	struct Cached {
		QString key;
		QImage image;
	};
	static auto cache = std::array<Cached, 2>();
	auto &entry = cache[noMargin ? 1 : 0];
	const auto key = IconKey();
	if (entry.key != key || entry.image.isNull()) {
		entry.key = key;
		// qrc (desktop/apply.py): cloud = Telegram's logo_256 files replaced by ours, the rest tgx_<set>_256
		auto base = u"logo_256"_q;
		if (key != u"cloud"_q) {
			base = QString(u"tgx_"_q + QString(key).replace(u'-', u'_') + u"_256"_q);
		}
		const auto path = QString(u":/gui/art/"_q
			+ base
			+ (noMargin ? u"_no_margin.png"_q : u".png"_q));
		entry.image = QImage(path);
	}
	return entry.image;
}

} // namespace Tgx
