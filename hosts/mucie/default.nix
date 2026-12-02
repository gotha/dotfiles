{ lib, username, ... }:
let
  wireguard = import ../../config/wireguard.nix;

  # The MDM installs and replaces these, and most of them update themselves as
  # well, so Homebrew cannot write over them: that needs App Management rights
  # the terminal does not have.
  externallyManaged = [
    "1password"
    "claude"
    "discord"
    "firefox"
    "google-chrome"
    "raycast"
    "slack"
  ];
in
{
  # macOS host configuration for mucie
  # This is a minimal host configuration for Darwin systems
  # Most configuration is handled by the platypus distro

  _module.args = {
    inherit wireguard;
  };

  imports = [
    ./internal.nix
    ./wireguard.nix
  ];

  custom.homebrew.disabledCasks = externallyManaged;

  # Back into the Brewfile by hand, since nix-darwin's cask submodule has no
  # `pin`: listed, so cleanup leaves them be, and pinned, so an install only
  # ever happens when the app is missing.
  homebrew.extraConfig = lib.concatMapStrings (cask: ''
    cask "${cask}", pin: true
  '') externallyManaged;

  # Disable MCP servers that are either unreachable without VPN
  # (Grafana, Tempo), unused on this host (Gcloud), or
  # that we prefer not to load by default (Playwright).
  home-manager.users.${username}.programs.mcp = {
    enableAsana = false;
    enableDissona = false;
    enableGcloud = false;
    enableGrafana = false;
    enablePlaywright = false;
    enableTempo = false;
  };
}
