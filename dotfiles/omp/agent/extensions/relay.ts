// /relay [model] [focus]: shake, switch model, handoff — in that order.
// The session ends on the switched-to model (if one was given); switching
// back, if wanted, is manual. No model arg: shake + handoff on the current
// model, with the whole argument as focus. A first word that does not
// resolve as a model is treated as focus, not an error.

import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

// Split "[model] [focus...]". Pure; the caller decides whether the first
// word actually resolves as a model.
export function parseRelayArgs(args: string): { first: string; rest: string } {
	const trimmed = args.trim();
	const at = trimmed.indexOf(" ");
	if (at === -1) return { first: trimmed, rest: "" };
	return { first: trimmed.slice(0, at), rest: trimmed.slice(at + 1).trim() };
}

export type RelayCandidate = { value: string; description?: string };

// Argument completion for the first word only (anything after a space is
// focus text). Case-insensitive substring match, like the built-in /model
// role completion. Pure; null means "no suggestions".
export function relayCompletions(
	prefix: string,
	candidates: RelayCandidate[],
	limit = 50,
): { label: string; value: string; description?: string }[] | null {
	if (prefix.includes(" ")) return null;
	const needle = prefix.toLowerCase();
	const hits = candidates
		.filter((c) => c.value.toLowerCase().includes(needle))
		.slice(0, limit)
		.map((c) => ({ label: c.value, value: `${c.value} `, description: c.description }));
	return hits.length > 0 ? hits : null;
}

// omp has no API to list role names; the built-in chat roles (omp://models.md,
// "Role aliases and settings") are probed with resolve() and only the
// configured ones are offered. Model-kind roles (image, web, speech,
// dictation, judge) are left out: they are not conversation models.
const ROLE_NAMES = ["default", "smol", "slow", "vision", "plan", "commit", "tiny", "memory", "task", "advisor", "widget"];

export default function (pi: ExtensionAPI) {
	// Completion callbacks get only the typed prefix, so keep the session's
	// context from session_start to read the live model list.
	let live: { models: { list(): { provider: string; id: string }[]; resolve(spec: string): unknown } } | undefined;
	pi.on("session_start", (_event, ctx) => {
		live = ctx;
	});

	pi.registerCommand("relay", {
		description: "Shake, switch model, then handoff: /relay [model] [focus]",
		getArgumentCompletions: (prefix: string) => {
			if (!live) return null;
			const roles = ROLE_NAMES.filter((r) => live!.models.resolve(`@${r}`) !== undefined).map((r) => ({
				value: `@${r}`,
				description: "role",
			}));
			const models = live.models.list().map((m) => ({ value: `${m.provider}/${m.id}` }));
			return relayCompletions(prefix, [...roles, ...models]);
		},
		handler: async (args, ctx) => {
			if (!ctx.isIdle()) {
				ctx.ui.notify("relay: stop the agent first (Esc), then /relay", "error");
				return;
			}
			const { first, rest } = parseRelayArgs(args);
			const target = first ? ctx.models.resolve(first) : undefined;
			const focus = target ? rest : args.trim();

			try {
				await ctx.compact({ mode: "shake", suppressContinuation: true, onError: () => {} });
			} catch (e) {
				const message = e instanceof Error ? e.message : String(e);
				if (!message.includes("Nothing to shake")) {
					ctx.ui.notify(`relay: shake skipped (${message})`, "warning");
				}
			}

			if (target && !(await pi.setModel(target))) {
				ctx.ui.notify(`relay: could not switch to ${target.provider}/${target.id}`, "error");
				return;
			}

			try {
				// internalGuidance is the channel ctx.compact reaches the
				// handoff generator with (options form drops the string arg).
				await ctx.compact({
					mode: "handoff",
					suppressContinuation: true,
					onError: () => {},
					...(focus ? { internalGuidance: focus } : {}),
				});
			} catch (e) {
				ctx.ui.notify(`relay: handoff failed (${e instanceof Error ? e.message : String(e)})`, "error");
				return;
			}
			ctx.ui.notify(`relay: handed off on ${ctx.model?.provider}/${ctx.model?.id}`, "info");
		},
	});
}
