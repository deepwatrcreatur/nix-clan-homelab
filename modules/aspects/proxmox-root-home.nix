# Standalone Home Manager configuration for Debian/Proxmox nodes (root@pve-rog,
# root@pve-strix). Replaces the transitional inputs.unified-pve import so
# Proxmox root homes are owned natively by nix-clan-homelab.
{
  config,
  den,
  inputs,
  ...
}:
let
  system = "x86_64-linux";
  fleet = config.homelab;
  emeraldIp = fleet.hosts.emerald.addresses.ip;
  proxmoxPkgs = import inputs.nixpkgs {
    inherit system;
    config.allowUnfree = true;
    overlays = [
      (final: prev: {
        proxmenux = prev.callPackage ../_packages/proxmenux.nix { };
        markit = inputs.nix-markit.packages.${system}.markit;
        leaf = inputs.leaf.packages.${system}.default;
      })
    ];
  };

  mkProxmoxHome = hostName: {
    pkgs = proxmoxPkgs;
    instantiate =
      { pkgs, modules, ... }:
      inputs.home-manager.lib.homeManagerConfiguration {
        inherit pkgs modules;
        extraSpecialArgs = {
          inherit inputs hostName;
          isDesktop = false;
        };
      };
  };
in
{
  den.homes.${system} = {
    "root@pve-strix" = mkProxmoxHome "pve-strix";
    "root@pve-rog" = mkProxmoxHome "pve-rog";
  };

  den.aspects."root@pve-strix".includes = [ den.batteries.define-user ];
  den.aspects."root@pve-rog".includes = [ den.batteries.define-user ];

  den.aspects.root.homeManager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      atticEndpoint = "http://attic-cache:5001";
      atticTokenPath = "${config.home.homeDirectory}/.config/sops/attic-client-token";
      atticTemplate = config.home.file.".config/attic/config.toml".source;
      atticTokenPlaceholder =
        name:
        "@NIX_ATTIC_INFRA_TOKEN_${lib.toUpper (builtins.replaceStrings [ "-" "." ] [ "_" "_" ] name)}_${
          builtins.substring 0 8 (builtins.hashString "sha256" name)
        }@";
      atticTokenSubstitutions = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (
          name: server:
          let
            tokenPath = lib.escapeShellArg server.tokenPath;
            placeholder = lib.escapeShellArg (atticTokenPlaceholder name);
          in
          ''
            if [[ ! -r ${tokenPath} ]]; then
              echo "Attic token is unavailable for ${name}; skipping attic config render and keeping prior file" >&2
              missing_token=1
            else
              token="$(${pkgs.coreutils}/bin/cat ${tokenPath})"
              placeholder=${placeholder}
              escaped_token=$(printf '%s' "$token" | ${pkgs.gnused}/bin/sed 's/[\\&|]/\\&/g')
              ${pkgs.gnused}/bin/sed "s|$placeholder|$escaped_token|g" "$temp_file" > "$temp_file.rendered"
              ${pkgs.coreutils}/bin/mv "$temp_file.rendered" "$temp_file"
            fi
          ''
        ) config.programs.attic-client.servers
      );
    in
    {
      imports = [
        inputs.nix-attic-infra.homeManagerModules.attic-client
        inputs.zellij-vivid-rounded.homeManagerModules.default
        ../_hm/emerald-shell/starship.nix
        ../_hm/emerald-shell/atuin.nix
        ../_hm/emerald-shell/tool-aliases.nix
        ../_hm/emerald-shell/git.nix
      ];

      home.username = "root";
      home.homeDirectory = lib.mkForce "/root";
      home.stateVersion = "25.11";

      nix.package = pkgs.nix;

      home.sessionVariables = {
        NH_FLAKE = "/root/flakes/nix-clan-homelab";
      };

      home.packages = with pkgs; [
        bat
        helix
        just
        proxmenux
        rsync
        sops
      ];

      home.file.".justfile".text = ''
        # Proxmox (Debian) - use home-manager or nh for home-only config
        update:
          home-manager switch --flake $NH_FLAKE#root@$(hostname)

        nh-update:
          nh home switch $NH_FLAKE#root@$(hostname)
      '';

      programs.home-manager.enable = true;
      programs.bash.enable = true;
      programs.fish.enable = true;
      programs.bat.enable = true;
      programs.zellij-vivid-rounded.enable = true;

      programs.nh = {
        enable = true;
        flake = "/root/flakes/nix-clan-homelab";
      };

      programs.git = {
        enable = true;
        settings = {
          user = {
            name = lib.mkForce "Anwer Khan";
            email = lib.mkForce "deepwatrcreatur@gmail.com";
          };
          signing.signByDefault = lib.mkForce true;
          gpg.format = lib.mkForce "ssh";
          user.signingkey = lib.mkForce "~/.ssh/id_ed25519.pub";
        };
      };

      programs.bash.initExtra = lib.mkAfter ''
        # Nix integration for Bash shell (Proxmox only)
        if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
          . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
        fi

        # Source home-manager session variables to ensure PATH is set correctly
        if [ -e /root/.nix-profile/etc/profile.d/hm-session-vars.sh ]; then
          . /root/.nix-profile/etc/profile.d/hm-session-vars.sh
        fi
      '';

      programs.fish.shellInit = lib.mkAfter ''
        # Nix integration for Fish shell (Proxmox only)
        if test -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish
          source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish
        end
      '';

      programs.attic-client = {
        enable = true;
        servers = {
          attic-cache = {
            endpoint = atticEndpoint;
            tokenPath = atticTokenPath;
            aliases = [ "cache" ];
          };
          attic-cache-local = {
            endpoint = atticEndpoint;
            tokenPath = atticTokenPath;
            aliases = [ "local" ];
          };
        };
      };

      # WHY: Home Manager treats even an empty DRY_RUN variable as dry-run
      # mode. The upstream compatibility workaround would skip managed links.
      home.activation.ensureDryRunVariable = lib.mkForce (lib.hm.dag.entryBefore [ "attic-config" ] ":");

      # WHY: materialize Attic token and remote-builder key from system secrets
      # or repo Clan sops vars (using ~/.config/sops/age/keys.txt) before Attic
      # and remote-builder activation run.
      home.activation.userSecretsActivation = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
        ${pkgs.coreutils}/bin/install -d -m 700 "$HOME/.config/sops" "$HOME/.ssh"

        attic_target="$HOME/.config/sops/attic-client-token"
        if [[ -r /run/secrets/attic-client-token ]]; then
          ${pkgs.coreutils}/bin/install -m 600 /run/secrets/attic-client-token "$attic_target"
        elif [[ -r "$SOPS_AGE_KEY_FILE" ]]; then
          tmp_attic="$(${pkgs.coreutils}/bin/mktemp)"
          if ${pkgs.sops}/bin/sops -d --extract '["data"]' ${../../vars/shared/nix-cache-auth/attic-token/secret} > "$tmp_attic" 2>/dev/null && [[ -s "$tmp_attic" ]]; then
            ${pkgs.coreutils}/bin/install -m 600 "$tmp_attic" "$attic_target"
          fi
          ${pkgs.coreutils}/bin/rm -f "$tmp_attic"
        fi

        builder_target="$HOME/.ssh/nix-remote"
        if [[ -r "$SOPS_AGE_KEY_FILE" ]]; then
          tmp_key="$(${pkgs.coreutils}/bin/mktemp)"
          if ${pkgs.sops}/bin/sops -d --extract '["data"]' ${../../vars/shared/nix-remote-builder/key/secret} > "$tmp_key" 2>/dev/null && [[ -s "$tmp_key" ]]; then
            ${pkgs.coreutils}/bin/install -m 600 "$tmp_key" "$builder_target"
          fi
          ${pkgs.coreutils}/bin/rm -f "$tmp_key"
        fi
      '';

      # GOTCHA: the rendered config is a regular file, so a linked home.file
      # made every later activation stop at checkLinkTargets ("would be
      # clobbered", nch-oyl8). Keep the template, but never link it.
      home.file.".config/attic/config.toml".enable = false;

      # WHY: render the tokenized template after userSecretsActivation has
      # materialized the token; keep 0600 permissions and preserve any prior
      # config if no token is available yet.
      home.activation.attic-config = lib.mkForce (
        lib.hm.dag.entryAfter [ "linkGeneration" "userSecretsActivation" ] ''
          config_dir=${lib.escapeShellArg "${config.home.homeDirectory}/.config/attic"}
          config_file="$config_dir/config.toml"
          config_template=${lib.escapeShellArg (toString atticTemplate)}

          # WHY: dry runs log changes without making them (HM contract).
          if [[ -n "''${DRY_RUN:-}" ]]; then
            echo "Would render $config_file from $config_template"
          else
            ${pkgs.coreutils}/bin/mkdir -p "$config_dir"
            umask 077
            missing_token=0
            temp_file="$(${pkgs.coreutils}/bin/mktemp "$config_dir/config.toml.tmp.XXXXXX")"
            trap '${pkgs.coreutils}/bin/rm -f "$temp_file" "$temp_file.rendered"' EXIT
            ${pkgs.coreutils}/bin/cp "$config_template" "$temp_file"
            ${atticTokenSubstitutions}
            if [[ "$missing_token" -eq 0 ]]; then
              ${pkgs.coreutils}/bin/chmod 600 "$temp_file"
              ${pkgs.coreutils}/bin/mv "$temp_file" "$config_file"
            else
              ${pkgs.coreutils}/bin/rm -f "$temp_file"
            fi
            trap - EXIT
          fi
        ''
      );

      # Remote building configuration - offload builds to emerald
      home.activation.setupRemoteBuilder = lib.hm.dag.entryAfter [ "userSecretsActivation" ] ''
        machines_file="/etc/nix/machines"
        machines_content="ssh://deepwatrcreatur@${emeraldIp} x86_64-linux /root/.ssh/nix-remote 8 2 nixos-test,benchmark,big-parallel,kvm - -"

        if [[ ! -f "$machines_file" ]] || ! ${pkgs.gnugrep}/bin/grep -qF "${emeraldIp}" "$machines_file" 2>/dev/null; then
          printf '%s\n' "$machines_content" > "$machines_file"
          ${pkgs.coreutils}/bin/chmod 644 "$machines_file"
          echo "Configured remote builder in $machines_file"
        fi

        if [[ -f "$HOME/.ssh/nix-remote" ]]; then
          ${pkgs.coreutils}/bin/chmod 600 "$HOME/.ssh/nix-remote"
        fi
      '';
    };
}
