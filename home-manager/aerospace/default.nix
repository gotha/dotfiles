{ config, pkgs, ... }:
let
  firefoxWorkspaces = pkgs.writeShellApplication {
    name = "aerospace-firefox-workspaces";
    runtimeInputs = with pkgs; [
      aerospace
      jq
      coreutils
    ];
    text = builtins.readFile ./firefox-workspaces.sh;
  };
in
{

  home.packages = [
    pkgs.aerospace
    firefoxWorkspaces
  ];

  launchd.agents = {
    aerospace = {
      enable = true;
      config = {
        ProgramArguments = [
          "${pkgs.aerospace}/Applications/AeroSpace.app/Contents/MacOS/AeroSpace"
        ];
        KeepAlive = true;
        RunAtLoad = true;
        ProcessType = "Interactive";
        StandardOutPath = "${config.home.homeDirectory}/Library/Logs/aerospace.log";
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/aerospace.log";
        EnvironmentVariables = {
          PATH = "${pkgs.sketchybar}/bin:${pkgs.aerospace}/bin:/etc/profiles/per-user/${config.home.username}/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        };
      };
    };

    # Wait for restored names and assign each Firefox window once per lifetime.
    aerospace-firefox-workspaces = {
      enable = true;
      config = {
        ProgramArguments = [ "${firefoxWorkspaces}/bin/aerospace-firefox-workspaces" ];
        KeepAlive = true;
        RunAtLoad = true;
        ProcessType = "Background";
        StandardOutPath = "${config.home.homeDirectory}/Library/Logs/aerospace-firefox-workspaces.log";
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/aerospace-firefox-workspaces.log";
      };
    };

    # Untrusted, the app runs `tccutil reset Accessibility` on itself and exits
    # 0. KeepAlive = true would respawn it every ten seconds, wiping the grant
    # as fast as it could be given.
    swipeaerospace = {
      enable = true;
      config = {
        ProgramArguments = [
          "/Applications/SwipeAeroSpace.app/Contents/MacOS/SwipeAeroSpace"
        ];
        KeepAlive.SuccessfulExit = false;
        RunAtLoad = true;
        ProcessType = "Interactive";
        StandardOutPath = "${config.home.homeDirectory}/Library/Logs/swipeaerospace.log";
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/swipeaerospace.log";
      };
    };
  };

  xdg.configFile."aerospace/aerospace.toml".source = ./aerospace.toml;

  # SwipeAeroSpace, installed as a Homebrew cask rather than from nixpkgs:
  # it needs an Accessibility grant, and macOS keys that to the binary, so a
  # stable /Applications path keeps the grant across upgrades where a store
  # path would not. The misspelled directory is upstream's.
  #
  # Four-finger swipes, not three: TrackpadThreeFingerDrag is on, and the app
  # reads raw multitouch, so three fingers would switch workspace during every
  # window drag. os/darwin/system.nix turns off the native four-finger Spaces
  # swipe so only this listens there.
  xdg.configFile."swipeareospace/config.toml".source = ./swipeaerospace.toml;

}
