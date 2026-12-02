# Patch notes

## v0.3.1 — smoother first-time setup

- **Tailscale install is visible:** the starter opens the official installer (signature checked)
  instead of a silent install that showed nothing.
- **Tailscale sign-in link** opens in the browser and is shown in the window.
- **Firewall step** shows the real Windows error, and works with an apostrophe in the user name.

## v0.3.0 — rumble, countdown and sound controls

- **Feel the game:** the PS5's vibration now reaches the controller of whoever has the pad (needs
  this release's chiaki-ng; works in Chrome and Edge, mostly not in Firefox). Toggle and "Test
  rumble" in the Controller panel.
- **Turn countdown:** the last 10 seconds of a turn show a big number and play a soft chime each
  second, for the player and the host. Can be turned off in the Sound panel.
- **Sound panel:** game volume, mute, and a choice of output device (speakers or headset).
- **Video reconnects by itself:** if the picture freezes, drops or never connects, it rebuilds
  quietly and says "Reconnecting video…".
- **Connection warning:** when the connection is bad for a couple of seconds, a small banner says
  what's wrong (high ping, packet loss, low fps, jitter, or no reply from the host).
- **New ping/fps readout:** smaller and cleaner in the top-left, with a green/yellow/red dot.
- **One-click updates:** double-click `UPDATE-PassPad.cmd` to get the newest release. It closes a
  running PassPad first and keeps your settings and PS5 pairing.
- **New look for the starters:** START, JOIN and UPDATE now share PassPad's colours, with numbered
  steps, clear ticks and warnings, and a box with the one address you need.
- **JOIN opens Chrome or Edge first** (Firefox if neither is there), so rumble works.
- **Placeholder name:** the name box now suggests "Matthew Mzizi".
- **Starters never just close any more:** if Tailscale is missing, not running, switched off or signed
  out, START and JOIN say so, start it or open its sign-in page, and keep checking by themselves
  instead of quitting. The same goes for the internet (downloads retry), the PS5 (and its address
  is followed if the router changes it), ports another program is using, a PassPad already running,
  and, for friends, the host's PassPad not being up yet or not having added them.
- **Keeps watch while you play:** a crashing part is restarted (and reported if it keeps crashing),
  and the host window says when Tailscale drops.
- **Problem reports in one keypress:** when something fails, pressing Enter sends the report
  (passwords, user and PC names removed). Until the report service is switched on, it opens a
  pre-filled GitHub issue instead.
- **Updates catch rebuilt releases:** UPDATE-PassPad.cmd now notices a new build even when the
  version number is the same.

## v0.2.3 — the starter works on Windows PowerShell

- **Fixed "No published fingerprint for bun-windows-x64.zip":** GitHub sends checksum files as
  raw binary data, and Windows PowerShell 5.1 then hands them back as bytes instead of text, so the
  starter could never find Bun's fingerprint. They are now read as text.
- **Same fix for MediaMTX, chiaki-ng and `update`:** they read their checksums the same way and would
  have failed next.
- **Joining no longer crashes on an empty `join.txt`:** an empty saved host address made the
  friend-side script stop with a PowerShell error instead of asking for the address.

## v0.2.2 — ping and fps on screen

- **Ping and fps on screen:** a thin white readout in the top-left corner of the video, always
  visible while you play.

## v0.2.1 — less lag

- **Faster controls:** every button press and stick move is sent the instant it happens, with
  no more waiting up to 8 ms to batch it.
- **No more network batching:** turned off the TCP setting (Nagle's algorithm) that could hold
  small input messages back by up to ~40 ms.
- **Less wasted traffic:** stick movements are rounded to the precision the PS5 actually reads, so
  tiny wobbles from cheap controllers no longer flood the connection.
- **Quicker recovery:** if a packet goes missing, the controller state is resent within 100 ms
  (was 200 ms).
- **Frozen picture fixed faster:** a stuck video asks for a fresh frame after 0.45 s (was 0.7 s).
- **Less stale video:** the video server keeps a shorter backlog, so after a hiccup you see what's
  happening now instead of catching up on old frames.
- **Snappier host laptop:** the PassPad server now runs at higher priority, like the video service.
- **New connection meter:** a chip at the top shows fps, packet loss and jitter, green, amber or
  red, so you can tell whether lag comes from the internet or the PS5.

## v0.2.0 — PassPad is born

The first version of PassPad, a private fork of PlayGTA by
[@germanfndez](https://github.com/germanfndez).

- **Share your PS5 with 1–4 friends** over Tailscale, right in the browser. Nothing is opened to
  the internet.
- **You stay in charge:** friends' controllers are locked until you pass them the pad. A
  countdown (10/12/15 minutes or your own length) hands it back automatically, and `Esc` takes it
  back instantly.
- **Ask for the pad:** friends can request a turn, and the host hears a chime.
- **1080p at 60 fps**, dropping to 720p by itself if 1080p won't start.
- **Everyone types their own name** when they open the page.
- **One-click setup for the host:** START-PassPad installs Tailscale, finds the PS5, sets up the
  firewall, walks through pairing and adds a desktop shortcut. Extras: `doctor`, `setup`,
  `update`, `autostart`.
- **One-click join for friends:** JOIN-PassPad.
- **Screenshots and clips** from the page.
- **Works with off-brand controllers:** Back+Y, L3+R3 or Tab act as the touchpad, and the stick
  dead zone is adjustable.
- **When something breaks:** a panel with "Copy details" and "Report on GitHub" (passwords are
  removed automatically), plus logs saved on the host.
- **Polished UI:** hover and click animations, a live input view for the host, works on small
  screens.
- **Lighter on memory:** fixed an audio leak, clips are capped at 5 minutes, and the video
  decoder is freed when the picture stops.
