# HTPC: Plex HTPC and YouTube TV

Two 10-foot apps turn a desktop into a TV box driven by the arrow keys,
`Enter` and `Esc`/`Backspace`, with no mouse:

- **Plex HTPC** (`programs.plex-htpc`) for the Plex library.
- **YouTube TV** (`programs.youtube-tv`), YouTube's TV interface in Chrome.

Both are enabled on phoenix (`modules/hosts/phoenix.nix`) and on every
Intel Mac (`modules/_darwin/intel-workstation-home.nix`), so a new
hackintosh gets them on its first switch. Switch between them with
`Cmd+Tab` (macOS) or `Alt+Tab` (Linux).

## Plex HTPC

`modules/_hm/workstation-desktop/plex-htpc.nix`. On Linux it installs
nixpkgs' `plex-htpc` (unfree, x86_64-linux only). On macOS, Home Manager
cannot install casks, so `modules/_darwin/homebrew.nix` adds the
`plex-htpc` Homebrew cask (a universal build) whenever the option is on.
Sign in to Plex once on each machine.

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
