// «Наш VPN» (tgx_ourvpn.h). Решение — как Classify в /root/s3client/ourvpn/go/policy.go:
//  - маршрут в интернет (куда ушёл бы пакет к 1.1.1.1) ведёт в адаптер, про который Cloud/Vice VPN по каналу
//    \\.\pipe\uk.zjd.ourvpn.<SID> подтвердил «это мой TUN» (имя адаптера в Windows уникально), а на другом конце канала —
//    установленный CloudVPN.exe (HKLM Uninstall\CloudVPN, только Program Files) → наш VPN;
//  - VPN в режиме прокси → наш VPN (Telegram с «Системным прокси» и так идёт через него);
//  - канала нет вовсе (старый клиент) → по имени и адресу адаптера («Cloud VPN»/«Vice VPN», 172.19.0.1);
//  - иначе (VPN нет, чужой, наш выключен, Talk в списке «мимо VPN») → свой обход.
#include "tgx/tgx_ourvpn.h"

#include "tgx/tgx.h"

#include <QtCore/QDeadlineTimer>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtNetwork/QHostAddress>
#include <QtNetwork/QNetworkInterface>
#include <QtNetwork/QNetworkProxy>
#include <QtNetwork/QUdpSocket>

#include <optional>
#include <string>
#include <vector>

#ifdef Q_OS_WIN
#include <windows.h>
#include <sddl.h>
#include <shlobj.h>
#include <knownfolders.h>
#endif // Q_OS_WIN

namespace Tgx {
namespace {

struct Route {
	QString name;      // человекочитаемое имя адаптера
	QStringList addrs; // его адреса
	bool tunnel = false;
};

// Куда ушёл бы трафик в интернет: «подключённый» UDP-сокет ничего не отправляет, но система выбирает ему адрес.
[[nodiscard]] std::optional<Route> BestRoute() {
	auto socket = QUdpSocket();
	// без прокси программы: при включённом обходе это наш локальный порт, адрес через него не узнать и наш VPN не увидеть
	socket.setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
	socket.connectToHost(QHostAddress(u"1.1.1.1"_q), 53);
	if (!socket.waitForConnected(1000)) {
		return std::nullopt;
	}
	const auto local = socket.localAddress();
	socket.abort();
	if (local.isNull()) {
		return std::nullopt;
	}
	for (const auto &i : QNetworkInterface::allInterfaces()) {
		for (const auto &e : i.addressEntries()) {
			if (e.ip().isEqual(local, QHostAddress::TolerantConversion)) {
				auto r = Route{ i.humanReadableName() };
				for (const auto &x : i.addressEntries()) {
					r.addrs.push_back(x.ip().toString());
				}
				const auto s = (i.humanReadableName() + ' ' + i.name()).toLower();
				r.tunnel = (i.type() == QNetworkInterface::Virtual)
					|| (i.type() == QNetworkInterface::Ppp)
					|| s.contains(u"wintun"_q) || s.contains(u"wireguard"_q) || s.contains(u"tap-windows"_q)
					|| s.contains(u"openvpn"_q) || s.contains(u"vpn"_q) || s.contains(u"tun"_q);
				return r;
			}
		}
	}
	return Route{ local.toString() };
}

[[nodiscard]] bool LooksOurs(const Route &r) {
	if (r.addrs.contains(u"172.19.0.1"_q)) {
		return true;
	}
	const auto n = r.name.toLower();
	for (const auto x : { u"cloud vpn"_q, u"vice vpn"_q, u"redlion vpn"_q }) {
		if (n == x || n.startsWith(x + ' ')) {
			return true;
		}
	}
	return false;
}

struct Asked {
	std::optional<QJsonObject> answer;
	bool confirmed = false;
	bool noPipe = false;
};

#ifdef Q_OS_WIN

class Handle {
public:
	explicit Handle(HANDLE h) : _h(h) {
	}
	~Handle() {
		if (valid()) {
			CloseHandle(_h);
		}
	}
	Handle(const Handle &) = delete;
	Handle &operator=(const Handle &) = delete;
	[[nodiscard]] bool valid() const {
		return _h && _h != INVALID_HANDLE_VALUE;
	}
	[[nodiscard]] HANDLE get() const {
		return _h;
	}

private:
	HANDLE _h = nullptr;

};

[[nodiscard]] std::wstring FullPath(const std::wstring &path) {
	auto buffer = std::vector<wchar_t>(32768);
	const auto n = GetFullPathNameW(path.c_str(), DWORD(buffer.size()), buffer.data(), nullptr);
	return (n > 0 && n < buffer.size()) ? std::wstring(buffer.data(), n) : std::wstring();
}

[[nodiscard]] bool SamePath(const std::wstring &a, const std::wstring &b) {
	return CompareStringOrdinal(a.c_str(), int(a.size()), b.c_str(), int(b.size()), TRUE) == CSTR_EQUAL;
}

// CloudVPN.exe, куда его поставил установщик (обе линии — ключ CloudVPN): только HKLM и только Program Files.
[[nodiscard]] std::wstring VpnExe() {
	auto key = HKEY();
	if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\CloudVPN", 0,
			KEY_QUERY_VALUE | KEY_WOW64_64KEY, &key) != ERROR_SUCCESS) {
		return {};
	}
	auto buffer = std::vector<wchar_t>(4096);
	auto type = DWORD();
	auto bytes = DWORD((buffer.size() - 1) * sizeof(wchar_t));
	const auto result = RegQueryValueExW(key, L"InstallLocation", nullptr, &type, reinterpret_cast<BYTE*>(buffer.data()), &bytes);
	RegCloseKey(key);
	if (result != ERROR_SUCCESS || type != REG_SZ || !buffer[0]) {
		return {};
	}
	const auto exe = FullPath(std::wstring(buffer.data()) + L"\\CloudVPN.exe");
	for (const auto &id : { FOLDERID_ProgramFiles, FOLDERID_ProgramFilesX64 }) {
		auto folder = PWSTR();
		if (SHGetKnownFolderPath(id, 0, nullptr, &folder) == S_OK) {
			const auto root = FullPath(folder) + L"\\";
			CoTaskMemFree(folder);
			if (root.size() > 1 && exe.size() > root.size() && SamePath(exe.substr(0, root.size()), root)) {
				return exe;
			}
		}
	}
	return {};
}

