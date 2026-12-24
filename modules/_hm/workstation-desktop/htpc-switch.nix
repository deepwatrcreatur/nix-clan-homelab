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

  # WHY: macOS gives the remote's Home button (HID consumer "AC Home") no key
  # code Hammerspoon can bind, so Karabiner turns it into the Hammerspoon hotkey.
  karabinerRule = pkgs.writeText "htpc-switch-karabiner-rule.json" (builtins.toJSON cfg.karabinerRule);
  karabinerRuleData = {
    description = "htpc-switch: remote Home button switches Plex HTPC / YouTube TV (nix-clan-homelab)";
    manipulators = [{
      type = "basic";
      from.consumer_key_code = "ac_home";
      to = [{
        key_code = cfg.hammerspoonKey.key;
        modifiers = map (m: { ctrl = "left_control"; alt = "left_option"; cmd = "left_command"; shift = "left_shift"; }.${m} or m) cfg.hammerspoonKey.mods;
      }];
    }];
  };
  karabinerMergeRule = pkgs.writeShellApplication {
    name = "karabiner-merge-rule";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = builtins.readFile ./karabiner-merge-rule.sh;
  };
in
{
  options.programs.htpc-switch = {
    enable = lib.mkEnableOption "the Plex HTPC / YouTube TV switch hotkey";

    niriKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # WHY: XF86HomePage is the Home button on the IR remote's receiver
      # (KEY_HOMEPAGE); docs/htpc.md#remote-control.
      default = [ "Ctrl+Alt+Tab" "XF86HomePage" ];
      description = "niri key bindings (Linux).";
    };

    karabinerRule = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      internal = true;
      default = karabinerRuleData;
      description = "The Karabiner rule (checks.htpc-switch-karabiner tests it).";
    };

    karabinerRemoteHome = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "On macOS, add a Karabiner rule mapping a remote's Home button to the Hammerspoon hotkey.";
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
      programs.niri.settings.binds = lib.genAttrs cfg.niriKeys (_: {
        action.spawn = [ (lib.getExe niriSwitch) ];
      });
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

      # GOTCHA: Karabiner rewrites karabiner.json from its own app, so the rule
      # is merged into the file rather than Home Manager owning it.
      # Turning the option off must take out the rule an earlier switch added.
      home.activation.htpcSwitchKarabiner = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${lib.getExe karabinerMergeRule} ${lib.optionalString (!cfg.karabinerRemoteHome) "--remove"} \
          "$HOME/.config/karabiner/karabiner.json" ${karabinerRule}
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
