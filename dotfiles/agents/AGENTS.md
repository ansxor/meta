# Instructions for every agent

These apply to the main session and to subagents alike.

## Computer use

Use the Bloom MCP for Linux GUI work. Each agent creates its own private
desktop, passes its ID as `desk` on every call and closes it when done.
Use `desk: "human"` only when the user explicitly asks to use their screen.

Use accessibility first. Find controls with `element.find` or `element.wait`,
inspect `element.tree` for context and act on element IDs with `element.invoke`
or `element.set_text`. Verify the resulting state semantically. Use screenshots
only when the tree lacks what you need or the question is visual.

Bloom calls are nearly instant and chainable. In code mode, chain known steps
in one `eval` cell until the next decision. Wait for windows or controls
instead of sleeping or polling. If semantic actions aren't available, group
ordered input with `bloom.input.batch`.

```js
const { desktop: desk } = (await bloom.desktop.create({})).structured
try {
  await bloom.app.launch({ desk, argv: ["zenity", "--info", "--text=Hello"] })
  const { node, element } = (await bloom.element.wait({ desk, query: "OK" })).structured
  if (node?.role !== "button") throw new Error("OK button not found")
  await bloom.element.invoke({ desk, element })
  const closed = await bloom.window.wait({ desk, window: node.window, absent: true })
  if (!closed.structured.matched) throw new Error("Dialog stayed open")
} finally {
  await bloom.desktop.close({ desk })
}
```
