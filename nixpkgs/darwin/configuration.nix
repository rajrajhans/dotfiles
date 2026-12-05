{ config, ... }:

{
  # Nix is managed by Determinate Nix, not nix-darwin.
  # See: https://github.com/DeterminateSystems/nix-installer
  # Experimental features, the official cache, and trusted users are configured
  # by the Determinate installer; per-host overrides go in /etc/nix/nix.custom.conf.
  nix.enable = false;

  # Required for `homebrew` and other options that act on a specific user.
  system.primaryUser = "rajrajhans";

  # Set once on install; do not change without reading darwin-rebuild changelog.
  system.stateVersion = 6;

  # Keyboard
  system.keyboard.enableKeyMapping = false;

  # Add ability to used TouchID for sudo authentication
  security.pam.services.sudo_local.touchIdAuth = true;

  # The tailnet-sidecar PAC is served over http (not file://) by a caddy launchd agent
  # in home-manager, because Chrome refuses to load PAC scripts from file:// URLs. The
  # PAC source of truth is tailnet-sidecar/tailnet-sidecar.pac. The system auto-proxy is
  # pointed at that http URL by the postActivation hook below.

  # System preferences — captured from System Settings.
  system.defaults = {
    dock = {
      autohide = true;
      tilesize = 76;
      wvous-br-corner = 1;  # bottom-right hot corner disabled
    };
    finder = {
      ShowPathbar = true;
      ShowStatusBar = true;
      FXPreferredViewStyle = "Nlsv";  # list view
      FXEnableExtensionChangeWarning = false;
    };
    menuExtraClock = {
      ShowSeconds = true;
      Show24Hour = false;
      ShowAMPM = false;
      ShowDate = 2;          # 0 auto, 1 always, 2 never
      ShowDayOfWeek = false;
    };
    NSGlobalDomain = {
      AppleShowAllExtensions = true;
      AppleInterfaceStyle = "Dark";
      KeyRepeat = 2;            # min UI slider; lower = faster repeats
      InitialKeyRepeat = 15;    # min UI slider; lower = shorter delay
      ApplePressAndHoldEnabled = false;  # so held keys repeat instead of showing accent picker
      "com.apple.keyboard.fnState" = true;  # F1–F12 act as standard function keys, not media keys
    };
    CustomUserPreferences = {
      # fn key does nothing (0=nothing, 1=input source, 2=emoji, 3=dictation).
      # Not a typed nix-darwin option, so set via NSGlobalDomain raw.
      NSGlobalDomain.AppleFnUsageType = 0;
      # Control-Command-T opens the one-off title dialog for the current iTerm tab.
      "com.googlecode.iterm2".NSUserKeyEquivalents = {
        "Edit Tab Title" = "^@t";
      };
      # Disable built-in screenshot shortcuts (using Shottr instead),
      # free ⌘Space for Raycast, and disable the ⌘Esc Game Overlay.
      # symbolichotkeys IDs: 28=save screen, 29=copy screen, 30=save area,
      # 31=copy area, 64=show Spotlight search (⌘Space),
      # 184=screenshot/recording options (⇧⌘5), 260=Game Overlay (⌘Esc),
      # 60=previous input source (⌃Space; skhd below uses it for Obsidian).
      "com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
        "60" = { enabled = false; };
        "28" = { enabled = false; };
        "29" = { enabled = false; };
        "30" = { enabled = false; };
        "31" = { enabled = false; };
        "64" = { enabled = false; };
        "184" = { enabled = false; };
        "260" = { enabled = false; };
      };
      # No .DS_Store files on SMB/network shares (shared edit storage).
      "com.apple.desktopservices".DSDontWriteNetworkStores = true;
    };
  };

  # SMB client: skip packet signing, which throttles throughput to NAS/edit storage.
  # Takes effect on the next mount (disconnect and reconnect existing shares).
  environment.etc."nsmb.conf".text = ''
    [default]
    signing_required=no
  '';

  # Global app hotkeys; each toggles: shows the app, or hides it when it's in front.
  # skhd needs Accessibility (System Settings > Privacy &
  # Security) once, and again when its nix store path changes.
  services.skhd = {
    enable = true;
    skhdConfig = ''
      ctrl - space : lsappinfo info "$(lsappinfo front)" | grep -q '"md.obsidian"' && osascript -e 'tell application "System Events" to set visible of process "Obsidian" to false' || open -a Obsidian
    '';
  };

  # Homebrew (managed via nix-homebrew). GUI apps and a couple of CLIs that
  # aren't in nixpkgs or that we specifically want from brew.
  homebrew = {
    enable = true;
    onActivation = {
      # Activation only installs what's missing; it must not refresh taps or
      # upgrade (which quits/restarts running apps). `./setup_nix.sh --upgrade`
      # does `brew update && brew upgrade` explicitly.
      autoUpdate = false;
      upgrade = false;
      # "uninstall" removes brews/casks not in this file; preferences in
      # ~/Library/... are left intact (unlike "zap").
      cleanup = "uninstall";
    };

    taps = [
      "lihaoyun6/tap"
    ];

    casks = [
      # browsers
      "google-chrome"
      "firefox"

      # dev tools
      "iterm2"
      "cursor"
      "t3-code"
      "antigravity-cli"  # provides `agy`
      "sublime-text"
      "docker"
      "dbeaver-community"

      # utility tools
      "bitwarden"
      "maccy"
      "rectangle"
      "stats"
      "cloudflare-warp"
      "tailscale-app"
      "obsidian"
      "notion"
      "shottr"
      "transmission"
      "itsycal"
      "monitorcontrol"
      "raycast"
      "lihaoyun6/tap/quickrecorder"
      "fluidvoice"
    ];
  };

  # Copy home-manager-installed .app bundles into /Applications/Nix Apps so
  # Spotlight, Launchpad, and the Dock can find them. Nix store paths and the
  # ~/Applications/Home Manager Apps symlink chain are not indexed by Launch
  # Services, so plain symlinks do not show up in search.
  system.activationScripts.nixApps.text = ''
    nixAppsDir="/Applications/Nix Apps"
    hmAppsDir="/Users/${config.system.primaryUser}/Applications/Home Manager Apps"

    rm -rf "$nixAppsDir"
    mkdir -p "$nixAppsDir"

    if [ -d "$hmAppsDir" ]; then
      find "$hmAppsDir" -maxdepth 1 -name '*.app' | while read -r app; do
        target=$(readlink -f "$app")
        name=$(basename "$app")
        echo "copying $name to $nixAppsDir" >&2
        cp -R "$target" "$nixAppsDir/$name"
      done
    fi
  '';

  # Enable the tailnet-sidecar PAC as the system auto-proxy for every network service.
  # NOTE: this MUST live in the `postActivation` hook — nix-darwin silently ignores
  # arbitrarily-named system.activationScripts entries (only its predefined hooks run),
  # which is why an earlier `system.activationScripts.tailnetSidecarProxy` never applied.
  system.activationScripts.postActivation.text = ''
    pacURL="http://127.0.0.1:1056/tailnet-sidecar.pac"

    /usr/sbin/networksetup -listallnetworkservices | /usr/bin/tail -n +2 | while IFS= read -r service; do
      [ -n "$service" ] || continue

      # networksetup prefixes disabled services with "*".
      service="''${service#\*}"

      echo "configuring auto proxy for $service" >&2
      /usr/sbin/networksetup -setautoproxyurl "$service" "$pacURL" || true
      /usr/sbin/networksetup -setautoproxystate "$service" on || true
    done

    # skhd keeps its old bindings when /etc/skhdrc is relinked; restart it to load new ones.
    /bin/launchctl kickstart -k "gui/$(/usr/bin/id -u ${config.system.primaryUser})/org.nixos.skhd" || true
  '';
}
