# One hotkey (Ctrl+Alt+Tab) flips between Plex HTPC and YouTube TV,
# starting whichever is not running (docs/htpc.md#switching).
{ config, lib, options, pkgs, ... }:
let
  cfg = config.programs.htpc-switch;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  youtubeLauncher = config.programs.youtube-tv.launcher;

  # INVARIANT: Plex focused -> YouTube TV; anything else -> Plex. Window
  # matching is by niri app_id: Plex HTPC's contains "plex"; YouTube TV's is
  # "youtube-tv" (--class) or Chrome's app-window id "chrome-www.youtube.com__tv-…".
  niriSwitch = pkgs.writeShellApplication {
    name = "htpc-switch";
    runtimeInputs = [ pkgs.jq config.programs.niri.package or pkgs.niri ];
    text = ''
      windows=$(niri msg --json windows)
      focused=$(niri msg --json focused-window)
      find_window() {
        printf '%s' "$windows" |
          jq -r --arg re "$1" 'map(select((.app_id // "") | test($re; "i"))) | first | .id // empty'
      }
      if printf '%s' "$focused" | jq -e '(.app_id // "") | test("plex"; "i")' >/dev/null; then
        id=$(find_window 'youtube')
        launch=${lib.escapeShellArg youtubeLauncher}
      else
        id=$(find_window 'plex')
        launch=${lib.escapeShellArg (lib.getExe config.programs.plex-htpc.package)}
      fi
      if [ -n "$id" ]; then
        exec niri msg action focus-window --id "$id"
      fi
      exec "$launch"
    '';
  };

  hsMods = "{ " + lib.concatMapStringsSep ", " (m: ''"${m}"'') cfg.hammerspoonKey.mods + " }";
in
{
  options.programs.htpc-switch = {
    enable = lib.mkEnableOption "the Plex HTPC / YouTube TV switch hotkey";

    niriKey = lib.mkOption {
      type = lib.types.str;
      default = "Ctrl+Alt+Tab";
      description = "niri key binding (Linux).";
    };

    hammerspoonKey = {
      mods = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "ctrl" "alt" ];
        description = "Hammerspoon modifiers (macOS).";
      };
      key = lib.mkOption {
        type = lib.types.str;
        default = "tab";
        description = "Hammerspoon key (macOS).";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      assertions = [{
        assertion = config.programs.youtube-tv.enable && config.programs.plex-htpc.enable;
        message = "programs.htpc-switch needs programs.youtube-tv and programs.plex-htpc enabled.";
      }];
    }

    (lib.optionalAttrs (options.programs ? niri && options.programs.niri ? settings) {
      home.packages = [ niriSwitch ];
      programs.niri.settings.binds.${cfg.niriKey}.action.spawn = [ (lib.getExe niriSwitch) ];
    })

    (lib.mkIf isDarwin {
      # GOTCHA: the YouTube TV Chrome shares a bundle ID with everyday Chrome,
      # so it is found by its --user-data-dir; pgrep -o picks the main process
      # (renderers carry the flag too). Plex HTPC is the Homebrew cask.
      xdg.configFile."hammerspoon/init.lua".text = ''
        -- htpc-switch: Plex HTPC <-> YouTube TV (docs/htpc.md#switching)
        local function htpcYouTubeApp()
          -- GOTCHA: hs.execute returns (output, status, type, rc); the extra
          -- parentheses pass only the output, not status as a number base.
          local pid = tonumber((hs.execute("/usr/bin/pgrep -o -f 'user-data-dir=.*/YouTubeTV'")))
          return pid and hs.application.applicationForPID(pid)
        end
        hs.hotkey.bind(${hsMods}, "${cfg.hammerspoonKey.key}", function()
          local front = hs.application.frontmostApplication()
          if front and front:name() == "Plex HTPC" then
            local yt = htpcYouTubeApp()
            if yt then
              yt:activate(true)
            else
              hs.task.new(${builtins.toJSON youtubeLauncher}, nil):start()
            end
          else
            hs.application.launchOrFocus("Plex HTPC")
          end
        end)
        -- WHY: a Home Manager switch replaces this file; reload to pick it up.
        htpcConfigWatcher = hs.pathwatcher.new(os.getenv("HOME") .. "/.config/hammerspoon/", hs.reload):start()
      '';

      # WHY: the hotkey only exists while Hammerspoon runs (the cask in
      # modules/_darwin/homebrew.nix); start it at login.
      launchd.agents.hammerspoon = {
        enable = true;
        config = {
          ProgramArguments = [ "/usr/bin/open" "-a" "Hammerspoon" ];
          RunAtLoad = true;
        };
      };
    })
  ]);
}
