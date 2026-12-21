// /relay [model] [request]: shake, switch model, then continue in the same
// session — in that order. A developer-role note tells the new model that
// earlier assistant turns came from other models, then the request is sent
// as the user's message. No summary, no new session (local:// links keep
// resolving). The session stays on the switched-to model; switching back is
// manual. A first word that does not resolve as a model is request text.

import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

// Split "[model] [request...]". Pure; the caller decides whether the first
// word actually resolves as a model.
export function parseRelayArgs(args: string): { first: string; rest: string } {
	const trimmed = args.trim();
	const at = trimmed.indexOf(" ");
	if (at === -1) return { first: trimmed, rest: "" };
	return { first: trimmed.slice(0, at), rest: trimmed.slice(at + 1).trim() };
}

export type RelayCandidate = { value: string; description?: string };

// Argument completion for the first word only (anything after a space is
// request text). Case-insensitive substring match, like the built-in /model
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

export const DEFAULT_REQUEST = "Review the work above and continue it.";

// The developer-role note sent before the request. `priorModels` are the
// provider/id of earlier assistant turns (any order, duplicates allowed);
// `current` is the model taking over. Worded to stay true when the current
// model also wrote some earlier turns (A -> B -> A). undefined when every
// earlier turn is the current model's own: nothing to disclaim. Pure.
export function relayNote(priorModels: string[], current: string): string | undefined {
	const others = [...new Set(priorModels)].filter((m) => m !== current);
	if (others.length === 0) return undefined;
	return [
		`[relay] Earlier assistant turns in this conversation (replies and tool calls) include work by other models: ${others.join(", ")}.`,
		`You are ${current}, taking over now; their work is not yours.`,
		"The system prompt and the user's messages are unchanged and still apply.",
		"Review that earlier work critically: do not assume its claims or results are correct, and verify anything you rely on before building on it.",
	].join(" ");
}

// omp has no API to list role names; the built-in chat roles (omp://models.md,
// "Role aliases and settings") are probed with resolve() and only the
// configured ones are offered. Model-kind roles (image, web, speech,
// dictation, judge) are left out: they are not conversation models.
const ROLE_NAMES = ["default", "smol", "slow", "vision", "plan", "commit", "tiny", "memory", "task", "advisor", "widget"];

// Shake trims oldest-first until the context fits this many tokens.
const SHAKE_TARGET_TOKENS = 32000;

export default function (pi: ExtensionAPI) {
	// Completion callbacks get only the typed prefix, so keep the session's
	// context from session_start to read the live model list.
	let live: { models: { list(): { provider: string; id: string }[]; resolve(spec: string): unknown } } | undefined;
	pi.on("session_start", (_event, ctx) => {
		live = ctx;
	});

	pi.registerCommand("relay", {
		description: "Shake, switch model, then continue with a note that earlier work was another model's: /relay [model] [request]",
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
			const request = (target ? rest : args.trim()) || DEFAULT_REQUEST;

			// compact({mode:"shake"}) trims only down to
			// compaction.spotlightTargetTokens (default 64k), so a context
			// already under it reports "Nothing to shake". Relay lowers the
			// target to SHAKE_TARGET_TOKENS for the duration of the shake only.
			// Dynamic import: the registry subpath exists only inside omp.
			let shakeTarget: { clearOverride(scope: unknown): void } | undefined;
			try {
				const { lookup } = await import("@oh-my-pi/pi-coding-agent/config/registry");
				shakeTarget = lookup("compaction.spotlightTargetTokens");
				shakeTarget?.override(pi.pi.settings, SHAKE_TARGET_TOKENS);
			} catch (e) {
				shakeTarget = undefined;
				ctx.ui.notify(`relay: full shake unavailable (${e instanceof Error ? e.message : String(e)}); using default shake`, "warning");
			}
			try {
				await ctx.compact({ mode: "shake", suppressContinuation: true, onError: () => {} });
			} catch (e) {
				const message = e instanceof Error ? e.message : String(e);
				if (!message.includes("Nothing to shake")) {
					ctx.ui.notify(`relay: shake skipped (${message})`, "warning");
				}
			} finally {
				shakeTarget?.clearOverride(pi.pi.settings);
			}

			if (target && !(await pi.setModel(target))) {
				ctx.ui.notify(`relay: could not switch to ${target.provider}/${target.id}`, "error");
				return;
			}

			// Raw branch entries: shake edits them in place in context but the
			// assistant turns (and their models) are the same either way.
			const priorModels: string[] = [];
			for (const entry of ctx.sessionManager.getBranch() as { type: string; message?: { role: string; provider?: string; model?: string } }[]) {
				const m = entry.type === "message" ? entry.message : undefined;
				if (m?.role === "assistant" && m.provider && m.model) priorModels.push(`${m.provider}/${m.model}`);
			}
			const current = target ?? ctx.model;
			const note = current ? relayNote(priorModels, `${current.provider}/${current.id}`) : undefined;
			// custom messages become developer-role messages at their place in
			// the conversation; providers map that role (Anthropic: a separate
			// user message; OpenAI-style: system). nextTurn while idle appends
			// without starting a turn; the user message below starts it.
			if (note) pi.sendMessage({ customType: "relay", content: note, display: true }, { deliverAs: "nextTurn" });
			pi.sendUserMessage(request);
		},
	});
}
