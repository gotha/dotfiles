# Single-node k3s. Argo CD is in argocd.nix; everything it deploys comes from
# the dissona-infra repo, not from here.
{
  pkgs,
  username,
  ...
}:
let
  registryPort = 5050;
in
{
  services = {
    k3s = {
      enable = true;
      role = "server";
      gracefulNodeShutdown.enable = true;
      extraFlags = [
        # Both bind host ports, and 80 is already nextcloud's. Charts reach the
        # outside with a NodePort until something deploys an ingress controller.
        "--disable=traefik"
        "--disable=servicelb"
        "--secrets-encryption"
        "--write-kubeconfig-mode=0640"
        "--write-kubeconfig-group=k3s"
        "--default-local-storage-path=/var/lib/rancher/k3s/storage"
      ];
    };

    # Images stay on the box: `docker push localhost:5050/...` works from the
    # rootless daemon unconfigured, since docker treats localhost as insecure.
    dockerRegistry = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = registryPort;
      enableDelete = true;
      enableGarbageCollect = true;
    };
  };

  # k3s finds the runtime with exec.LookPath at startup and writes the resolved
  # store path into containerd's config, so a toolkit bump needs k3s restarted -
  # which a rebuild does.
  systemd.services.k3s.path = [ pkgs.nvidia-container-toolkit.tools ];

  # k3s configures the nvidia-cdi containerd runtime but ships RuntimeClasses
  # only for `nvidia` and `nvidia-experimental`, so this one has to be declared.
  # It is the only one that works here: `nvidia` runs the toolkit in auto mode,
  # which discovers driver libraries by dlopen against FHS paths and dies with
  # `lib*.so.595.45.04: not found`. CDI mode reads the spec hardware.nvidia-
  # container-toolkit generates, which carries the real store paths. Measured,
  # not assumed - `nvidia` fails and `nvidia-cdi` prints nvidia-smi.
  services.k3s.manifests.nvidia-cdi-runtimeclass.content = [
    {
      apiVersion = "node.k8s.io/v1";
      kind = "RuntimeClass";
      metadata.name = "nvidia-cdi";
      handler = "nvidia-cdi";
    }
  ];

  networking.firewall.trustedInterfaces = [
    "cni0"
    "flannel.1"
  ];

  # kube-proxy sets this itself so NodePorts answer on 127.0.0.1, and every
  # nixos-rebuild resets it - systemd-sysctl reapplies on activation and this
  # is not declared anywhere. Without it localhost:<nodePort> times out while
  # the same port on a real address serves fine.
  boot.kernel.sysctl."net.ipv4.conf.all.route_localnet" = 1;

  users = {
    groups.k3s = { };
    users.${username}.extraGroups = [ "k3s" ];
  };

  environment = {
    systemPackages = [ pkgs.kubectl ];

    # Personal config first so context switches have a writable file; k3s still
    # wins current-context, the personal one having none. Read live, so this
    # cannot decay into the stale-cert context a pasted-in copy becomes.
    sessionVariables.KUBECONFIG = "/home/${username}/.kube/config:/etc/rancher/k3s/k3s.yaml";

    etc."rancher/k3s/registries.yaml".text = ''
      mirrors:
        "localhost:${toString registryPort}":
          endpoint:
            - "http://127.0.0.1:${toString registryPort}"
    '';
  };

  # k3s makes this directory root-only, so the kubeconfig group above buys
  # nothing without it.
  systemd.tmpfiles.rules = [ "d /etc/rancher/k3s 0750 root k3s - -" ];
}
