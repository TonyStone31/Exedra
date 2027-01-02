# Roadmap

Where Exedra stands and what comes next. Dates are not promised.

## Done

- The shared core: members, sign-in, roles, the guard, the admin page
  and backups. It builds and runs with no module at all.
- The chat, with private conversations, the IRC side and Web Push.
- The wiki.
- The forum: boards, topics and posts with moderation, search, read
  marks, files in posts, and following a topic with mail about replies.
- The catalog: entries with ratings, Interesting, reports and its own
  tab on the admin page.
- A moderator and an admin role for the chat, the wiki and the forum, and
  an admin role for the catalog.
- Benches: a channel for a page, with the corner chat on this site's
  pages and, by one line of HTML, on the pages of other web sites.
- A guide to writing a module of your own ([docs/MODULES.md](docs/MODULES.md)).
- A switch for each module, to turn it on or off from the config file or the
  admin page.
- MariaDB, MySQL, PostgreSQL and SQLite.
- The source in this repository, and [INSTALL.md](INSTALL.md).
- Releases for Linux on x86_64 and on 64-bit ARM (a Raspberry Pi) and
  for FreeBSD on x86_64 that need no compiler, and `install.sh`, which
  installs the right one and brings it up to date from the GitHub
  releases.
- Running under a path of a domain (`example.com/community`) as well as
  on a domain of its own.
- One admin page for the whole site: an overview with a switch for each
  community module, and each module's pages and settings in its own group.
- Forum: whoever started a topic can mark the reply that solved it, and
  @names and #channels in posts are links.
- The page scripts written in Pascal and compiled with pas2js (0.2.0).
- The version beside "Powered by Exedra" at the foot of the pages (0.2.1).
- Channels of an IRC network shown in channels here, read-only (0.3.0).
- My IRC: a member's own IRC account on the site, always connected (0.3.0).
- A release for 64-bit Windows, a zip to unpack (0.3.0).

## Next

- A Docker compose file.
- Easier HTTPS, if people ask for it (the README explains it): the installer
  setting up a proxy that gets its own certificate, or Exedra serving HTTPS
  itself with a Let's Encrypt certificate from the admin page. For a busy
  site we still advise a proxy in front.
- Release builds of Exedra Desktop for Linux, Windows and macOS.
- Private messages for a site without channels: a setting that runs the chat
  as a private messenger only, so a forum's members can write to each other
  from a profile or a post. The admin page will mention this setting where
  the forum is switched on. It will be tested with the CGI build too,
  because it should suit shared hosting far better than the full chat does.
- Emoji and reactions drawn by Exedra itself, one set in the core, so
  they look the same in the chat, the wiki and the forum and on every
  device.
- Catalog: members suggesting an entry.
- Benches: a list of them to browse, and a way for the owner of a web
  site to look after the benches of its pages.
- Color schemes for the whole site, chosen on the admin page.
- My IRC for somebody new to IRC: a guide that helps a member pick a
  network, choose a nick and register it there, step by step, and says
  plainly that the network is run by others, not by this site.
- An announcement bar over the chat, written and switched on from the
  admin page; each reader can close it.
- Feeds (Atom) for a board, a topic, the wiki's changes and new catalog
  entries, so a reader or another program can follow the site.
- The end to end encryption of private conversations: much more testing by
  people on real devices, and more work on it, before anyone should rely on
  it. SECURITY.md describes its current state.
- Two-step sign-in with a code from an authenticator app. Off on a new
  site. Any member may turn it on for their own account, and the site's
  admin decides who must: nobody, the staff, or every member.

## Later

- An editor for the wiki and the forum that shows the formatting as you
  type, next to the current Markdown editor. It will be small, written in
  Pascal and built with pas2js. It will share its Markdown and editing rules
  with LazInk's editor and save exactly the Markdown the server renders.
- Importers as tools of their own, apart from Exedra: one that brings the
  pages of a MediaWiki site into the wiki, and one for Simple Machines
  Forum.
- Packages for the ways people like to install: a YunoHost app, and a
  Docker image for the app catalogs built on Docker.
- More use of the CGI build on shared hosting. It runs, but the chat works
  poorly there (INSTALL.md, step 13).
