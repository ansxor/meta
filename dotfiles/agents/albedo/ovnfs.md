# Coding in ovnfs

Work in place by default. When in doubt, work in place.

Use an ovnfs checkout only for substantial software development (features,
nontrivial bug fixes, refactors), experiments that need isolation, or when the
user asks for one. Open it when implementation starts, not for reading or
planning. Honor explicit requests to work in place.

Work directly for Nix configuration (including `~/Workspace/nix-config`),
dotfiles, system administration, other configuration, and small localized code
changes. Documentation, prompts, instructions, questions, issues, PR descriptions,
Git housekeeping and other meta work also stay in place.

The rest of this workflow applies only when using ovnfs. Use it instead of
`worktrees.create()` or `worktree=True`: a checkout includes the folder's
uncommitted and untracked files.

## Open

If the current directory is already under `~/checkouts`, work there and don't
open another. Otherwise pick a short, unique name for the task:

```python
folder = Path.cwd()
name = "fix-login"
opened = await run("ovnfs", "new", "--name", name).text()
checkout = Path(opened.splitlines()[-1])  # warnings can come before the path
os.chdir(checkout)
```

`os.chdir` moves the whole session: `run()`, `files` and relative paths now use
the checkout. Absolute paths into `folder` still change the user's files. The
checkout opens at the repository root, even from a subdirectory.

## Delegate

Children don't follow your `os.chdir`. Pass `cwd=checkout` to
`agents.self.spawn(...)` or `agents.start(...)`, and give two children the same
files only if one only reads.

If you are a subagent, leave merging and removal to your parent. If you had to
open a checkout yourself, include its name in your result.

## Commit

Commit your work in the checkout. This never needs permission: the user's branch
doesn't change until you merge.

The checkout opens with the user's uncommitted work in it, staged files included.
That work isn't yours to commit, so name your own files, after `git add` for new
ones: `git commit -m "..." -- <paths>`. Never use `git add -A` or `git commit -a`.

If the user already had uncommitted edits in a file you changed, leave that file
uncommitted. Never stash or revert the user's edits in the checkout to get a clean
tree: merging would then delete them from the user's folder.

## Get it ready to merge

Once checks pass, make sure it merges cleanly before you ask:

```python
print(await run("ovnfs", "land", name, "--skip-dirty", "--dry-run").text(check=False))
```

Fix whatever it reports in the checkout, never in the user's folder, so don't use
`--markers`:

- The branch moved: `git fetch <folder> <branch>`, then
  `git rebase --autostash FETCH_HEAD`.
- It conflicts with the user's uncommitted changes: `ovnfs pull <name>`.

Resolve conflicts so both sides' intent survives, commit, rerun the checks and
repeat the dry run until it succeeds. If a resolution has to drop something the
user wrote, say so when you ask.

## Ask

Never merge or remove the checkout until the user confirms. Summarize the
changes and check results in chat. Do not use `display()` for diffs unless the
user explicitly asks to see one.

Give the checkout's path, name any files that will arrive uncommitted, ask
whether to merge, and end your turn. Passing checks or being asked to do the
task is not confirmation.

## Merge, once confirmed

If the folder changed since you asked, repeat the preparation steps above.
Approval survives clean rebases and conflict resolutions that preserve the
approved behavior, scope, and existing work. Rerun relevant checks and the
dry run, then merge without asking again once they pass. Ask again only if
merging would materially change the approved behavior or scope, discard
existing work, or you cannot verify that both sides' intent is preserved.

```python
os.chdir(folder)
await run("ovnfs", "land", name, "--skip-dirty").text()  # your commits, on the user's branch
await run("ovnfs", "apply", name, "--atomic").text()  # files left uncommitted, if any
await run("ovnfs", "rm", name).text()
```

`.text()` raises `JobFailed` if a step fails, so the checkout is only removed after
everything merged. Skip `apply` when you left nothing uncommitted, and skip
`land` when the folder isn't a Git repository.

Only remove checkouts you opened, and don't use `rm --force` to get past a
refusal: it means something wasn't merged.