[[nodiscard]] bool ServerIsVpn(HANDLE pipe) {
	auto pid = ULONG();
	if (!GetNamedPipeServerProcessId(pipe, &pid)) {
		return false;
	}
	const auto process = Handle(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid));
	if (!process.valid()) {
		return false;
	}
	auto buffer = std::vector<wchar_t>(32768);
	auto size = DWORD(buffer.size());
	if (!QueryFullProcessImageNameW(process.get(), 0, buffer.data(), &size)) {
		return false;
	}
	const auto expected = VpnExe();
	return !expected.empty() && SamePath(FullPath(std::wstring(buffer.data(), size)), expected);
}

[[nodiscard]] std::wstring PipeName() {
	auto token = HANDLE();
	if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
		return {};
	}
	const auto guard = Handle(token);
	auto buffer = std::vector<BYTE>(1024);
	auto size = DWORD();
	if (!GetTokenInformation(token, TokenUser, buffer.data(), DWORD(buffer.size()), &size)) {
		return {};
	}
	auto sid = LPWSTR();
	if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(buffer.data())->User.Sid, &sid)) {
		return {};
	}
	const auto result = std::wstring(L"\\\\.\\pipe\\uk.zjd.ourvpn.") + sid;
	LocalFree(sid);
	return result;
}

[[nodiscard]] bool Transfer(HANDLE pipe, bool write, void *data, DWORD size, DWORD *done, int timeout) {
	const auto event = Handle(CreateEventW(nullptr, TRUE, FALSE, nullptr));
	if (!event.valid()) {
		return false;
	}
	auto overlapped = OVERLAPPED();
	overlapped.hEvent = event.get();
	const auto started = write
		? WriteFile(pipe, data, size, nullptr, &overlapped)
		: ReadFile(pipe, data, size, nullptr, &overlapped);
	if (!started && GetLastError() != ERROR_IO_PENDING) {
		return false;
	}
	if (WaitForSingleObject(event.get(), DWORD(timeout > 0 ? timeout : 0)) != WAIT_OBJECT_0) {
		CancelIoEx(pipe, &overlapped);
	}
	return GetOverlappedResult(pipe, &overlapped, done, TRUE) && (*done > 0);
}

