# Coding in ovnfs

Do coding work in an ovnfs checkout by default, not in the user's folder. Open
it when you start the actual coding: implementing, fixing, refactoring or
running experiments that change files. Reading and planning beforehand can
happen in the original folder.

Skip it for questions, issues, PR descriptions, git housekeeping, small prompt
or note edits and other meta work, or when the user asks you to work in place.

Use ovnfs instead of `worktrees.create()` or `worktree=True`: a checkout includes
the folder's uncommitted and untracked files.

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

## Finish

Once checks pass, stop and leave the checkout in place. Never merge or remove it
until the user confirms. Show them the changes:

```python
display(await run("ovnfs", "diff", name, "-p").text(), title=name)
```

Then summarize the work and check results, give the checkout's path, ask whether
to merge it, and end your turn. Passing checks or being asked to do the task is
not confirmation. If you change the checkout after they confirm, ask again.

## Merge, once confirmed

Bring the work back as uncommitted edits, then remove the checkout:

```python
os.chdir(folder)
await run("ovnfs", "apply", name, "--atomic").text()
await run("ovnfs", "rm", name).text()
```

`.text()` raises `JobFailed` on a conflict, so the checkout is only removed after
a clean merge. Always pass `--atomic`: without it, a conflict writes markers into
the user's folder.

If the user asked for commits, commit in the checkout before asking, then use
`run("ovnfs", "land", name)` instead of `apply`. If it says the branch moved, add
`"--rebase"`. After a successful rebase, `rm` needs `"--force"` because the
checkout still holds the original commits.

On a conflict, merge the folder's changes into the checkout:

```python
print(await run("ovnfs", "pull", name).text(check=False))  # exits 1 on conflicts
os.chdir(checkout)
```

Resolve the markers there, rerun the checks, then show the result and ask again
before merging. Only remove checkouts you opened: `rm` discards whatever was not
merged back.
