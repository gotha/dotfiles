{
  pkgs,
  systemPackages,
  username,
  ...
}:
{
  nix.settings = {
    trusted-users = [
      "root"
      "@admin"
      "${username}"
    ];
  };

  programs.zsh.enable = true;

  nixpkgs.config.allowUnfree = true;

  environment = {
    shells = with pkgs; [
      bash
      zsh
    ];
    inherit systemPackages;
    systemPath = [ "/opt/homebrew/bin" ];
    pathsToLink = [ "/Applications" ];
    variables = {
      EDITOR = "vi";
    };
  };

  security.pam.services.sudo_local = {
    touchIdAuth = true;
    # Reattach sudo to the GUI bootstrap session so Touch ID works inside
    # tmux/screen; without this, sudo falls back to a password prompt there.
    reattach = true;
  };

  system = {
    primaryUser = username;

    keyboard = {
      nonUS.remapTilde = true; # remap tilde to non-us
      enableKeyMapping = true;
      remapCapsLockToEscape = true;
      #swapLeftCtrlAndFn = true;
    };

    defaults = {
      finder = {
        AppleShowAllExtensions = true;
        AppleShowAllFiles = true;
        _FXShowPosixPathInTitle = true;
        ShowPathbar = true;
        ShowStatusBar = true;
        CreateDesktop = false;
      };
      dock = {
        autohide = true;
        autohide-delay = 5.0; # super slow to show dock; close to disabling it; default is 0.24
        minimize-to-application = true;
        orientation = "left";
        show-process-indicators = true;
        show-recents = false;
        wvous-tl-corner = 2; # top left hot corner - mission control
        wvous-br-corner = 1; # disable bottom right hot corner
        expose-group-apps = true; # fixes issue with small windows in Expose
        persistent-apps = [
          "/System/Applications/System Settings.app"
          "/Applications/Safari.app"
          "/Users/${username}/Applications/Home Manager Apps/kitty.app"
          "/Applications/Chromium.app"
          "/Applications/Firefox.app"
          "/Applications/Slack.app"
          #"/Applications/Spotify.app"
          #"/System/Applications/Music.app"
          "/Applications/1Password.app"
        ];
      };
      NSGlobalDomain = {
        AppleShowAllExtensions = true;
        InitialKeyRepeat = 14;
        KeyRepeat = 1;
        _HIHideMenuBar = true;
      };
      trackpad = {
        Clicking = true; # tap to cick
        TrackpadRightClick = true;
        TrackpadThreeFingerDrag = true;
      };

      # Global-domain (`-g` / NSGlobalDomain) keys that nix-darwin exposes no
      # typed option for — macOS Tahoe "Liquid Glass" tuning. Set via
      # CustomUserPreferences, equivalent to `defaults write -g <key> ...`.
      # Floats (4.0 / 8.0) match the original `-float` writes.
      CustomUserPreferences = {
        NSGlobalDomain = {
          NSSplitViewItemSidebarDefaultsToFloatingAppearance = false;
          NSSplitViewItemGlassMinimumCornerRadius = 4.0;
          NSConvolutionOverride1 = 8.0;
        };

        # TrackpadThreeFingerDrag above makes macOS move its own Spaces swipe,
        # Mission Control and App Expose onto four fingers, since three are
        # spoken for. SwipeAeroSpace has to use four fingers for the same
        # reason - it reads raw multitouch, so three fingers would switch
        # workspace during every window drag - which leaves it fighting the
        # native Spaces swipe. Turn that one off: a four-finger horizontal
        # swipe should move AeroSpace workspaces and nothing else.
        #
        # Mission Control keeps four-finger-up; SwipeAeroSpace's own overview
        # is off in swipeaerospace.toml rather than contend for it.
        #
        # Both domains, because the built-in trackpad and a Magic Trackpad
        # each read their own. nix-darwin's typed `trackpad` options cover
        # neither key, hence CustomUserPreferences.
        "com.apple.AppleMultitouchTrackpad".TrackpadFourFingerHorizSwipeGesture = 0;
        "com.apple.driver.AppleBluetoothMultitouch.trackpad".TrackpadFourFingerHorizSwipeGesture = 0;
      };
    };

    # backwards compat; don't change
    stateVersion = 4;
  };

  # configured group ID to match the current value because nix-darwin change
  # that would otherwise make me re-install
  ids.gids.nixbld = 350;
}
