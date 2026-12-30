{ config, pkgs, ... }:

let
  domain = "hgeorgiev.com";
  # Additional mailbox domains. Their accounts live in the same passwd-file
  # and /var/vmail tree as hgeorgiev.com - dovecot derives each from the
  # address, so hosting more domains here never means another mail server.
  dissonaDomain = "dissona.app";
  snugbgDomain = "snugbg.org";
  # Written exactly like this in three places that have to agree: the
  # sender map, the TLS policy and the key of the SASL map inside
  # secrets/brevo-smtp-sasl.enc.
  brevoRelay = "[smtp-relay.brevo.com]:587";
  mailHostname = "mail.${domain}";
  certDir = config.security.acme.certs.${mailHostname}.directory;
in
{
  # ============================================================================
  # SOPS Secrets
  # ============================================================================
  sops.secrets = {
    # The dovecot passwd-file, holding one BLF-CRYPT hash per mailbox. It goes
    # through sops rather than environment.etc because the latter stores its
    # content in /nix/store, which is world-readable - the 0600 on the /etc
    # entry would not have protected the hashes from any local user. No
    # cleartext copy is kept; regenerate a hash with
    # `doveadm pw -s BLF-CRYPT -r 11`. See README-mail.md for the full workflow.
    dovecot_users = {
      sopsFile = ./secrets/dovecot-users.enc;
      format = "binary";
      owner = "dovecot2";
      group = "dovecot2";
      mode = "0400";
    };

    dkim_private_key = {
      sopsFile = ./secrets/dkim-key.enc;
      format = "binary";
      owner = "rspamd";
      group = "rspamd";
      mode = "0400";
      path = "/var/lib/rspamd/dkim/${domain}.mail.key";
    };
    dkim_private_key_dissona = {
      sopsFile = ./secrets/dkim-key-dissona.enc;
      format = "binary";
      owner = "rspamd";
      group = "rspamd";
      mode = "0400";
      path = "/var/lib/rspamd/dkim/${dissonaDomain}.mail.key";
    };
    dkim_private_key_snugbg = {
      sopsFile = ./secrets/dkim-key-snugbg.enc;
      format = "binary";
      owner = "rspamd";
      group = "rspamd";
      mode = "0400";
      path = "/var/lib/rspamd/dkim/${snugbgDomain}.mail.key";
    };

    # Postfix's own login for the Brevo relay, as a postfix map. Read with
    # texthash: rather than hash: so that nothing has to run postmap against a
    # path under /run.
    brevo_smtp_sasl = {
      sopsFile = ./secrets/brevo-smtp-sasl.enc;
      format = "binary";
      owner = "postfix";
      group = "postfix";
      mode = "0400";
    };
  };

  # ============================================================================
  # Virtual Mail User
  # ============================================================================
  users = {
    users = {
      vmail = {
        isSystemUser = true;
        uid = 5000;
        group = "vmail";
        home = "/var/vmail";
        createHome = true;
        description = "Virtual mail user";
      };

      # Add postfix and dovecot to the nginx group to read certificates.
      # The milter socket needs no group here - services.rspamd.postfix
      # creates it as rspamd:postfix.
      postfix.extraGroups = [ "nginx" ];
      dovecot2.extraGroups = [ "nginx" ];
    };

    groups.vmail = {
      gid = 5000;
    };
  };

  services = {
    # ============================================================================
    # Rspamd - DKIM Signing & Spam Filtering
    # ============================================================================
    rspamd = {
      enable = true;
      # Binds the rspamd_proxy worker to /run/rspamd/rspamd-milter.sock and
      # points postfix's smtpd_milters at it. Without this the proxy worker
      # falls back to its default localhost:11332 and postfix's milter
      # connection fails - mail then flows unsigned, because
      # milter_default_action is accept.
      postfix.enable = true;
      locals = {
        "dkim_signing.conf" = {
          text = ''
            enabled = true;
            sign_authenticated = true;
            sign_local = true;
            use_domain = "header";
            use_redis = false;
            use_esld = false;
            allow_hdrfrom_mismatch = false;
            allow_hdrfrom_mismatch_sign_networks = false;
            allow_username_mismatch = false;
            sign_networks = "/^(127\\.0\\.0\\.1|::1)$/";
            selector = "mail";
            path = "/var/lib/rspamd/dkim/$domain.$selector.key";
            domain {
              ${domain} {
                selector = "mail";
                path = "/var/lib/rspamd/dkim/${domain}.mail.key";
              }
              ${dissonaDomain} {
                selector = "mail";
                path = "/var/lib/rspamd/dkim/${dissonaDomain}.mail.key";
              }
              ${snugbgDomain} {
                selector = "mail";
                path = "/var/lib/rspamd/dkim/${snugbgDomain}.mail.key";
              }
            }
          '';
        };
        "worker-proxy.inc" = {
          text = ''
            milter = yes;
            timeout = 120s;
            count = 4;
            max_retries = 5;
            discard_on_reject = false;
            quarantine_on_reject = false;
            spam_header = "X-Spam";
            reject_message = "This message is likely spam";
          '';
        };
        "worker-controller.inc" = {
          text = ''
            password = "$2$abc123abc123abc123abc123abc123ab$abc123abc123abc123abc123abc123abc123abc123abc123";
            enable_password = "$2$abc123abc123abc123abc123abc123ab$abc123abc123abc123abc123abc123abc123abc123abc123";
            secure_ip = "127.0.0.1";
            secure_ip = "::1";
          '';
        };
        # Disable modules we don't need for basic DKIM signing
        "classifier-bayes.conf" = {
          text = ''
            enabled = false;
          '';
        };
      };
    };

    # ============================================================================
    # Postfix - SMTP Server
    # ============================================================================
    postfix = {
      enable = true;

      settings.main = {
        # Basic settings
        myhostname = mailHostname;
        mydomain = domain;
        myorigin = domain;
        # Note: domain is NOT in mydestination because it's in virtual_mailbox_domains
        mydestination = [
          "localhost"
          mailHostname
        ];
        inet_interfaces = "all";
        inet_protocols = "ipv4";
        mynetworks_style = "host";

        # +tag subaddressing: a lookup of user+tag@domain that misses falls back
        # to user@domain, so testuser+test1@, testuser+test2@ etc. all land in
        # the one testuser mailbox while keeping the tag visible in the headers.
        # Global across all three domains; none has a literal + in a local part.
        recipient_delimiter = "+";

        # TLS settings for incoming connections (server)
        smtpd_tls_chain_files = [
          "${certDir}/key.pem"
          "${certDir}/fullchain.pem"
        ];
        smtpd_tls_security_level = "may";
        smtpd_tls_auth_only = "yes";
        smtpd_tls_loglevel = 1;
        smtpd_tls_received_header = "yes";
        smtpd_tls_protocols = "!SSLv2, !SSLv3, !TLSv1, !TLSv1.1";

        # TLS settings for outgoing connections (client)
        smtp_tls_security_level = "may";
        smtp_tls_loglevel = 1;
        smtp_tls_protocols = "!SSLv2, !SSLv3, !TLSv1, !TLSv1.1";

        # Mail from dissona.app is handed to Brevo; every other sender still
        # goes straight to the recipient's server.
        sender_dependent_relayhost_maps = "hash:/var/lib/postfix/conf/relayhost_by_sender";
        smtp_sasl_auth_enable = "yes";
        smtp_sasl_password_maps = "texthash:${config.sops.secrets.brevo_smtp_sasl.path}";
        # The default here is "noplaintext, noanonymous", which rules out every
        # mechanism Brevo offers.
        smtp_sasl_security_options = "noanonymous";
        # smtp_tls_security_level is "may" for the internet at large, which
        # would hand the password over in the clear if STARTTLS failed.
        smtp_tls_policy_maps = "hash:/var/lib/postfix/conf/tls_policy";

        # SASL Authentication (via Dovecot)
        smtpd_sasl_type = "dovecot";
        smtpd_sasl_path = "private/auth";
        smtpd_sasl_auth_enable = "yes";
        smtpd_sasl_security_options = "noanonymous";
        smtpd_sasl_local_domain = "$myhostname";

        # Recipient restrictions
        smtpd_recipient_restrictions = "permit_sasl_authenticated, permit_mynetworks, reject_unauth_destination, reject_invalid_hostname, reject_non_fqdn_hostname, reject_non_fqdn_sender, reject_non_fqdn_recipient, reject_unknown_sender_domain, reject_unknown_recipient_domain";

        # HELO restrictions
        smtpd_helo_required = "yes";
        smtpd_helo_restrictions = "permit_mynetworks, permit_sasl_authenticated, reject_invalid_helo_hostname, reject_non_fqdn_helo_hostname";

        # Milter configuration for rspamd (DKIM signing).
        # smtpd_milters/non_smtpd_milters come from services.rspamd.postfix.
        milter_default_action = "accept";
        milter_protocol = "6";

        # Virtual mailbox configuration
        virtual_mailbox_domains = [
          domain
          dissonaDomain
          snugbgDomain
        ];
        virtual_mailbox_base = "/var/vmail";
        virtual_mailbox_maps = "hash:/var/lib/postfix/conf/vmailbox";
        virtual_alias_maps = "hash:/var/lib/postfix/conf/virtual";
        virtual_uid_maps = "static:5000";
        virtual_gid_maps = "static:5000";

        # Message size limit (25MB)
        message_size_limit = 26214400;
      };

      # Enable submission port (587) for authenticated users
      enableSubmission = true;
      submissionOptions = {
        smtpd_tls_security_level = "encrypt";
        smtpd_sasl_auth_enable = "yes";
        smtpd_sasl_type = "dovecot";
        smtpd_sasl_path = "private/auth";
        smtpd_client_restrictions = "permit_sasl_authenticated,reject";
        milter_macro_daemon_name = "ORIGINATING";
      };

      # Enable submissions port (465) for implicit TLS
      enableSubmissions = true;
      submissionsOptions = {
        smtpd_sasl_auth_enable = "yes";
        smtpd_sasl_type = "dovecot";
        smtpd_sasl_path = "private/auth";
        smtpd_client_restrictions = "permit_sasl_authenticated,reject";
        milter_macro_daemon_name = "ORIGINATING";
      };

      # ============================================================================
      # Virtual Mailbox and Alias Configuration Files
      # ============================================================================
      mapFiles = {
        vmailbox = pkgs.writeText "vmailbox" ''
          # Virtual mailboxes - format: email@domain.com    domain.com/user/Maildir/
          # Add your mailboxes here, e.g.:
          postmaster@${domain}    ${domain}/postmaster/Maildir/
          admin@${domain}         ${domain}/admin/Maildir/
          me@${domain}            ${domain}/me/Maildir/
          contacts@${dissonaDomain}    ${dissonaDomain}/contacts/Maildir/
          no-reply@${dissonaDomain}    ${dissonaDomain}/no-reply/Maildir/
          # Local sink for dissona's test mail. A local recipient is delivered
          # to this Maildir and never consults the Brevo relayhost, which is
          # only used for remote recipients.
          testuser@${dissonaDomain}    ${dissonaDomain}/testuser/Maildir/
          gotha@${snugbgDomain}        ${snugbgDomain}/gotha/Maildir/
          contacts@${snugbgDomain}     ${snugbgDomain}/contacts/Maildir/
        '';
        relayhost_by_sender = pkgs.writeText "relayhost_by_sender" ''
          @${dissonaDomain}  ${brevoRelay}
        '';
        tls_policy = pkgs.writeText "tls_policy" ''
          ${brevoRelay}  encrypt
        '';
        virtual = pkgs.writeText "virtual" ''
          # Virtual aliases - format: alias@domain.com    target@domain.com
          # Add your aliases here, e.g.:
          # abuse@${domain}         postmaster@${domain}
          # webmaster@${domain}     postmaster@${domain}

          # RFC 5321 wants postmaster to exist; no mailbox of its own.
          postmaster@${dissonaDomain}  contacts@${dissonaDomain}
          postmaster@${snugbgDomain}   gotha@${snugbgDomain}
          hristo@${snugbgDomain}       gotha@${snugbgDomain}
        '';
      };
    };

    # ============================================================================
    # Dovecot - IMAP Server
    # ============================================================================
    dovecot2 = {
      enable = true;
      createMailUser = false;
      package = pkgs.dovecot;
      settings = {
        dovecot_config_version = "2.4.3";
        dovecot_storage_version = "2.4.3";

        protocols = [
          "imap"
          "lmtp"
        ];

        mail_driver = "maildir";
        mail_home = "/var/vmail/%{user | domain}/%{user | username}";
        mail_path = "~/Maildir";

        ssl = "required";
        ssl_server_cert_file = "${certDir}/fullchain.pem";
        ssl_server_key_file = "${certDir}/key.pem";
        ssl_min_protocol = "TLSv1.2";
        ssl_server_prefer_ciphers = "server";

        auth_mechanisms = [
          "plain"
          "login"
        ];
        auth_allow_cleartext = false;

        mail_privileged_group = "vmail";
        mail_uid = "vmail";
        mail_gid = "vmail";

        "namespace inbox" = {
          inbox = true;
          separator = "/";

          "mailbox Drafts" = {
            auto = "subscribe";
            special_use = "\\Drafts";
          };
          "mailbox Sent" = {
            auto = "subscribe";
            special_use = "\\Sent";
          };
          "mailbox \"Sent Messages\"" = {
            special_use = "\\Sent";
          };
          "mailbox Trash" = {
            auto = "subscribe";
            special_use = "\\Trash";
          };
          "mailbox Junk" = {
            auto = "subscribe";
            special_use = "\\Junk";
          };
          "mailbox Archive" = {
            auto = "subscribe";
            special_use = "\\Archive";
          };
        };

        "service auth"."unix_listener /var/lib/postfix/queue/private/auth" = {
          mode = "0660";
          user = "postfix";
          group = "postfix";
        };

        "service lmtp"."unix_listener /var/lib/postfix/queue/private/dovecot-lmtp" = {
          mode = "0600";
          user = "postfix";
          group = "postfix";
        };

        "passdb passwd-file" = {
          passwd_file_path = config.sops.secrets.dovecot_users.path;
        };

        "userdb static".fields = {
          uid = "vmail";
          gid = "vmail";
          home = "/var/vmail/%{user | domain}/%{user | username}";
        };

        log_path = "syslog";
        syslog_facility = "mail";
        auth_verbose = true;
        auth_verbose_passwords = false;
      };
    };
  };

  # Ensure rspamd directory structure exists
  systemd.tmpfiles.rules = [
    "d /var/lib/rspamd/dkim 0750 rspamd rspamd -"
    # Virtual mail directories
    "d /var/vmail 0750 vmail vmail -"
    "d /var/vmail/${domain} 0750 vmail vmail -"
    "d /var/vmail/${domain}/me 0750 vmail vmail -"
    "d /var/vmail/${domain}/me/Maildir 0750 vmail vmail -"
    "d /var/vmail/${domain}/me/Maildir/new 0750 vmail vmail -"
    "d /var/vmail/${domain}/me/Maildir/cur 0750 vmail vmail -"
    "d /var/vmail/${domain}/me/Maildir/tmp 0750 vmail vmail -"
    # Dovecot's LMTP creates the per-user Maildirs on first delivery.
    "d /var/vmail/${dissonaDomain} 0750 vmail vmail -"
    "d /var/vmail/${snugbgDomain} 0750 vmail vmail -"
  ];

  # ============================================================================
  # Firewall Configuration
  # ============================================================================
  networking.firewall.allowedTCPPorts = [
    25 # SMTP
    465 # SMTPS (submissions)
    587 # Submission
    993 # IMAPS
  ];

  # ============================================================================
  # Ensure ACME certificate is available for mail services
  # ============================================================================
  security.acme.certs.${mailHostname} = {
    group = "nginx";
    postRun = ''
      systemctl reload postfix || true
      systemctl reload dovecot || true
    '';
  };

}
