# YouTube's 10-foot TV interface (youtube.com/tv) in stock Google Chrome, for
# arrow-key control from the couch. Used by phoenix and every Intel Mac.
# WHY: YouTube refuses youtube.com/tv to desktop browsers; a Smart-TV user
# agent gets the official TV UI with no adblockers or injected scripts, so a
# YouTube Premium account sees an ordinary browser (docs/htpc.md).
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.youtube-tv;
  inherit (pkgs.stdenv.hostPlatform) isDarwin;

  # A separate profile keeps the YouTube login apart from everyday browsing.
  profileDir =
    if isDarwin then
      "${config.home.homeDirectory}/Library/Application Support/YouTubeTV"
    else
      "${config.xdg.configHome}/youtube-tv-profile";

  # GOTCHA: --app mode lets Cmd+Tab / Alt+Tab switch to Plex HTPC and back;
  # --kiosk locks the screen to YouTube until Chrome quits.
  modeFlags =
    if cfg.kiosk then
      [ "--kiosk" cfg.url ]
    else
      [ "--app=${cfg.url}" "--start-fullscreen" ];

  chromeArgs = [
    "--no-first-run"
    "--disable-infobars"
    "--user-data-dir=${profileDir}"
    "--user-agent=${cfg.userAgent}"
  ]
  # WHY: a stable Wayland app_id, so programs.htpc-switch finds the window
  # in --kiosk mode too (it is Chrome's own id otherwise).
  ++ lib.optional (!isDarwin) "--class=youtube-tv"
  ++ modeFlags;

  args = lib.escapeShellArgs chromeArgs;

  # WHY: `open -n` starts a second Chrome instance for the separate profile
  # even while everyday Chrome is running, and activates it like an app.
  darwinApp = pkgs.runCommand "youtube-tv-app" { } ''
    app="$out/Applications/YouTube TV.app/Contents"
    mkdir -p "$app/MacOS"
    cat > "$app/Info.plist" <<'EOF'
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>CFBundleName</key><string>YouTube TV</string>
      <key>CFBundleDisplayName</key><string>YouTube TV</string>
      <key>CFBundleIdentifier</key><string>org.nix-community.home.youtube-tv</string>
      <key>CFBundleExecutable</key><string>youtube-tv</string>
      <key>CFBundlePackageType</key><string>APPL</string>
      <key>CFBundleVersion</key><string>1</string>
      <key>LSUIElement</key><true/>
    </dict>
    </plist>
    EOF
    cat > "$app/MacOS/youtube-tv" <<'EOF'
    #!/bin/sh
    exec /usr/bin/open -na ${lib.escapeShellArg cfg.darwinChromeApp} --args ${args}
    EOF
    chmod +x "$app/MacOS/youtube-tv"
    mkdir -p "$out/bin"
    ln -s "$app/MacOS/youtube-tv" "$out/bin/youtube-tv"
  '';

  linuxCommand = pkgs.writeShellScriptBin "youtube-tv" ''
    exec ${lib.getExe cfg.package} ${args} "$@"
  '';
in
{
  options.programs.youtube-tv = {
    enable = lib.mkEnableOption "the YouTube TV (youtube.com/tv) launcher";

    url = lib.mkOption {
      type = lib.types.str;
      default = "https://www.youtube.com/tv";
      description = "Page to open.";
    };

    userAgent = lib.mkOption {
      type = lib.types.str;
      default = "Mozilla/5.0 (SMART-TV; Linux; Tizen 5.0) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/2.2 Chrome/63.0.3239.84 TV Safari/537.36";
      description = "Smart-TV user agent that unlocks youtube.com/tv.";
    };

    kiosk = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Use Chrome's --kiosk mode instead of a fullscreen --app window.
        Kiosk mode cannot be switched away from until Chrome quits.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = config.programs.google-chrome.package or pkgs.google-chrome;
      defaultText = lib.literalExpression "config.programs.google-chrome.package";
      description = "Chrome to launch on Linux.";
    };

    launcher = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = if isDarwin then "${darwinApp}/bin/youtube-tv" else lib.getExe linuxCommand;
      defaultText = lib.literalExpression "<youtube-tv launcher>";
      description = "Command that starts YouTube TV (used by programs.htpc-switch).";
    };

    darwinChromeApp = lib.mkOption {
      type = lib.types.str;
      default = "Google Chrome";
      description = "Chrome application `open -a` launches on macOS (the Homebrew cask).";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf isDarwin { home.packages = [ darwinApp ]; })
    (lib.mkIf (!isDarwin) {
      home.packages = [ linuxCommand ];
      xdg.desktopEntries.youtube-tv = {
        name = "YouTube TV";
        genericName = "YouTube for the TV";
        exec = "${lib.getExe linuxCommand}";
        icon = "video-display";
        categories = [ "AudioVideo" "Video" ];
        terminal = false;
      };
    })
  ]);
}
