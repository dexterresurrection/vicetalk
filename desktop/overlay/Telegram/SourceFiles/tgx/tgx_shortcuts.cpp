/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#include "tgx/tgx_shortcuts.h"

#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif // NOMINMAX
#include <windows.h>
#include <objbase.h>
#include <objidl.h>
#include <shlobj.h>
#include <shobjidl.h>
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "uuid.lib")

#include <mutex>
#include <string>
#include <vector>
#endif // Q_OS_WIN

namespace Tgx {
#ifdef Q_OS_WIN
namespace {

std::wstring Folder(int csidl) {
	wchar_t path[MAX_PATH] = {};
	return SUCCEEDED(SHGetFolderPathW(nullptr, csidl, nullptr, SHGFP_TYPE_CURRENT, path))
		? std::wstring(path)
		: std::wstring();
}

void CollectLinks(const std::wstring &dir, int depth, std::vector<std::wstring> &out) {
	if (dir.empty()) {
		return;
	}
	auto data = WIN32_FIND_DATAW();
	const auto handle = FindFirstFileW((dir + L"\\*").c_str(), &data);
	if (handle == INVALID_HANDLE_VALUE) {
		return;
	}
	do {
		const auto name = std::wstring(data.cFileName);
		if (name == L"." || name == L"..") {
			continue;
		}
		const auto full = dir + L"\\" + name;
		if (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
			if (depth > 0 && !(data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
				CollectLinks(full, depth - 1, out);
			}
		} else if (name.size() > 4 && _wcsicmp(name.c_str() + name.size() - 4, L".lnk") == 0) {
			out.push_back(full);
		}
	} while (FindNextFileW(handle, &data));
	FindClose(handle);
}

// true when the shortcut opens exe and its icon was changed to ico
bool SetIcon(const std::wstring &lnk, const std::wstring &exe, const std::wstring &ico) {
	IShellLinkW *link = nullptr;
	if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&link)))
		|| !link) {
		return false;
	}
	auto changed = false;
	IPersistFile *file = nullptr;
	if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&file))) && file) {
		if (SUCCEEDED(file->Load(lnk.c_str(), STGM_READWRITE))) {
			auto target = std::vector<wchar_t>(32768, L'\0');
			if (link->GetPath(target.data(), int(target.size()), nullptr, 0) == S_OK
				&& _wcsicmp(target.data(), exe.c_str()) == 0) {
				auto current = std::vector<wchar_t>(32768, L'\0');
				auto index = 0;
				const auto same = SUCCEEDED(link->GetIconLocation(current.data(), int(current.size()), &index))
					&& (index == 0)
					&& (_wcsicmp(current.data(), ico.c_str()) == 0);
				if (!same
					&& SUCCEEDED(link->SetIconLocation(ico.c_str(), 0))
					&& SUCCEEDED(file->Save(nullptr, TRUE))) {
					changed = true;
				}
			}
		}
		file->Release();
	}
	link->Release();
	return changed;
}

} // namespace

int UpdateShortcutIcons(const QString &ico) {
	static auto guard = std::mutex();
	const auto lock = std::lock_guard<std::mutex>(guard);

	const auto init = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
	if (FAILED(init) && init != RPC_E_CHANGED_MODE) {
		return -1;
	}
	auto changed = 0;
	auto exe = std::vector<wchar_t>(32768, L'\0');
	const auto length = GetModuleFileNameW(nullptr, exe.data(), DWORD(exe.size()));
	if (length > 0 && length < exe.size()) {
		const auto self = std::wstring(exe.data(), length);
		const auto icon = ico.toStdWString();
		auto links = std::vector<std::wstring>();
		CollectLinks(Folder(CSIDL_PROGRAMS), 2, links);
		CollectLinks(Folder(CSIDL_DESKTOPDIRECTORY), 0, links);
		const auto roaming = Folder(CSIDL_APPDATA);
		if (!roaming.empty()) {
			const auto pinned = roaming + L"\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned";
			CollectLinks(pinned + L"\\TaskBar", 1, links);
			CollectLinks(pinned + L"\\StartMenu", 1, links);
		}
		for (const auto &lnk : links) {
			if (SetIcon(lnk, self, icon)) {
				++changed;
				SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW, lnk.c_str(), nullptr);
			}
		}
		if (changed > 0) {
			// Explorer keeps icons in its cache; pinned taskbar buttons may still wait for its restart
			SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
		}
	}
	if (SUCCEEDED(init)) {
		CoUninitialize();
	}
	return changed;
}

#else // Q_OS_WIN

int UpdateShortcutIcons(const QString &) {
	return 0;
}

#endif // Q_OS_WIN
} // namespace Tgx
