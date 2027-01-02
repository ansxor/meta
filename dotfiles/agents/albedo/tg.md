# Tangled with tg

`tg` is the CLI for Tangled (tangled.org), a Git host. Use it for Tangled
repositories, issues, pull requests and CI, as you would use `gh` for GitHub.
Prefer it to scraping tangled.org pages. A repository is on Tangled when its Git
remote points at `tangled.org` or `tangled.sh`.

Before using a command not shown here, read the guide for the installed version
with `print(await run("tg", "skill", "show").text())`, or run
`tg <command> --help`.

```python
async def tg(*args):
    flags = ("--json", "--quiet", "--non-interactive")
    return json.loads(await run("tg", *args, *flags).text())

prs = (await tg("pr", "list", "alice.example.com/project", "--state", "open"))["items"]
pr = await tg("pr", "view", prs[0]["rkey"], "--repo", "alice.example.com/project", "--comments", "--checks")
patch = await run("tg", "pr", "diff", prs[0]["rkey"], "--repo", "alice.example.com/project", "--no-pager").text()
```

- Inside a checkout of the repository, leave the repository out. Elsewhere,
  `list` commands take it as a plain argument and commands on one item take
  `--repo`. A tangled.org URL works in place of an item's key.
- JSON shapes differ: `pr list` and `issue list` put results under `items`, while
  `pipeline list` returns a plain list.
- `tg pipeline logs <id>` prints one JSON event per line, so don't parse it with
  the helper. It keeps streaming until the pipeline ends.
- `tg pr create` and `tg pr update` don't push. Push the branch first.
- For multiline text, write a file and pass `--body-file <path>`.
- If a write loses its connection, check whether it went through before retrying.

Reading is always fine. Create, edit, comment, close, merge or delete only when
the user asks for it. Public reads need no login. If a write needs one, ask the
user to run `tg auth login <handle>`. Never print `tg auth token`.