[[nodiscard]] Asked Ask() {
	auto result = Asked();
	const auto name = PipeName();
	if (name.empty()) {
		return result;
	}
	auto raw = INVALID_HANDLE_VALUE;
	for (auto i = 0;; ++i) {
		// SECURITY_IDENTIFICATION: the other side cannot act on our behalf
		raw = CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
			FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION, nullptr);
		if (raw != INVALID_HANDLE_VALUE) {
			break;
		}
		const auto code = GetLastError();
		if (code == ERROR_FILE_NOT_FOUND) {
			result.noPipe = true;
			return result;
		} else if (code != ERROR_PIPE_BUSY || i >= 5) {
			return result;
		}
		Sleep(100);
	}
	const auto pipe = Handle(raw);
	result.confirmed = ServerIsVpn(pipe.get());
	auto line = QByteArray("{\"v\":1,\"op\":\"vpn\"}\n");
	auto done = DWORD();
	if (!Transfer(pipe.get(), true, line.data(), DWORD(line.size()), &done, 1500) || done != DWORD(line.size())) {
		return result;
	}
	auto answer = QByteArray();
	const auto until = QDeadlineTimer(1500);
	while (!answer.contains('\n') && answer.size() < 4096) {
		char buffer[1024];
		if (!Transfer(pipe.get(), false, buffer, sizeof(buffer), &done, int(until.remainingTime()))) {
			break;
		}
		answer.append(buffer, int(done));
	}
	const auto end = answer.indexOf('\n');
	if (end >= 0) {
		const auto parsed = QJsonDocument::fromJson(answer.left(end));
		if (parsed.isObject()) {
			result.answer = parsed.object();
		}
	}
	return result;
}

#else // Q_OS_WIN

[[nodiscard]] Asked Ask() {
	return Asked{ std::nullopt, false, true };
}

#endif // Q_OS_WIN

} // namespace

OurVpnState CheckOurVpn() {
	const auto best = BestRoute();
	if (!best) {
		return { false, u"нет маршрута в интернет"_q };
	}
	const auto other = [&](const QString &why) {
		return OurVpnState{ false, best->tunnel ? why : u"VPN нет, адрес прямой"_q };
	};
	const auto asked = Ask();
	if (asked.answer && !asked.confirmed) {
		return other(u"VPN «%1» не подтверждён нашей программой"_q.arg(best->name));
	}
	if (const auto a = asked.answer; a && a->value(u"v"_q).toInt() >= 1) {
		const auto mode = a->value(u"mode"_q).toString();
		if (!a->value(u"on"_q).toBool()) {
			return other(u"VPN «%1» не наш: наш выключен"_q.arg(best->name));
		} else if (a->value(u"bypassed"_q).toBool()) {
			return { false, u"наш VPN пропускает эту программу мимо себя"_q };
		} else if (mode == u"proxy"_q && !a->value(u"http"_q).toString().isEmpty()) {
			return { true, u"наш VPN в режиме прокси"_q };
		} else if (mode == u"tun"_q && !best->name.isEmpty() && best->name == a->value(u"adapter"_q).toString()) {
			return { true, u"через наш VPN «%1»"_q.arg(best->name) };
		} else if (mode == u"tun"_q) {
			return other(u"маршрут идёт не в TUN нашего VPN, а в «%1»"_q.arg(best->name));
		}
		return other(u"непонятный ответ нашего VPN"_q);
	}
	if (asked.noPipe && LooksOurs(*best)) {
		return { true, u"через наш VPN «%1» (старый клиент: по имени адаптера)"_q.arg(best->name) };
	}
	return other(u"VPN «%1» не наш"_q.arg(best->name));
}

} // namespace Tgx
