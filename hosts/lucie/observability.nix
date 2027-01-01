# Grafana, Prometheus, Loki and Tempo - metrics, logs and traces.
#
# All four run as native NixOS services rather than containers. The modules
# exist and handle the users, state directories and unit hardening, so a
# compose file would only add moving parts.
#
# Docker services on this host reach these over host.docker.internal, which
# litellm.nix already maps to host-gateway. A container talking to that address
# arrives from the Docker bridge, which is why Loki's push API and Tempo's OTLP
# receivers bind 0.0.0.0 and the firewall admits 172.16.0.0/12 - binding
# 127.0.0.1 would be unreachable from a container.
{ config, lib, ... }:
let
  grafanaPort = 32010;
  prometheusPort = 32020;
  lokiPort = 32030;
  lokiGrpcPort = 32031;
  tempoPort = 32040;
  otlpGrpcPort = 32047;
  otlpHttpPort = 32048;

  # Loopback-only, so these keep the exporters' upstream defaults rather than
  # joining the 320xx block above - nothing off-host addresses them.
  nodePort = 9100;
  gpuPort = 9835;

  lokiDir = "/var/lib/loki";
  tempoDir = "/var/lib/tempo";

  # Same policy as litellm.nix - localhost, LAN, WireGuard - plus the Docker
  # bridge range so containers can push logs and traces.
  allowedSources = [
    "127.0.0.1"
    "192.168.0.0/16"
    "10.100.0.0/24"
    "172.16.0.0/12"
  ];

  # Ports reachable from the allowed sources and dropped for everyone else.
  # lokiGrpcPort is deliberately absent: nothing outside this host speaks to
  # it, so it stays closed.
  exposedPorts = [
    grafanaPort
    prometheusPort
    lokiPort
    tempoPort
    otlpGrpcPort
    otlpHttpPort
  ];

  # k3s's pod network - another container network on this host, like the
  # Docker bridge above. Scoped to Loki alone (see sourcesFor): the dev stack's
  # log collector pushes here, and nothing in the cluster needs Grafana,
  # Prometheus, Tempo or the OTLP receivers, which share allowedSources.
  podCidr = "10.42.0.0/16";

  sourcesFor = port: allowedSources ++ lib.optional (port == lokiPort) podCidr;

  # The rule bodies for one port: accept each allowed source, drop the rest.
  ruleSpecs =
    port:
    (map (src: "-p tcp --dport ${toString port} -s ${src} -j ACCEPT") (sourcesFor port))
    ++ [ "-p tcp --dport ${toString port} -j DROP" ];

  addRules = lib.concatMapStringsSep "\n" (r: "iptables -A INPUT ${r}");

  # extraCommands appends to INPUT, and the firewall reload flushes nixos-fw
  # but never INPUT, so without a matching delete every rebuild stacks another
  # copy of the block - and the oldest copy's catch-all DROP then shadows every
  # rule added after it (which is how a correct ACCEPT can sit in the table and
  # still be dead). The reload runs extraStopCommands before re-adding, so
  # delete in a loop: strip every copy however many piled up, then startScript
  # lays down exactly one. One `nixos-rebuild switch` converges the table.
  delRules = lib.concatMapStringsSep "\n" (r: "while iptables -D INPUT ${r} 2>/dev/null; do :; done");
