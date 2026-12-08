# Claude Code CLI
#
# Claude Code reads MCP servers from ~/.mcp.json or via the --mcp-config flag.
# We reuse the MCP configuration generated at ~/.config/mcp/mcp.json by
# aliasing `claude` in a zsh snippet sourced from ~/.zshrc.
{
  pkgs,
  lib,
  config,
  ...
}:
let
  # Claude Code watches the directory *containing* its settings file. Writing
  # these with home-manager's `.text` emits each one as its own top-level store
  # path, so that directory resolves to /nix/store itself - and the watcher then
  # re-enumerates all ~95k store entries on every store event, pinning 18 worker
  # threads per running session at 100% CPU indefinitely.
  # https://github.com/anthropics/claude-code/issues/98701
  # Wrapping each file in its own store directory keeps the watched directory to
  # a single entry.
  storeFile = name: text: "${pkgs.writeTextDir name text}/${name}";
in
{
  imports = [ ../mcp ];

  home = {
    packages = [ pkgs.claude-code ];

    file = {
      # Load personal skills from the shared ~/.agents/skills location (managed
      # outside Nix, e.g. by the skill installer) by pointing ~/.claude/skills
      # at it. Out-of-store symlink so the target stays mutable.
      ".claude/skills".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.agents/skills";

      ".claude/settings.json".source = storeFile "settings.json" (
        lib.generators.toJSON { } {
          theme = "dark";
          model = "claude-opus-5";
          skipDangerousModePermissionPrompt = true;
          includeCoAuthoredBy = false;
          # Web / Remote Control sessions otherwise append a
          # "Claude-Session: https://claude.ai/code/session_..." trailer to commits
          # and a matching link to PR bodies. includeCoAuthoredBy does not cover it.
          attribution.sessionUrl = false;
          effortLevel = "xhigh";

          extraKnownMarketplaces = {
            ponytail = {
              source = {
                source = "github";
                repo = "DietrichGebert/ponytail";
              };
            };
            pm-skills = {
              source = {
                source = "github";
                repo = "deanpeters/Product-Manager-Skills";
              };
            };
          };
          enabledPlugins = {
            "ponytail@ponytail" = true;

            # pm-skills ships one plugin per skill. workshop-facilitation is the
            # interaction protocol most of the others execute, not a see-also.
            "user-story@pm-skills" = true;
            "epic-breakdown-advisor@pm-skills" = true;
            "prd-development@pm-skills" = true;
            "workshop-facilitation@pm-skills" = true;
            "assumption-mapping@pm-skills" = true;
            "incoming-request-advisor@pm-skills" = true;
            "decision-rights-matrix@pm-skills" = true;
            "release-readiness@pm-skills" = true;
          };

          env = {
            CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN = "1";
            CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
            # effortLevel above is ignored while Opus 4.8's "launch effort pin"
            # is active (it forces the per-model default of "high"). The env var
            # takes top precedence and overrides the pin.
            CLAUDE_CODE_EFFORT_LEVEL = "xhigh";
          };
        }
      );

      # attribution.sessionUrl above stops Claude Code appending the trailer
      # itself, but history written before that setting existed still carries it,
      # and some repos have dozens of such commits. Claude reads git log to match
      # a repo's commit style and copies the trailer by hand, so the setting
      # alone does not end it. Say so explicitly.
      ".claude/CLAUDE.md".source = storeFile "CLAUDE.md" ''
        ## Git commits

        Never put a `Claude-Session:` trailer, a `Co-Authored-By: Claude` line, or
        any other Claude or session attribution in a commit message or PR body -
        not even when existing commits in the repository have one. That older
        history was produced by a Claude Code setting that is now disabled; it is
        not a convention to match.
      '';

      # Second account, side by side with the first: CLAUDE_CONFIG_DIR moves
      # credentials, ~/.claude.json, projects and history into this directory.
      # Everything else is shared with ~/.claude via symlink.
      ".claude-work/settings.json".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.claude/settings.json";
      ".claude-work/CLAUDE.md".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.claude/CLAUDE.md";
      ".claude-work/skills".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.agents/skills";
      # ponytail: shared plugin dir, give it its own if the two instances fight
      # over plugin state.
      ".claude-work/plugins".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.claude/plugins";
    };
  };

  xdg.configFile."zsh/claude.zsh".text = ''
    alias claude="claude --mcp-config ~/.config/mcp/mcp.json --dangerously-skip-permissions"
    alias claude-work="CLAUDE_CONFIG_DIR=$HOME/.claude-work command claude --mcp-config ~/.config/mcp/mcp.json --dangerously-skip-permissions"
  '';
}
