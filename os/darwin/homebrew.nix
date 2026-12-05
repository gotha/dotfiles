{ config, lib, ... }:
let
  cfg = config.custom.homebrew;

  casks = [
    "1password"
    "alacritty"
    "audacity"
    "chromium"
    "claude"
    "dbeaver-community"
    "discord"
    "firefox"
    "google-chrome"
    "gimp"
    "inkscape"
    "karabiner-elements"
    "keka"
    "keycastr"
    "kitty"
    # Trackpad swipes between AeroSpace workspaces. nixpkgs has
    # swipeaerospace, but there is no cache hit for it and building from
    # source drags in the whole Swift toolchain, which fails to link
    # swift-collections on aarch64-darwin.
    "mediosz/tap/swipeaerospace"
    "nextcloud"
    "openwhispr"
    "rar"
    "raycast"
    "slack"
    "spotify"
    "transmission"
    "utm"
    "viber"
    "vlc"
    "zoom"
  ];

  taps = [
    "fujiapple852/trippy"
    "FelixKratz/formulae"
    "jundot/omlx"
    "mediosz/tap"
  ];

  brews = [
    "go"
    "gofumpt"
    "gopls"
    "git-secrets"
    "helm"
    "jundot/omlx/omlx"
    "nowplaying-cli"
    "trippy"
    "watchman"
  ];

  mkDisabledOption =
    kind:
    lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "${kind} from the list above that this host does not want Homebrew to track.";
    };
in
{
  options.custom.homebrew = {
    disabledCasks = mkDisabledOption "Casks";
    disabledTaps = mkDisabledOption "Taps";
    disabledBrews = mkDisabledOption "Brews";
  };

  config = {
    environment.systemPath = [ "/opt/homebrew/bin" ];

    homebrew = {
      enable = true;
      onActivation = {
        autoUpdate = true;
        upgrade = true;
        cleanup = "uninstall";
      };
      global.brewfile = true;
      masApps = { };
      casks = lib.subtractLists cfg.disabledCasks casks;
      taps = lib.subtractLists cfg.disabledTaps taps;
      brews = lib.subtractLists cfg.disabledBrews brews;
    };
  };
}
