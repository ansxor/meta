# Local settings — per-project OMP rules kept outside the repos

Canonical prompt state for projects that should not carry committed
`AGENTS.md` / `RULES.md` files. Each project directory here is symlinked
into that repo's `.omp/`; the symlinks are git-ignored inside the repo via
the global gitignore (`~/.config/git/ignore`: `.omp/AGENTS.md`,
`.omp/RULES.md`, `.omp/rules/`, `.omp/skills/`), so nothing is ever
committed upstream, while ovnfs checkouts inherit the symlinks
automatically. This directory is not deployed by home-manager — it is
plain source in the nix-config repo.

| Project | Canonical dir | Symlinked into | Applies |
|---|---|---|---|
| dreamscape | `dreamscape/` | `~/Workspace/dreamscape/.omp/` | C/C++/Go design rules split from `localagents/prompts/20_design.md`: `RULES.md` = condensed sticky principles, `AGENTS.md` = module-format and testing detail |
| zachary | `zachary/` | `<zachary-repo>/.omp/` | Pseudocode architecture & Python/code-style conventions for Zachary's projects: `RULES.md` = sticky style/flow rules, `AGENTS.md` = full principles and refactoring procedure |

## Adding a project

1. Create `local-settings/<project>/{RULES.md,AGENTS.md}` here.
   - `RULES.md` — short, hard, always-apply requirements only (re-sent every request, inherited by subagents).
   - `AGENTS.md` — bulk context and detail, loaded at session start.
2. Symlink both into the repo:
   `ln -s ~/Workspace/nix-config/dotfiles/omp/local-settings/<project>/RULES.md <repo>/.omp/RULES.md` (same for `AGENTS.md`).
3. Add a row to the table above.
