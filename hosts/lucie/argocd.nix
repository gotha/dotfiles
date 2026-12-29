# Argo CD, and the one Application that points it at dissona-infra. Everything
# else - the charts, and the Applications that deploy them - lives in that repo.
{ config, ... }:
let
  repoUrl = "git@github.com:gotha/dissona-infra.git";
  repoSecret = "dissona-infra-repo";
in
{
  services.k3s.autoDeployCharts.argocd = {
    repo = "https://argoproj.github.io/argo-helm";
    name = "argo-cd";
    version = "10.20.14";
    hash = "sha256-eWhJLaVOYYXfzbh9UbFc6im4oHAl4mMRHSC8d6Ll+0M=";
    targetNamespace = "argocd";
    createNamespace = true;

    values = {
      # TLS terminates on bastion, which speaks plaintext over wg0; without
      # this the server redirects to https and loops.
      configs.params."server.insecure" = true;

      server.service = {
        type = "NodePort";
        # 30080 left free for whatever ingress the dissona charts bring.
        nodePortHttp = 30081;
      };

      dex.enabled = false;
      notifications.enabled = false;
    };
  };

  # Read-only deploy key for the private dissona-infra repo. The public half
  # sits beside it; add it with
  #   gh repo deploy-key add hosts/lucie/secrets/argocd-repo-key.pub -R gotha/dissona-infra
  sops.secrets.argocd_repo_key = {
    sopsFile = ./secrets/argocd-repo-key.enc;
    format = "binary";
    mode = "0400";
  };

  # kubectl rather than a manifest, because a manifest lives in the store and
  # this is a private key. sops renders it to tmpfs; this hands it on.
  systemd.services.argocd-repo-secret = {
    description = "Sync the dissona-infra deploy key into Argo CD";
    wantedBy = [ "multi-user.target" ];
    after = [
      "k3s.service"
      "sops-nix.service"
    ];
    requires = [ "k3s.service" ];
    path = [ config.services.k3s.package ];
    environment.KUBECONFIG = "/etc/rancher/k3s/k3s.yaml";
    # Waits rather than failing: the namespace only appears once the Helm
    # controller has installed the chart, and a unit left retrying makes
    # nixos-rebuild report the whole switch as failed.
    script = ''
      for _ in $(seq 60); do
        kubectl get namespace argocd >/dev/null 2>&1 && break
        sleep 2
      done
      kubectl create secret generic ${repoSecret} --namespace argocd \
        --from-literal=type=git \
        --from-literal=url=${repoUrl} \
        --from-file=sshPrivateKey=${config.sops.secrets.argocd_repo_key.path} \
        --dry-run=client -o yaml | kubectl apply -f -
      kubectl label secret ${repoSecret} --namespace argocd \
        argocd.argoproj.io/secret-type=repository --overwrite
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
  };

  # The only Application declared outside dissona-infra: it syncs that repo's
  # argocd/bootstrap directory, and every other Application comes from there.
  services.k3s.manifests.argocd-bootstrap.content = [
    {
      apiVersion = "argoproj.io/v1alpha1";
      kind = "Application";
      metadata = {
        name = "bootstrap";
        namespace = "argocd";
      };
      spec = {
        project = "default";
        source = {
          repoURL = repoUrl;
          path = "argocd/bootstrap";
          # `dev` is permanent and is NOT on its way to "main". It is the
          # environment boundary: the Applications in that directory deploy to
          # dissona-dev and track this branch, while production's track "main",
          # so a chart or template change reaches dev on push and production
          # only on merge. Per-environment values files alone would not do
          # that -- Argo diffs rendered manifests, and a shared template
          # renders differently for both environments at once.
          targetRevision = "dev";
        };
        destination = {
          server = "https://kubernetes.default.svc";
          namespace = "argocd";
        };
        syncPolicy = {
          automated = {
            prune = true;
            selfHeal = true;
          };
          syncOptions = [ "CreateNamespace=true" ];
        };
      };
    }
  ];
}
