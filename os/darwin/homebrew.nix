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
