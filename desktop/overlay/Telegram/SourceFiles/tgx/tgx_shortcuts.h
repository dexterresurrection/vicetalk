/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#pragma once

#include <QtCore/QString>

namespace Tgx {

// Windows: the person's own .lnk files that open this exe (Start menu, desktop, pinned to the taskbar or Start) get the
// icon file ico (index 0); the shortcuts of all users (ProgramData, public desktop) are left as the installer made them.
// Blocks (COM, disk): call it off the UI thread. Returns how many shortcuts changed, -1 when COM did not start;
// elsewhere — 0.
int UpdateShortcutIcons(const QString &ico);

} // namespace Tgx
