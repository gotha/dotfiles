# Downloads belong on the storage disk, not on the root filesystem the shared
# module defaults to - this box has a terabyte of spinning rust mounted at
# /mnt/storage and that is where the media library already lives.
_: {
  services.transmission.settings = {
    download-dir = "/mnt/storage/Downloads";
    incomplete-dir = "/mnt/storage/Downloads/.incomplete";
  };

  # The upstream module confines the daemon with RootDirectory=/run/transmission
  # and binds in only its config dir, download-dir and incomplete-dir. Anything
  # else is simply absent: setting a torrent's location to /mnt/storage/Video
  # downloads happily and then fails at the final move with
  #
  #   Couldn't move ... to '/mnt/storage/Video/Movies/': Read-only file system
  #
  # which names a path that is mounted rw on the host. Bind the whole disk so
  # per-torrent locations anywhere under it work.
  systemd.services.transmission.serviceConfig.BindPaths = [ "/mnt/storage" ];
}
