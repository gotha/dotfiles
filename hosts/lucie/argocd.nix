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
          # "main", NOT "dev", and the distinction is the point: this
          # Application supplies the Application DEFINITIONS, not the charts.
          #
          # Those definitions include dissona-prod's. Each prod-* Application
          # sets targetRevision = "main" for its own chart, so no chart or
          # values change reaches production without a merge -- but the
          # Application's own spec comes from whatever revision THIS reads. On
          # "dev" that meant a push to dev could give production
          # `automated: {prune, selfHeal}`, or delete prod-postgres.yaml and
          # cascade through the finalizer to production's database, with no
          # merge anywhere. The content was gated and the wiring was not.
          #
          # So: changing what an environment deploys is a push (dev's
          # Applications track "dev"); changing HOW it deploys is a merge. The
          # cost is that adding or editing a dev Application now needs a merge
          # too, which is cheap -- Application manifests are stable once
          # written, while charts and values change constantly.
          targetRevision = "main";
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
