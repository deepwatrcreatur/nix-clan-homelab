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
  Apple-silicon-only, so the Intel Macs (pyrite, amethyst) do not get it.

`checks.phoenix-candidate` asserts Hex is enabled and starts with the graphical
session.
