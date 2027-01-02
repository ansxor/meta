{ config, ... }:

# One persona and one set of instructions, shared by every coding agent:
#
#   dotfiles/agents/PERSONA.md   voice, for the main session only
#   dotfiles/agents/AGENTS.md    instructions for subagents too
#
# omp takes them separately:
#
#   PERSONA.md  ~/.omp/agent/PERSONALITY.md    (subagents run with personality `none`)
#   AGENTS.md   ~/.omp/agent/AGENTS.shared.md  (its subagents drop any file named
#                                               AGENTS.md; `contextFiles.extra` in
#                                               config.yml loads this one for all)
#
# Those are out-of-store symlinks, so edits apply to the next session. The other
# harnesses read a single global file, so they get both merged, persona first:
#
#   claude       ~/.claude/CLAUDE.md
#   codex        ~/.codex/AGENTS.md
#   pi           ~/.pi/agent/AGENTS.md
#   opencode     ~/.config/opencode/AGENTS.md
#   antigravity  ~/.gemini/AGENTS.md
#
# The merged file is built, so an edit reaches them on the next switch.
#
# Albedo gets AGENTS.md alone, linked in
# hosts/crystalheart/home/programs/albedo.nix.
let
  agents = "${config.home.homeDirectory}/Workspace/nix-config/dotfiles/agents";
  link = path: config.lib.file.mkOutOfStoreSymlink "${agents}/${path}";
  merged.text = ''
    ${builtins.readFile ../../dotfiles/agents/PERSONA.md}
    ${builtins.readFile ../../dotfiles/agents/AGENTS.md}'';
in
{
  home.file = {
    ".omp/agent/PERSONALITY.md".source = link "PERSONA.md";
    ".omp/agent/AGENTS.shared.md".source = link "AGENTS.md";

    ".claude/CLAUDE.md" = merged;
    ".codex/AGENTS.md" = merged;
    ".pi/agent/AGENTS.md" = merged;
    ".gemini/AGENTS.md" = merged;
  };

  xdg.configFile."opencode/AGENTS.md" = merged;
}
