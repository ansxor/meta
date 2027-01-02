{ config, ... }:

let
  repo = "${config.home.homeDirectory}/Workspace/nix-config/dotfiles";
in
{
  xdg.configFile = {
    # Zellij
    "zellij/config.kdl".source = ../../../dotfiles/zellij/config.kdl;

    # Fish customizations that are not provided by fishPlugins.
    "fish/functions/loadenv.fish".source = ../../../dotfiles/fish/functions/loadenv.fish;
    "fish/functions/jj-search.fish".source = ../../../dotfiles/fish/functions/jj-search.fish;
    "fish/functions/deno-doc-npm.fish".source = ../../../dotfiles/fish/functions/deno-doc-npm.fish;
    "fish/functions/deno-doc-npm-render.jq".source =
      ../../../dotfiles/fish/functions/deno-doc-npm-render.jq;
    "fish/conf.d/fish_frozen_theme.fish".source = ../../../dotfiles/fish/conf.d/fish_frozen_theme.fish;
    "fish/conf.d/moonbit.fish".source = ../../../dotfiles/fish/conf.d/moonbit.fish;

    # LazyVim writes lazy-lock.json, so point at the repo instead of the store.
    # The repo must be cloned at this path on the installed system.
    "nvim".source = config.lib.file.mkOutOfStoreSymlink "${repo}/nvim";

    # Tern plugin linked in place (what `tern plugin link` writes), so edits
    # reload live. Draws OpenCode's logo on the OpenCode Go usage widget,
    # which Tern 1.0.1 leaves blank; drop it once Tern ships the logo alias.
    "tern/plugins/opencode-go-icon.path".text = "${repo}/tern/plugins/opencode-go-icon\n";
    "tern/plugins/spark.path".text = "${repo}/tern/plugins/spark\n";

    "bloom/away.luau".source = config.lib.file.mkOutOfStoreSymlink "${repo}/bloom/away.luau";
  };

  # Pi coding agent — tracked config files symlinked so Pi can write updates
  # (lastChangelogVersion, trust additions) back to the repo.
  # models.json holds no secrets (local endpoints only); a remote provider's
  # key belongs there as `!op read op://...`, which Pi resolves through the
  # 1Password CLI. auth.json (OAuth tokens Pi rewrites) stays local and
  # gitignored; see auth.json.template.
  home.file = {
    ".pi/agent/settings.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/settings.json";
    ".pi/agent/models.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/models.json";
    ".pi/agent/trust.json".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/trust.json";
    ".pi/agent/extensions".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/extensions";
    ".pi/agent/prompts".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/prompts";
    ".pi/agent/themes".source = config.lib.file.mkOutOfStoreSymlink "${repo}/pi/themes";
  };
}
