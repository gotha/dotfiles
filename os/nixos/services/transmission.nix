# transmission, plus the two directories it expects to already exist.
#
# Split out of ../../../distros/devbox so a distro can have the daemon without
# inheriting the rest of devbox along with it.
{
  config,
  lib,
  pkgs,
  username,
  ...
}:
let
  # Read back rather than restate: a host that overrides either path - see
  # ../../../hosts/lucie/transmission.nix - gets the matching tmpfiles rule
  # without having to repeat itself.
  inherit (config.services.transmission.settings) download-dir incomplete-dir;
in
{
  services.transmission = {
    enable = true;
    package = pkgs.transmission_4;
    user = username;
    group = "users";
    webHome = pkgs.flood-for-transmission;
    openRPCPort = true;
    settings = {
      rpc-bind-address = "0.0.0.0";
      rpc-whitelist-enabled = false;

      # mkDefault so a host can point these somewhere else. They are not only
      # where files land: the upstream module runs the daemon under
      # RootDirectory=/run/transmission and derives its BindPaths= from exactly
      # these two values, so whatever is not named here does not exist inside
      # the daemon's mount namespace at all.
      download-dir = lib.mkDefault "/home/${username}/Downloads";
      incomplete-dir = lib.mkDefault "/home/${username}/Downloads/.incomplete";
      incomplete-dir-enabled = true;
    };
  };

  # transmission does not create download-dir or incomplete-dir itself, and the
  # upstream module only does so when downloadDirPermissions is set, which it is
  # not here. Without these the daemon starts and then fails every torrent.
  systemd.tmpfiles.rules = [
    "d ${download-dir} 0755 ${username} users -"
    "d ${incomplete-dir} 0755 ${username} users -"
  ];
}
