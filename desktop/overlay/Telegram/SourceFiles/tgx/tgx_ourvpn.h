// «Наш VPN» (docs/OUR_VPN.md в /root/s3client): везёт ли Cloud/Vice VPN для Windows трафик Talk прямо сейчас. Тогда свой
// обход (xray и наши MTProto-прокси) не нужен: Telegram идёт напрямую — через туннель VPN или, в режиме прокси, через
// системный прокси, который Telegram и так берёт («Системный прокси»). Тот же разбор, что в Go-библиотеке ourvpn.
#pragma once

#include <QtCore/QString>

namespace Tgx {

struct OurVpnState {
	bool ours = false; // свой обход выключить
	QString why;       // словами, для журнала и экрана
};

// Блокирует до ~2 с (канал, маршрут): звать не на UI-потоке.
[[nodiscard]] OurVpnState CheckOurVpn();

} // namespace Tgx