in
{
  # Grafana encrypts datasource credentials in its DB with this. NixOS 26.05
  # dropped the built-in default, so it has to be supplied; $__file{} keeps it
  # out of the world-readable store copy of grafana.ini.
  sops.secrets.grafana_secret_key = {
    sopsFile = ./secrets/grafana.enc.json;
    format = "json";
    key = "secret_key";
    owner = "grafana";
    mode = "0400";
  };

  services = {
    grafana = {
      enable = true;

      settings = {
        server = {
          http_addr = "0.0.0.0";
          http_port = grafanaPort;
        };

        security.secret_key = "$__file{${config.sops.secrets.grafana_secret_key.path}}";
      };

      # Datasources are provisioned rather than clicked in, so a rebuild is
      # enough to get a working Grafana on a fresh machine.
      provision.datasources.settings = {
        apiVersion = 1;
        datasources = [
          {
            name = "Prometheus";
            uid = "prometheus";
            type = "prometheus";
            url = "http://127.0.0.1:${toString prometheusPort}";
            isDefault = true;
          }
          {
            name = "Loki";
            uid = "loki";
            type = "loki";
            url = "http://127.0.0.1:${toString lokiPort}";
          }
          {
            name = "Tempo";
            uid = "tempo";
            type = "tempo";
            url = "http://127.0.0.1:${toString tempoPort}";
          }
        ];
      };

      # Dashboards are read out of the store, so the JSON in ./dashboards is the
      # only source of truth: the UI shows them read-only and a rebuild is what
      # publishes a change. Edit a copy in Grafana, then export the JSON model
      # back into ./dashboards - do not expect the UI to save.
      provision.dashboards.settings = {
        apiVersion = 1;
        providers = [
          {
            name = "lucie";
            type = "file";
            folder = "lucie";
            allowUiUpdates = false;
            options.path = ./dashboards;
          }
        ];
      };
    };

    prometheus = {
      enable = true;
      port = prometheusPort;
      listenAddress = "0.0.0.0";
      globalConfig.scrape_interval = "15s";

      # 15d is Prometheus's own default and too short to answer "was it this
      # busy last month". ~2.5k series at 15s costs well under a GB over this
      # window, which is nothing against the root filesystem - but that
      # filesystem is the one at 89%, so this is a bound rather than "keep
      # everything".
      retentionTime = "90d";

      # Docker services that expose /metrics get added here as further jobs,
      # pointing at the port they publish on the host.
      scrapeConfigs = [
        {
          job_name = "prometheus";
          static_configs = [ { targets = [ "127.0.0.1:${toString prometheusPort}" ]; } ];
        }
        {
          job_name = "node";
          static_configs = [ { targets = [ "127.0.0.1:${toString nodePort}" ]; } ];
        }
        {
          job_name = "nvidia-gpu";
          static_configs = [ { targets = [ "127.0.0.1:${toString gpuPort}" ]; } ];
        }
      ];

      # Host metrics for the "lucie - host" dashboard. Both listen on loopback
      # and so are absent from exposedPorts above: Prometheus scrapes them from
      # this host, and default.nix trusts wg0 and tun-twingate wholesale, so a
      # 0.0.0.0 bind (the module default) would publish them to the VPN.
      exporters = {
        node = {
          enable = true;
          listenAddress = "127.0.0.1";
          port = nodePort;
          extraFlags = [
            # Upstream's default excludes docker's mounts but not kubelet's, and
            # k3s keeps ~185 of them here - every one its own filesystem series.
            "--collector.filesystem.mount-points-exclude=^/(dev|proc|run/credentials/.+|sys|var/lib/docker/.+|var/lib/containers/storage/.+|var/lib/kubelet/.+)($|/)"
            # One veth per pod, named afresh on each restart, so without this the
            # netdev series turn over every time anything in the cluster cycles.
            "--collector.netdev.device-exclude=^(veth|cali|cni|flannel|br-|virbr)"
          ];
        };

        # Shells out to nvidia-smi; the module points it at
        # hardware.nvidia.package.bin by default, so it needs no path here.
        nvidia-gpu = {
          enable = true;
          listenAddress = "127.0.0.1";
          port = gpuPort;
        };
      };
    };

    loki = {
      enable = true;
      dataDir = lokiDir;

      configuration = {
        # Single tenant: nothing here sends an X-Scope-OrgID header.
        auth_enabled = false;

        server = {
          http_listen_address = "0.0.0.0";
          http_listen_port = lokiPort;
          grpc_listen_address = "127.0.0.1";
          grpc_listen_port = lokiGrpcPort;
        };

        common = {
          instance_addr = "127.0.0.1";
          path_prefix = lokiDir;
          replication_factor = 1;
          ring.kvstore.store = "inmemory";
          storage.filesystem = {
            chunks_directory = "${lokiDir}/chunks";
            rules_directory = "${lokiDir}/rules";
          };
        };

        # Chunks are dropped 30 days after ingestion. Loki keeps everything
        # forever by default, and this shares the root filesystem, so it needs
        # a bound. Deletion is a compactor job: retention_period on its own is
        # inert unless retention_enabled is set, and the compactor refuses to
        # start without delete_request_store.
        # 30d is the default; dev logs (labelled env=dev by the k3s collector)
        # expire at 7d, which Loki does per-stream without multi-tenancy.
        limits_config = {
          retention_period = "30d";
          retention_stream = [
            {
              selector = ''{env="dev"}'';
              priority = 1;
              period = "168h";
            }
          ];
        };

        compactor = {
          working_directory = "${lokiDir}/compactor";
          retention_enabled = true;
          delete_request_store = "filesystem";
        };

        # tsdb + v13 is what Loki 3.x wants; the older boltdb-shipper/v11 combo
        # is accepted but deprecated.
        schema_config.configs = [
          {
            from = "2026-01-01";
            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";
            index = {
              prefix = "index_";
              period = "24h";
            };
          }
        ];
      };
    };

    tempo = {
      enable = true;

      settings = {
        server = {
          http_listen_address = "0.0.0.0";
          http_listen_port = tempoPort;
        };

        # The OTLP endpoints Docker services point OTEL_EXPORTER_OTLP_ENDPOINT at.
        distributor.receivers.otlp.protocols = {
          grpc.endpoint = "0.0.0.0:${toString otlpGrpcPort}";
          http.endpoint = "0.0.0.0:${toString otlpHttpPort}";
        };

        # The unit runs with DynamicUser, which implies ProtectSystem=strict, so
        # StateDirectory=tempo is the only writable path. Every path below
        # otherwise defaults somewhere under /var/tempo and Tempo crash-loops on
        # "mkdir /var/tempo: read-only file system".
        storage.trace = {
          backend = "local";
          local.path = "${tempoDir}/traces";
          wal.path = "${tempoDir}/wal";
        };

        live_store = {
          wal.path = "${tempoDir}/live-store/traces";
          shutdown_marker_dir = "${tempoDir}/live-store/shutdown-marker";
        };

        block_builder.wal.path = "${tempoDir}/block-builder/traces";
        backend_scheduler.local_work_path = "${tempoDir}/scheduler";
      };
    };
  };

  networking.firewall = {
    extraCommands = lib.concatMapStringsSep "\n" (port: addRules (ruleSpecs port)) exposedPorts;
    extraStopCommands = lib.concatMapStringsSep "\n" (port: delRules (ruleSpecs port)) exposedPorts;
  };
}
