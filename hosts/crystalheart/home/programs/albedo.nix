{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

# User lingering starts the Albedo daemon and web gateway at boot.
# First run: `albedo login` to add a model provider, then `albedo`.
# Skills come from modules/home/agent-skills.nix.
let
  patched = pkgs.applyPatches {
    name = "albedo-patched";
    src = inputs.albedo;
    # Git understands the binary WASM and font hunks; GNU patch does not.
    postPatch = ''
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0003-ghostty-terminal.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0004-persistent-reasoning.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0005-alt-right-canvas-resize.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0006-two-page-new-session.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0007-default-persona.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0008-canvas-group-frames.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0009-user-message-links.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0010-session-hints.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0011-web-idle-recaps.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0012-web-reply-suggestions.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0013-session-cards-and-sidebar.patch}
      ${pkgs.gitMinimal}/bin/git apply ${../../../../patches/albedo/0014-working-animations.patch}
    '';
  };
  # Discover libraries and extensions from the patched tree before compiling
  # them separately. This also uses Ghostty's patched web npmDepsHash.
  albedo = (import "${patched}/flake.nix").outputs (
    inputs.albedo.inputs
    // {
      self = inputs.albedo // albedo // { outPath = patched; };
    }
  );

  home = config.home.homeDirectory;
  agents = "${home}/Workspace/nix-config/dotfiles/agents";
  link = path: config.lib.file.mkOutOfStoreSymlink "${agents}/${path}";
in
{
  imports = [ inputs.albedo.homeModules.default ];

  programs.albedo = {
    enable = true;
    package = albedo.packages.${pkgs.stdenv.hostPlatform.system}.albedo;
  };

  services.albedo = {
    enable = true;
    web = {
      enable = true;
      allowedNetworks = [ ]; # Localhost only, not the tailnet.
    };

    # General process advice; the model can work these out. Skills here are for
    # specific runbooks and personal conventions. Merged into
    # ~/.albedo/capabilities.json.
    settings.capabilities.global.skills = {
      complexity-review = false;
      design-preflight = false;
      orchestrating-agents = false;
      research = false;
      running-experiments = false;
    };
    # Merged into ~/.albedo/extensions.json. Run `albedo daemon --stop` before
    # switching when this changes: a running daemon can overwrite the merge.
    # Removing a key here leaves its last value in that file.
    settings.extensions.mcp.servers.bloom = {
      type = "stdio";
      command = "bloom-mcp";
      args = [
        "--name"
        "albedo"
      ];
      # Stdio servers get a stripped environment; Bloom finds its socket here.
      env.XDG_RUNTIME_DIR.env = "XDG_RUNTIME_DIR";
      callTimeoutMs = 310000;
    };
  };

  # Agents inherit the daemon's PATH, and systemd's lacks the per-user dirs.
  # mise shims go last: a shim with no configured version fails instead of
  # falling through, which would break rustup's cargo.
  systemd.user.services.albedo.Service.Environment = [
    "PATH=${
      lib.concatStringsSep ":" [
        "/run/wrappers/bin"
        "${home}/.nix-profile/bin"
        "${config.home.profileDirectory}/bin"
        "/run/current-system/sw/bin"
        "${home}/.local/bin"
        "${home}/.cargo/bin"
        "${home}/.local/share/mise/shims"
      ]
    }"
  ];

  # Albedo loads every Markdown file directly inside ~/.albedo, for subagents
  # too, so PERSONA.md is a persona instead. Albedo imports personas into its
  # database: run `albedo personas reload --global` after editing it, then pick
  # it with `/persona`.
  home.file = {
    ".albedo/AGENTS.md".source = link "AGENTS.md";
    ".albedo/bloom.md".source = link "albedo/bloom.md";
    ".albedo/ovnfs.md".source = link "albedo/ovnfs.md";
    ".albedo/tg.md".source = link "albedo/tg.md";
    ".albedo/personas/my-agent.md".source = link "PERSONA.md";
  };
}
