# GlitchTip - errors, traces and logs for the Sentry client SDKs, public at
# sentry.dissona.app. bastion terminates TLS and proxies here over WireGuard;
# see hosts/bastion/nginx.nix.
#
# Chosen over self-hosted Sentry, which wants 16 GB of RAM and 88 containers
# for the same three signals. What that trades away: profiling, session replay,
# release health, and a raw OTLP receiver - an OTel collector has to go through
# a Sentry SDK, or to the Tempo and Loki endpoints in observability.nix.
{ config, ... }:
let
  domain = "sentry.dissona.app";
in
{
  # SECRET_KEY plus the SMTP login. One file rather than three secrets, since
  # systemd takes a single EnvironmentFile - and it reads it as root, before
  # dropping to the glitchtip user, so this needs no owner. Same as slskd.nix.
  sops.secrets.glitchtip_env = {
    sopsFile = ./secrets/glitchtip.env.enc;
    format = "binary";
    mode = "0400";
  };

  services.glitchtip = {
    enable = true;

    # SECRET_KEY, which signs session cookies and password-reset tokens, and
    # EMAIL_HOST_USER / EMAIL_HOST_PASSWORD for the submission login below.
    environmentFiles = [ config.sops.secrets.glitchtip_env.path ];

    settings = {
      GLITCHTIP_DOMAIN = "https://${domain}";

      # Reached from bastion over wg0, which the firewall trusts outright. The
      # port is deliberately not in allowedTCPPorts, so nothing on the LAN or
      # the internet talks to granian directly. The port is below 32768 so that
      # ip_local_port_range can never hand it out before granian binds.
      GRANIAN_HOST = "0.0.0.0";
      GRANIAN_PORT = 27391;

      # Upstream leaves this as "*" and warns about it in its own settings.py.
      ALLOWED_HOSTS = domain;

      # Django compares the browser's https Origin against the scheme it sees,
      # which is http behind bastion. GlitchTip exposes no
      # SECURE_PROXY_SSL_HEADER knob, so without this every POST from the UI,
      # login included, fails the CSRF check.
      CSRF_TRUSTED_ORIGINS = "https://${domain}";

      # Transactions are aggregated in postgres on their own, but individual
      # spans are only kept in DuckDB cold storage, which needs both of these.
      GLITCHTIP_ENABLE_DUCKDB = true;
      GLITCHTIP_COLD_STORAGE_DIR = "${config.services.glitchtip.stateDir}/cold-storage";

      # Alerts and invites go out through bastion's submission port as
      # no-reply@dissona.app, the account the Dissona stack already sends as.
      # Sending from lucie directly would be a residential IP with no SPF or
      # DKIM alignment; bastion has both for this domain.
      EMAIL_HOST = "mail.hgeorgiev.com";
      EMAIL_PORT = 587;
      EMAIL_USE_TLS = true;
      DEFAULT_FROM_EMAIL = "GlitchTip <no-reply@dissona.app>";
    };
  };

  # The secret does not exist until sops-nix has decrypted it.
  systemd.services.glitchtip.after = [ "sops-nix.service" ];
}
