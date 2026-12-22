/*
Cloud Talk / Vice Talk — unofficial Telegram client by CloudVPN, based on Telegram Desktop.
Licensed under GNU GPL v3 with the OpenSSL exception, like Telegram Desktop.
*/
#pragma once

#include <QtCore/QRect>
#include <QtCore/QString>

#include <functional>

class QWidget;

namespace Tgx {

// Next to our messenger (Cloud Messenger / Vice Me, owner 04.12.2026; the contract is its messenger-core/TALK-IN-ME.md):
// one window on the screen. The messenger asks through %APPDATA%\Cloud Talk\me-open.json
//   {"v":1,"op":"open","rect":[x,y,w,h],"line":"vice|cloud","ts":<ms>}  — stand exactly there and come up; optional
//   "cv_skin":"<skin id>","cv_theme":"<base theme>","cv_season":"xmas|none" — the messenger's skin, worn while open in it;
//   {"v":1,"op":"hide","ts":<ms>}                                          — the messenger came up another way: hide;
// back to it: the «‹ Vice Me» button (bottom left; top left is Telegram Desktop's menu) or closing this window while it
// was opened by the messenger — `CloudMessenger.exe --me-show=X,Y,W,H` and this window hides. The number of unread chats
// goes to %APPDATA%\Cloud Talk\me.json {"v":1,"unread":N,"ts":<ms>} (the messenger's «T»), nothing over the network.

struct MeWindow {
	std::function<QRect()> geometry;   // the window on the screen
	std::function<void(QRect)> place;  // stand there and come up (show, activate)
	std::function<void()> hide;        // to the tray (or minimized without a tray)
	QWidget *body = nullptr;           // where the «‹ Vice Me» button lives
};

// From MainWindow::init of the primary window (GUI thread): starts watching the messenger's requests.
void MeAttach(MeWindow window);

// The window was opened by the messenger and has not gone back to it yet.
[[nodiscard]] bool MeActive();

// From MainWindow::hideNoQuit: while opened by the messenger, closing returns to it. true — done, nothing else to do.
[[nodiscard]] bool MeCloseToMessenger();

// The number of unread chats (the taskbar badge number) for the messenger's «T».
void MeUnread(int count);

// Back to the messenger: it shows its window where this one is, this one hides.
void MeBack();

} // namespace Tgx
