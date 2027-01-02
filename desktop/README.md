# Exedra Desktop

A native chat client for Exedra servers, for Linux, Windows and macOS,
written in Free Pascal with Lazarus. It signs in to any Exedra site and
talks to it only through the API in [docs/API.md](../docs/API.md); it
shares no code with the server.

## Building

You need Lazarus and Free Pascal, trunk of both, as for the server
([INSTALL.md](../INSTALL.md), "What you need"), and these packages:

```sh
git clone https://github.com/TonyStone31/InfoBarToast.git
git clone https://github.com/TonyStone31/FileAss.git
git clone https://github.com/TonyStone31/CrossDragDrop.git
git clone https://github.com/TonyStone31/LazInk.git
git clone https://github.com/Xor-el/TlsLib4Pascal.git
git clone https://github.com/Xor-el/CryptoLib4Pascal.git
git clone https://github.com/Xor-el/HashLib4Pascal.git
git clone https://github.com/Xor-el/SimpleBaseLib4Pascal.git
```

Tell Lazarus where they are, once:

```sh
lazbuild --add-package-link InfoBarToast/infobartoast.lpk
lazbuild --add-package-link FileAss/component/fileass_runtime.lpk
lazbuild --add-package-link CrossDragDrop/crossdragdrop.lpk
lazbuild --add-package-link LazInk/lazink.lpk
lazbuild --add-package-link HashLib4Pascal/HashLib/src/Packages/FPC/HashLib4PascalPackage.lpk
lazbuild --add-package-link SimpleBaseLib4Pascal/SimpleBaseLib/src/Packages/FPC/SimpleBaseLib4PascalPackage.lpk
lazbuild --add-package-link CryptoLib4Pascal/CryptoLib/src/Packages/FPC/CryptoLib4PascalPackage.lpk
for p in $(find TlsLib4Pascal -name '*.lpk' | grep -v -E 'Indy|Synapse|mORMot'); do
  lazbuild --add-package-link "$p"
done
```

Build, from the folder this repository was cloned into:

```sh
lazbuild --ws=gtk3 desktop/exedradesktop.lpi
```

That command is for Linux, where the program is built with GTK3 and needs
the GTK3 libraries (`libgtk-3-0` on Debian and Ubuntu; a desktop system
already has them). On Windows and macOS leave `--ws=gtk3` out. The program
is `desktop/exedra-desktop`.

It also builds with Qt: give `--ws=qt5` or `--ws=qt6` in place of
`--ws=gtk3`. That needs the Qt library Lazarus programs link to
(`libqt5pas-dev` on Debian and Ubuntu, and for Qt6 `libqt6pas-dev` where the
system has it, or built from `lcl/interfaces/qt6/cbindings` in the Lazarus
source). The Qt builds start and show their windows. I have not used them in
daily work yet, so expect some problems.

## Using it

Start it and give it your site's address and your sign-in. It is a chat
client: a site's wiki and forum open in the browser, and the program has
nothing to show for a site with the chat turned off. A site's admin can also
hand out a connection file: `/connect.exedra` on the site makes one, and
opening it starts the client on that site.

The left column has a tab for the site and, for members who may use it, one
for My IRC. Under the site's tab are the channels, private conversations,
channels relayed from IRC (read only) and notices; a click on a heading
folds its group away. Under My IRC each network has its own list of channels
and conversations. Click a network's name for its server window, or the plus
beside it to join a channel.

The right mouse button shows what can be done with a channel, a message or
a person; a double click on somebody in the list of people opens a private
conversation with them. In My IRC, `/help` lists the commands, Tab completes names and
commands, and the Up key brings back lines sent before.

Attach takes several files at once. Files copied in a file manager and
pictures can also be pasted into the message box, or dropped on it. The
answer to a command stays above the box until you close it or send the next
message.

| Keys | |
| --- | --- |
| Ctrl+K | Jump to a channel, a conversation or a member |
| Ctrl+1, Ctrl+2 | The site, My IRC |
| Ctrl+F | Find in the messages shown |
| Ctrl+Shift+F | Search the channel's history |
| Ctrl+U | First unread message |

Dark or light follows the desktop.
