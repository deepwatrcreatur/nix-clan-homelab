# WHY: the operator's macOS preferences, ported from unified's macminim4
# (modules/nix-darwin/default.nix, system-limits.nix, pam.nix and common/).
# macminim4-only parts (external /nix volume, Determinate Nix) stay out.
{ config, lib, pkgs, ... }:
let
  user = config.system.primaryUser;
  # WHY: macOS 26's NeptuneOneWallpaper.appex and Flurry.appex leak tens of GB
  # of memory into WallpaperAgent/swap on Intel + AMD Radeon with dual scaled
  # displays. Pointing Desktop at the bundled static TahoeDark.heic keeps the
  # Tahoe look without NeptuneOneWallpaper, while Idle must use a real
  # screen-saver module (macOS 26 ignores choice.image in Idle): Computer
  # Name.appex links only AppKit (no OpenGL/Metal) and draws pure #000000 black
  # when MESSAGE is set to a space, turning OLED pixels off while keeping HDMI
  # HPD alive.
  configureWallpaperScript = pkgs.writeScript "configure-oled-safe-wallpaper" ''
    #!${pkgs.python3}/bin/python3
    import datetime
    import os
    import plistlib
    import subprocess
    import urllib.parse

    desktop_path = "/System/Library/ExtensionKit/Extensions/NeptuneOneWallpaper.appex/Contents/Resources/TahoeDark.heic"
    saver_path = "/System/Library/ExtensionKit/Extensions/Computer Name.appex"
    fallback_desktop = "/System/Library/Desktop Pictures/Solid Colors/Black.png"
    index_path = os.path.expanduser(
        "~/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
    )

    if not os.path.exists(desktop_path):
        desktop_path = fallback_desktop
    if not os.path.exists(desktop_path) or not os.path.exists(saver_path):
        raise SystemExit(0)

    def image_choice(path):
        url = "file://" + urllib.parse.quote(path)
        cfg = plistlib.dumps(
            {"type": "imageFile", "url": {"relative": url}},
            fmt=plistlib.FMT_BINARY,
        )
        return {
            "Configuration": cfg,
            "Files": [],
            "Provider": "com.apple.wallpaper.choice.image",
        }

    def saver_choice(path):
        url = "file://" + urllib.parse.quote(path)
        cfg = plistlib.dumps(
            {"module": {"relative": url}},
            fmt=plistlib.FMT_BINARY,
        )
        return {
            "Configuration": cfg,
            "Files": [],
            "Provider": "com.apple.wallpaper.choice.screen-saver",
        }

    def choice_matches(section, slot, want):
        choices = section.get(slot, {}).get("Content", {}).get("Choices", [])
        if len(choices) != 1:
            return False
        cur = choices[0]
        if cur.get("Provider") != want["Provider"]:
            return False
        try:
            return plistlib.loads(cur.get("Configuration", b"")) == plistlib.loads(want["Configuration"])
        except Exception:
            return False

    # Set blank MESSAGE (" ") in both user ByHost prefs and the sandboxed
    # Computer Name.appex container so the screen saver renders pure black.
    for domain in ("com.apple.ScreenSaver.Basic", "com.apple.ScreenSaver.Computer-Name"):
        subprocess.run(
            ["/usr/bin/defaults", "-currentHost", "write", domain, "MESSAGE", "-string", " "],
            check=False,
        )
    uuid_out = subprocess.run(
        ["/usr/sbin/ioreg", "-rd1", "-c", "IOPlatformExpertDevice"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout
    host_uuid = None
    for line in uuid_out.splitlines():
        if "IOPlatformUUID" in line and '"' in line:
            parts = line.split('"')
            if len(parts) >= 4:
                host_uuid = parts[3]
                break
    if host_uuid:
        container_byhost = os.path.expanduser(
            "~/Library/Containers/com.apple.ScreenSaver.Computer-Name/Data/Library/Preferences/ByHost"
        )
        os.makedirs(container_byhost, exist_ok=True)
        for domain in ("com.apple.ScreenSaver.Basic", "com.apple.ScreenSaver.Computer-Name"):
            plist_path = os.path.join(container_byhost, f"{domain}.{host_uuid}.plist")
            cur_data = {}
            if os.path.exists(plist_path):
                try:
                    with open(plist_path, "rb") as f:
                        cur_data = plistlib.load(f)
                except Exception:
                    cur_data = {}
            if cur_data.get("MESSAGE") != " ":
                cur_data["MESSAGE"] = " "
                tmp = plist_path + ".tmp"
                with open(tmp, "wb") as f:
                    plistlib.dump(cur_data, f, fmt=plistlib.FMT_BINARY)
                os.replace(tmp, plist_path)

    want_desktop = image_choice(desktop_path)
    want_idle = saver_choice(saver_path)

    os.makedirs(os.path.dirname(index_path), exist_ok=True)
    if os.path.exists(index_path):
        with open(index_path, "rb") as f:
            data = plistlib.load(f)
    else:
        data = {}

    eov = plistlib.dumps({"values": {}}, fmt=plistlib.FMT_BINARY)
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    changed = False

    def make_entry(choice):
        return {
            "Content": {
                "Choices": [choice],
                "EncodedOptionValues": eov,
                "Shuffle": "$null",
            },
            "LastSet": now,
            "LastUse": now,
        }

    for key in ("AllSpacesAndDisplays", "SystemDefault"):
        sec = data.get(key)
        if not isinstance(sec, dict) or sec.get("Type") != "individual" \
                or not choice_matches(sec, "Desktop", want_desktop) \
                or not choice_matches(sec, "Idle", want_idle):
            data[key] = {
                "Desktop": make_entry(want_desktop),
                "Idle": make_entry(want_idle),
                "Type": "individual",
            }
            changed = True

    if data.get("Displays") != {} or data.get("Spaces") != {}:
        data["Displays"] = {}
        data["Spaces"] = {}
        changed = True

    if changed:
        tmp_path = index_path + ".tmp"
        with open(tmp_path, "wb") as f:
            plistlib.dump(data, f, fmt=plistlib.FMT_BINARY)
        os.replace(tmp_path, index_path)
        for proc in ("Flurry", "NeptuneOneWallpaper", "WallpaperAgent"):
            subprocess.run(["/usr/bin/killall", proc], stderr=subprocess.DEVNULL)
  '';
in
{
  security.pam.services.sudo_local.enable = true;

  # WHY: large Nix builds exhaust macOS's default open-file limit.
  # GOTCHA: unified also set nix.settings.max-open-files, a Determinate Nix
  # setting; upstream Nix's nix.conf validation rejects it.
  launchd.daemons.limit-maxfiles = {
    script = "/bin/launchctl limit maxfiles 65536 200000";
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = false;
    };
  };

  system.defaults = {
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      AppleShowScrollBars = "Always";
      "com.apple.swipescrolldirection" = true;
      KeyRepeat = 2;
      InitialKeyRepeat = 15;
      AppleKeyboardUIMode = 3;

      AppleICUForce24HourTime = false;
      AppleMeasurementUnits = "Centimeters";
      AppleMetricUnits = 1;
      AppleTemperatureUnit = "Celsius";

      AppleShowAllFiles = true;
      AppleShowAllExtensions = true;
      "com.apple.springing.enabled" = true;
      "com.apple.springing.delay" = 0.0;

      NSNavPanelExpandedStateForSaveMode = true;
      NSDocumentSaveNewDocumentsToCloud = false;
    };

    LaunchServices.LSQuarantine = false;

    screencapture = {
      location = "~/Pictures/Screenshots";
      disable-shadow = true;
      type = "png";
    };

    smb = {
      NetBIOSName = config.networking.hostName;
      ServerDescription = config.networking.hostName;
    };

    finder = {
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      CreateDesktop = true;
      FXEnableExtensionChangeWarning = true;
      FXPreferredViewStyle = "Nlsv";
      FXRemoveOldTrashItems = true;
      _FXShowPosixPathInTitle = true;
      _FXSortFoldersFirst = true;
      _FXSortFoldersFirstOnDesktop = false;
      NewWindowTarget = "Home";
      QuitMenuItem = true;
      ShowExternalHardDrivesOnDesktop = true;
      ShowMountedServersOnDesktop = true;
      ShowPathbar = true;
      ShowRemovableMediaOnDesktop = true;
      ShowStatusBar = true;
    };

    dock = {
      minimize-to-application = false;
      orientation = "left";
      autohide = true;
      showhidden = true;
      mouse-over-hilite-stack = true;
      show-recents = true;
      mru-spaces = false;
      tilesize = 48;
      largesize = 64;
      magnification = true;
      enable-spring-load-actions-on-all-items = true;
      # GOTCHA: persistent-apps replaces the whole Dock on every switch, so
      # macOS's own items must be listed too. macOS 26 renamed Launchpad Apps.
      # Cask entries are paths, so the casks must already be installed.
      persistent-apps = [
        { app = "/System/Applications/Apps.app"; }
        { app = "/System/Applications/Mission Control.app"; }
      ]
      ++ lib.optionals config.homebrew.enable (
        lib.optional (lib.elem "zen" (map (c: c.name) config.homebrew.casks)) { app = "/Applications/Zen.app"; }
        ++ lib.optional (lib.elem "ghostty" (map (c: c.name) config.homebrew.casks)) { app = "/Applications/Ghostty.app"; }
        ++ lib.optional (lib.elem "plex-htpc" (map (c: c.name) config.homebrew.casks)) { app = "/Applications/Plex HTPC.app"; }
      )
      # WHY: Home Manager copies its apps into the user's ~/Applications.
      ++ lib.optional (config.home-manager.users.${user}.programs.youtube-tv.enable or false) {
        app = "${config.users.users.${user}.home}/Applications/Home Manager Apps/YouTube TV.app";
      };
    };

    trackpad = {
      Clicking = true;
      TrackpadThreeFingerDrag = true;
      TrackpadRightClick = true;
    };

    # GOTCHA: nix-darwin writes CustomSystemPreferences as root, into
    # /var/root's preferences, where none of these take effect. Per-user
    # settings belong here; CustomUserPreferences writes as the primary user.
    CustomUserPreferences = {
      "com.apple.screensaver" = {
        askForPassword = 0;
        # WHY: a static white clock on the screen saver risks OLED burn-in.
        showClock = 0;
        idleTime = 1200;
      };

      "com.apple.menuextra.clock" = {
        Show24Hour = true;
        ShowDate = true;
        ShowDayOfWeek = true;
        IsAnalog = false;
      };

      "com.apple.universalaccess" = {
        mouseDriver = false;
        stickyKey = false;
        slowKey = false;
        switchOnOffKey = false;
        voiceOverOnOffKey = false;
        closeViewTrackpadGestureZoomEnabled = true;
        closeViewScrollWheelToggle = false;
        closeViewZoomFactor = 1.0;
      };

      "com.apple.desktopservices" = {
        DSDontWriteNetworkStores = true;
        DSDontWriteUSBStores = true;
      };

      "com.apple.finder" = {
        DisableAllAnimations = true;
        FXArrangeGroupViewBy = "Name";
        FxDefaultSearchScope = "SCcf";
        WarnOnEmptyTrash = false;
      };


      "org.hammerspoon.Hammerspoon".MJConfigFile = "~/.config/hammerspoon/init.lua";

      "org.p0deje.Maccy" = {
        KeyboardShortcuts_delete = 0;
        KeyboardShortcuts_pin = 0;
        # control+command+v
        KeyboardShortcuts_popup = builtins.toJSON {
          carbonKeyCode = 9;
          carbonModifiers = 4352;
        };
        SUEnableAutomaticChecks = 0;
        enabledPasteboardTypes = [
          "public.png"
          "public.file-url"
          "public.utf8-plain-text"
          "public.rtf"
          "public.tiff"
          "public.html"
        ];
        menuIcon = "clipboard";
        popupPosition = "window";
        searchMode = "fuzzy";
        showFooter = 0;
        showSearch = 1;
        showTitle = 0;
      };

      "com.apple.AppleMultitouchTrackpad" = {
        Clicking = true;
        DragLock = false;
        Dragging = false;
        TrackpadCornerSecondaryClick = false;
        TrackpadPinch = true;
        TrackpadRotate = true;
        TrackpadScroll = true;
        TrackpadFourFingerVertSwipeGesture = 2;
        TrackpadFourFingerHorizSwipeGesture = 2;
        TrackpadThreeFingerVertSwipeGesture = 2;
        TrackpadThreeFingerHorizSwipeGesture = 2;
        TrackpadFiveFingerPinchGesture = 2;
        TrackpadFourFingerPinchGesture = 2;
        TrackpadThreeFingerDrag = true;
        TrackpadThreeFingerTapGesture = false;
        TrackpadTwoFingerDoubleTapGesture = true;
        TrackpadTwoFingerFromRightEdgeSwipeGesture = 3;
        TrackpadHorizScroll = true;
        TrackpadMomentumScroll = true;
        USBMouseStopsTrackpad = false;
        TrackpadHandResting = true;
        TrackpadRightClick = true;
        ActuateDetents = true;
        FirstClickThreshold = true;
        SecondClickThreshold = true;
        ForceSuppressed = false;
        UserPreferences = true;
        version = 12;
      };

      "com.apple.driver.AppleBluetoothMultitouch.trackpad" = {
        Clicking = true;
        DragLock = false;
        Dragging = false;
        TrackpadCornerSecondaryClick = false;
        TrackpadRightClick = true;
        TrackpadScroll = true;
        TrackpadPinch = true;
        TrackpadRotate = true;
        TrackpadMomentumScroll = true;
        TrackpadThreeFingerDrag = true;
        TrackpadThreeFingerTapGesture = false;
        TrackpadThreeFingerVertSwipeGesture = 2;
        TrackpadThreeFingerHorizSwipeGesture = 2;
        TrackpadTwoFingerDoubleTapGesture = true;
        TrackpadTwoFingerFromRightEdgeSwipeGesture = 3;
        TrackpadFourFingerVertSwipeGesture = 2;
        TrackpadFourFingerHorizSwipeGesture = 2;
        TrackpadFourFingerPinchGesture = 2;
        TrackpadFiveFingerPinchGesture = 2;
        TrackpadHandResting = true;
        USBMouseStopsTrackpad = false;
        UserPreferences = true;
        version = 5;
      };

      "com.apple.AppleMultitouchMouse" = {
        MouseButtonMode = "OneButton";
        MouseButtonDivision = 55;
        MouseHorizontalScroll = true;
        MouseVerticalScroll = true;
        MouseMomentumScroll = true;
        MouseOneFingerDoubleTapGesture = false;
        MouseTwoFingerDoubleTapGesture = 3;
        MouseTwoFingerHorizSwipeGesture = 2;
        UserPreferences = true;
        version = true;
      };

      "com.apple.driver.AppleBluetoothMultitouch.mouse" = {
        MouseButtonMode = "OneButton";
        MouseButtonDivision = 55;
        MouseHorizontalScroll = true;
        MouseVerticalScroll = true;
        MouseMomentumScroll = true;
        MouseOneFingerDoubleTapGesture = false;
        MouseTwoFingerDoubleTapGesture = 3;
        MouseTwoFingerHorizSwipeGesture = 2;
        UserPreferences = true;
      };

      "com.apple.driver.AppleHIDMouse" = {
        Button1 = 1;
        Button2 = 2;
        Button3 = 0;
        Button4 = 0;
        Button4Click = 0;
        Button4Force = 0;
        ButtonDominance = 1;
        ScrollH = 1;
        ScrollS = 4;
        ScrollSSize = 30;
        ScrollV = 1;
      };

      "com.apple.dock" = {
        autohide-time-modifier = 0.0;
        autohide-delay = 0.0;
        expose-animation-duration = 0.0;
        springboard-show-duration = 0.0;
        springboard-hide-duration = 0.0;
        springboard-page-duration = 0.0;
        launchanim = 0;
        # WHY: pyrite has no trackpad or Mission Control key, so a hot corner
        # is how it reaches Mission Control (ctrl+up also works).
        wvous-tr-corner = 2;
        wvous-tr-modifier = 0;
        wvous-br-corner = 0;
        # Ctrl + top-left: disable screen saver; ctrl + bottom-left: Launchpad.
        wvous-tl-corner = 6;
        wvous-tl-modifier = 262144;
        wvous-bl-corner = 11;
        wvous-bl-modifier = 262144;
      };
    };
  };

  home-manager.sharedModules = [
    ({ lib, ... }: {
      xdg.configFile."hammerspoon/init.lua".text = lib.mkDefault "";
      home.activation.showLibrary = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        /usr/bin/chflags nohidden ~/Library
      '';
      # GOTCHA: macOS reads screen saver preferences from ByHost (-currentHost),
      # not only ~/Library/Preferences/com.apple.screensaver.plist.
      home.activation.oledSafeWallpaper = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        /usr/bin/defaults -currentHost write com.apple.screensaver askForPassword -int 0
        /usr/bin/defaults -currentHost write com.apple.screensaver showClock -int 0
        /usr/bin/defaults -currentHost write com.apple.screensaver idleTime -int 1200
        ${configureWallpaperScript}
      '';
    })
  ];

  # WHY: no nix-darwin options exist for these. Software Update stays manual:
  # an unplanned macOS update can break a hackintosh's OpenCore setup.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/bin/defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled -bool false
    /usr/bin/defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates -bool false
    /usr/bin/defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool false
    # Hide the Fast User Switching menu item.
    /usr/bin/defaults write /Library/Preferences/.GlobalPreferences.plist MultipleSessionEnabled -bool false
    /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    /usr/bin/killall SystemUIServer || true
  '';
}
