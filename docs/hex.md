# Hex dictation

`modules/aspects/hex-dictation.nix` installs Anomaly's
[Hex](https://github.com/anomalyco/hex), local voice dictation, on `phoenix`
through upstream's Home Manager module (`inputs.hex`, decision 0003). Hold the
shortcut, speak, release, and Hex pastes the text.

- **Start:** `systemd --user` `hex.service` is wanted by
  `graphical-session.target`, which `niri-session` starts on phoenix. Outside
  a graphical session it does not run.
- **Model:** none is declared, so Hex's first run asks for one. To pin it,
  set `programs.hex.model` (an id from `hex model list`) and
  `programs.hex.installModel = true`; the download runs from a user service
  once the network is up, never during activation.
- **Settings:** changes made in Hex's window persist; only keys declared in
  `programs.hex.settings` are reapplied on each deploy.
- **Nixpkgs:** Hex builds against its own nixos-unstable pin (it needs rustc
  1.97; 26.05 ships 1.95), so it adds a second nixpkgs to its closure.
- **Macs:** the upstream Nix package is Linux-only, and Hex's macOS build is
  Apple-silicon-only, so the Intel Macs (pyrite, amethyst) use
  [Handy](https://handy.computer/) instead. The shared Darwin Homebrew
  configuration declares the Intel-compatible `handy` cask.

## Handy on Intel Macs

On each Mac, launch Handy after switching. Select a local model (Parakeet V3
is a CPU-based English option) and enable push-to-talk in its settings.
Allow microphone and Accessibility access via macOS when prompted; these
permissions and the model download are not performed by nix-darwin. Keep
cloud post-processing disabled and set the history limit to zero if no local
recording history is wanted. Test a sentence in TextEdit before using it in
a terminal or agent session. See the [Handy setup guide](https://handy.computer/docs).

`checks.phoenix-candidate` asserts Hex is enabled and starts with the graphical
session.
