# HTPC: Plex HTPC and YouTube TV

Two 10-foot apps turn a desktop into a TV box driven by the arrow keys,
`Enter` and `Esc`/`Backspace`, with no mouse:

- **Plex HTPC** (`programs.plex-htpc`) for the Plex library.
- **YouTube TV** (`programs.youtube-tv`), YouTube's TV interface in Chrome.

Both are enabled on phoenix (`modules/hosts/phoenix.nix`) and on every
Intel Mac (`modules/_darwin/intel-workstation-home.nix`), so a new
hackintosh gets them on its first switch. Switch between them with
`Ctrl+Alt+Tab` ([Switching](#switching)).

## Switching

`programs.htpc-switch` (`modules/_hm/workstation-desktop/htpc-switch.nix`)
binds `Ctrl+Alt+Tab` on both platforms. With Plex HTPC in front it brings
up YouTube TV; from anywhere else it brings up Plex HTPC. Whichever is not
running gets started. `Cmd+Tab` and `Alt+Tab` still work as usual.

- **Linux (niri)**: a niri key binding runs `htpc-switch`, which finds the
  windows with `niri msg windows`: Plex HTPC by an app ID containing `plex`,
  YouTube TV by the `youtube-tv` app ID its launcher sets with `--class`.
  Change the keys with `programs.htpc-switch.niriKeys`.
- **macOS (Hammerspoon)**: `~/.config/hammerspoon/init.lua` binds the
  hotkey, and a login agent starts Hammerspoon (the Homebrew cask). The
  YouTube TV Chrome shares Chrome's bundle ID, so it is found by its
  `--user-data-dir`. Change the key with
  `programs.htpc-switch.hammerspoonKey.{mods,key}`. The first time
  Hammerspoon starts it may show its preferences window; the hotkey does
  not need the Accessibility permission. The config reloads itself after a
  switch.

## Plex HTPC

`modules/_hm/workstation-desktop/plex-htpc.nix`. On Linux it installs
nixpkgs' `plex-htpc` (unfree, x86_64-linux only). On macOS, Home Manager
cannot install casks, so `modules/_darwin/homebrew.nix` adds the
`plex-htpc` Homebrew cask (a universal build) whenever the option is on.
Sign in to Plex once on each machine.


### Remote control

The IR remote's USB receiver (HAOBO, 4842:0001) and similar remotes act as
keyboards, so arrows, OK (Enter) and Back already drive both apps. Its
**Home** button sends `KEY_HOMEPAGE`, which also runs the switch:

- **Linux**: niri binds `XF86HomePage` (in `niriKeys`).
- **macOS**: there is no key code Hammerspoon can bind for it (HID consumer
  "AC Home"), so a Karabiner-Elements rule turns it into Ctrl+Option+Tab.
  Home Manager activation merges the rule into
  `~/.config/karabiner/karabiner.json` with `karabiner-merge-rule`, leaving
  settings made in the Karabiner app alone; a symlinked `karabiner.json`
  is skipped. Setting `programs.htpc-switch.karabinerRemoteHome = false`
  removes the rule at the next switch.

If a remote's Home button sends plain `KEY_HOME` instead, it is not bound:
that is the keyboard Home key, which apps need for themselves.

## YouTube TV

`modules/_hm/workstation-desktop/youtube-tv.nix` opens
`https://www.youtube.com/tv` in stock Google Chrome.

### How it works

YouTube serves `youtube.com/tv` only to TVs. Chrome is started with a
Samsung Smart-TV user agent, which gets the official TV interface:

- **No third-party code**: no adblocker, SponsorBlock or injected script, so
  a YouTube Premium account sees an ordinary browser.
- **Separate profile**: `--user-data-dir` keeps the YouTube login apart from
  everyday browsing. It lives in
  `~/Library/Application Support/YouTubeTV` on macOS and
  `~/.config/youtube-tv-profile` on Linux.
- **Phone casting**: automatic LAN discovery (DIAL) is not available in a
  browser. Pair a phone once with *Settings → Link with TV code* in the TV
  interface.

Compared with VacuumTube, this gives up adblocking, SponsorBlock, DeArrow,
gamepad-to-key mapping and DIAL discovery.

### Launching

- **macOS**: *YouTube TV* in Spotlight, Launchpad or `~/Applications/Home
  Manager Apps`; drag it to the Dock if wanted. The app runs
  `open -na "Google Chrome" --args …`, so a second Chrome instance starts for
  the separate profile while everyday Chrome keeps running. Chrome comes from
  the `google-chrome` Homebrew cask.
- **Linux**: *YouTube TV* in the application launcher, or `youtube-tv` in a
  shell. It uses `programs.google-chrome.package`.

### Window mode

By default Chrome opens a fullscreen app window (`--app=<url>
--start-fullscreen`), so `Cmd+Tab` (macOS) or `Alt+Tab` (Linux) switches
to Plex HTPC and back. Set `programs.youtube-tv.kiosk = true` for `--kiosk`
instead, which keeps the screen on YouTube until Chrome quits (`Cmd+Q`).

### YouTube TV options

| Option | Default |
|---|---|
| `enable` | `false` |
| `url` | `https://www.youtube.com/tv` |
| `userAgent` | Samsung Tizen 5.0 Smart-TV user agent |
| `kiosk` | `false` |
| `package` (Linux) | `config.programs.google-chrome.package` |
| `darwinChromeApp` (macOS) | `"Google Chrome"` |
