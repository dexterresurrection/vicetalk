# The auto-pick helper: protocol v1

Cloud Talk / Vice Talk can start a separate program instead of the Xray core:

- Android — `lib/<abi>/libtalknet.so` in the APK (an ordinary executable under a library's name, started from
  `nativeLibraryDir`);
- Windows — `talknet.exe` next to the app.

The program opens a local SOCKS5 port, chooses the server the traffic goes through and changes it without closing the
port. It is a separate work: it has no code of Telegram, runs in its own process and knows about the app only what is
written here. It is not a part of this repository. Any program that speaks this protocol can take its place; without the
file the app starts the Xray core with the servers of the subscription.

## Start

`<program> auto`. Commands come to stdin, events go to stdout, one JSON object per line, UTF-8. The end of stdin is the end
of the program. stderr is for the log only. Unknown commands, events and fields are ignored on both sides.

## Commands (app → helper)

| `cmd` | fields | meaning |
|---|---|---|
| `start` | `port`, `user`, `pass` | open SOCKS5 (TCP and UDP) on 127.0.0.1 with this login |
| | `dir` | a folder for the helper's own memory (`pick.json`) |
| | `catalog` | the file with the catalogue; may appear later |
| | `fallback` | an Xray config with the servers of the subscription (inbound on the same port), `""` — none |
| | `net`, `dns` | kind of network: `wifi`, `cellular`, `ethernet`, `other`; its DNS servers (Android) |
| | `watch` | notice a change of the network without `net` (Windows) |
| `net` | `net`, `dns` | the network has changed |
| `stuck` | | Telegram has not been able to connect for 10 s, or has left for an MTProto proxy |
| `change` | | the person asks for another server |
| `catalog` | | the catalogue file is new |
| `fallback` | `fallback` | another fallback config |
| `stop` | | finish |

## Events (helper → app)

| `ev` | fields | meaning |
|---|---|---|
| `hello` | `v`, `ver`, `keys` | the version of the protocol and of the program |
| `stage` | `stage`, `name`, `done`, `total` | what is being done: `offline`, `sample`, `ping`, `real`, `connect`, `probe`, `bad` |
| `ready` | `via`, `name`, `cc`, `ms`, `kbps`, `kept` | there is a connection: `via` = `auto` or `fallback`; `kept` — the same server, checked |
| `keep` | `name`, `cc`, `why` | nothing better was found, the same server stays |
| `fail` | `why` | no connection: `no_catalog`, `old_app`, `empty`, `none`, `network`, `port`; the helper tries again itself |
| `catalog` | `why` | the catalogue is absent, old or does not open: download a new one |
| `log` | `text` | for the log of the app |

After `fail` new connections to the port are refused at once, so Telegram's own proxy rotation goes on to the MTProto
proxies. After `ready` the app points Telegram at the port again.

## The catalogue

`GET /cabinet/app/companion-sub` of the account's cabinet, with the person's token and the headers `X-Cv-Caps: cvx1` and
`X-Cv-Brand: cloud|vice`. The answer `{"token", "body"}` is saved as it came: the body is sealed and the app does not open
it. The app downloads it after the sign-in, then every 6 hours while the bypass is on or was needed lately, otherwise every
48 hours, and deletes it at the sign-out.
