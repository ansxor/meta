{ config, ... }:

# One persona, shared by every coding agent. Source of truth:
# dotfiles/agents/PERSONA.md, installed as each harness's global
# instructions / personality block:
#
#   claude     ~/.claude/CLAUDE.md        (subagents inherit it; the file's
#                                         "main session only" gate applies)
#   codex      ~/.codex/AGENTS.md         (same)
#   pi         ~/.pi/agent/AGENTS.md      (same)
#   opencode   ~/.config/opencode/AGENTS.md (same)
#   antigravity ~/.gemini/AGENTS.md       (same)
# omp        ~/.omp/agent/PERSONALITY.md (replaces the personality block;
#                                         omp task subagents always run with
#                                         personality `none`, so the gate is
#                                         moot there)
#
# Antigravity additionally gets the `planner` custom agent
# (dotfiles/agents/planner/agent.md) at ~/.gemini/config/agents/planner/agent.md:
# a read-only discussion/planning persona whose output is a handoff plan
# for omp to implement. Same out-of-store symlink treatment.
#
# Out-of-store symlinks, so editing PERSONA.md takes effect on the next
# session without a rebuild. The linked file is the same inode everywhere:
# a harness that rewrites its copy in place would clobber the shared source,
# so treat these paths as agent inputs, never scratch space.
let
  persona = "${config.home.homeDirectory}/Workspace/nix-config/dotfiles/agents/PERSONA.md";
  link = config.lib.file.mkOutOfStoreSymlink persona;
in
{
  home.file = {
    ".claude/CLAUDE.md".source = link;
    ".codex/AGENTS.md".source = link;
    ".pi/agent/AGENTS.md".source = link;
    ".gemini/AGENTS.md".source = link;
    ".gemini/config/agents/planner/agent.md".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Workspace/nix-config/dotfiles/agents/planner/agent.md";
    ".omp/agent/PERSONALITY.md".source = link;
  };

  xdg.configFile."opencode/AGENTS.md".source = link;
}
