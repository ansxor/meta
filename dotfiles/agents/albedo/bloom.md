# Bloom in Albedo

Call Bloom from a Python cell with `mcp.call("bloom/<tool>", {...})`. Use this
in place of the JavaScript example in `AGENTS.md`. The rest of its guidance
applies: chain known steps in one cell and always close your desktop.

```python
async def bloom(tool, **arguments):
    result = await mcp.call(f"bloom/{tool}", arguments)
    if result.get("isError"):
        raise RuntimeError(result.content)
    return result.structuredContent

desk = (await bloom("desktop.create")).desktop
try:
    await bloom("app.launch", desk=desk, argv=["zenity", "--info", "--text=Hello"])
    found = await bloom("element.wait", desk=desk, query="OK")
    if not found.node or found.node.role != "button":
        raise RuntimeError("OK button not found")
    await bloom("element.invoke", desk=desk, element=found.element)
    closed = await bloom("window.wait", desk=desk, window=found.node.window, absent=True)
    if not closed.matched:
        raise RuntimeError("Dialog stayed open")
finally:
    await bloom("desktop.close", desk=desk)
```
