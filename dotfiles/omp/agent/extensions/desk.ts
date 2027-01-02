// Subagents share OMP's process, so close their Bloom desktops by session ID.

import { existsSync } from "node:fs";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

export default function desk(pi: ExtensionAPI) {
	pi.on("session_shutdown", async (_event, ctx) => {
		// Absent until the first `desk open` after login, and always on the MacBook.
		if (!existsSync(`${process.env.XDG_RUNTIME_DIR}/desk`)) return;
		await pi.exec("desk", ["close", "--session", ctx.sessionManager.getSessionId()]);
	});
}
