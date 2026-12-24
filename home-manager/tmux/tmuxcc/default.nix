# tmuxcc - one dashboard over the coding agents running in tmux panes, which it
# finds by scraping each pane's output for their prompts.
#
# Built from the published crate rather than the git tag: nixpkgs has no
# tmuxcc, and the crate carries the Cargo.lock that buildRustPackage needs.
#
# `tmux` itself is a runtime dependency, resolved from PATH. Being imported by
# ../default.nix is what guarantees it is there.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  tmuxcc = pkgs.rustPlatform.buildRustPackage (finalAttrs: {
    pname = "tmuxcc";
    version = "0.1.7";

    src = pkgs.fetchCrate {
      inherit (finalAttrs) pname version;
      hash = "sha256-SCZ55HWzhJ8FrXOwKBu4ialnVT0nWF6LBvEH/MK1IL8=";
    };

    cargoHash = "sha256-T1GZXMRJrLcD635h3jyJX1+anhRITrERGZpVHdTxnOY=";

    # Upstream reads "is this agent working?" off a braille spinner in the pane
    # title, which Claude Code no longer puts there - so every session reads as
    # idle. Carried here rather than fixed upstream: last commit is from
    # January and the crate has not moved since.
    patches = [ ./claude-code-busy.patch ];

    meta = {
      description = "Dashboard for the AI coding agents running in tmux panes";
      homepage = "https://github.com/nyanko3141592/tmuxcc";
      license = lib.licenses.mit;
      mainProgram = "tmuxcc";
      platforms = lib.platforms.unix;
    };
  });
in
{
  # On by default: tmux here is the multiplexer the agents are run in, and
  # watching them is the reason this machine has either. Off is for a tmux that
  # is only ever a multiplexer - nothing breaks, the dashboard is just absent.
  options.programs.tmux.custom.tmuxcc.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Install tmuxcc alongside tmux. It is built from source, so turning this
      off also drops a rust compile from the closure.
    '';
  };

  config = lib.mkIf config.programs.tmux.custom.tmuxcc.enable {
    home.packages = [ tmuxcc ];
  };
}
