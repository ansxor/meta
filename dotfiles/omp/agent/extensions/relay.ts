// /relay [model] [request]: shake, switch model, then continue in the same
// session — in that order. A developer-role note tells the new model that
// earlier assistant turns came from other models, then the request is sent
// as the user's message. No model-written summary, no new session (local://
// links keep resolving). The session stays on the switched-to model;
// switching back is manual. A first word that does not resolve as a model is
// request text.
//
// OpenAI's native compactions are encrypted for the provider that made them.
// omp answers a switch to another provider by putting back all the raw history
// behind them, which can be several times the context the old model had. Relay
// keeps the old model's boundary instead: see unreadableCompaction().

import type { ExtensionAPI, ExtensionCommandContext } from "@oh-my-pi/pi-coding-agent";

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

type Entry = {
	id: string;
	type: string;
	message?: { role: string; provider?: string; model?: string };
	summary?: string;
	providerReplayThroughEntryId?: string;
	preserveData?: Record<string, unknown>;
};

type NativeHistory = {
	provider: string;
	replacementHistory: { role?: string; content?: { type: string; text?: string }[] }[];
};

const RESPONSES_APIS = ["openai-responses", "azure-openai-responses", "openai-codex-responses"];

export type UnreadableCompaction = { provider: string; firstKeptEntryId: string; userMessages: string[]; files?: string };

// The compaction the old model's context stood on, when `reader` cannot replay
// it; undefined when omp's own context for `reader` is already right. The kept
// tail is what followed the compaction in the old model's context: everything
// after the snapshot it covers. User messages are the only plain text native
// history retains. Pure.
export function unreadableCompaction(branch: Entry[], reader: { provider: string; api: string }): UnreadableCompaction | undefined {
	const at = branch.findLastIndex((e) => e.type === "compaction" || e.type === "reset_boundary");
	const compaction = branch[at];
	const native = compaction?.preserveData?.openaiRemoteCompaction as NativeHistory | undefined;
	if (!native || (native.provider === reader.provider && RESPONSES_APIS.includes(reader.api))) return undefined;

	const through = branch.findIndex((e) => e.id === compaction.providerReplayThroughEntryId);
	let start = (through === -1 ? at : through) + 1;
	// A tail that opens on tool results needs the assistant turn that called them.
	if (branch.slice(start).find((e) => e.type === "message")?.message?.role === "toolResult") {
		start = branch.findLastIndex((e, i) => i < start && e.message?.role === "assistant");
	}
	const firstKept = branch[start];
	if (!firstKept) return undefined;

	return {
		provider: native.provider,
		firstKeptEntryId: firstKept.id,
		userMessages: native.replacementHistory
			.filter((item) => item.role === "user")
			.map((item) => (item.content ?? []).flatMap((part) => part.text ?? []).join("\n"))
			.filter((text) => text !== ""),
		files: compaction.summary?.match(/<files>[\s\S]*<\/files>/)?.[0],
	};
}

// The readable stand-in for an unreadable compaction. `earlierSummary` is the
// newest summary behind it that the new model can read. Pure.
export function trimSummary(cut: UnreadableCompaction, sessionId: string, earlierSummary?: string): string {
	return [
		`[relay] The history before this point was compacted by ${cut.provider} into an encrypted form you cannot read. Only the parts below survive; the conversation since then follows. If you need something from before it, read session://${sessionId} (?turns=1,2 selects turns).`,
		earlierSummary && `<earlier-summary>\n${earlierSummary}\n</earlier-summary>`,
		cut.userMessages.length > 0 && `<earlier-user-messages>\n${cut.userMessages.join("\n\n---\n\n")}\n</earlier-user-messages>`,
		cut.files,
	]
		.filter(Boolean)
		.join("\n\n");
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

	// Commit `cut` as a readable compaction, so the current model's context
	// starts where the old model's did. Must run after the model switch: omp
	// skips the hook when it sees nothing to compact, which it judges by the
	// history the active model reads.
	async function trimToCompaction(ctx: ExtensionCommandContext, cut: UnreadableCompaction, tokensBefore: number | undefined) {
		pi.on("session_before_compact", ({ preparation }) => {
			const behind = preparation.previousPreserveData;
			const readable = !behind?.openaiRemoteCompaction && !behind?.snapcompact;
			return {
				compaction: {
					summary: trimSummary(cut, ctx.sessionManager.getSessionId(), readable ? preparation.previousSummary : undefined),
					shortSummary: "Trimmed to the last compaction",
					firstKeptEntryId: cut.firstKeptEntryId,
					tokensBefore: tokensBefore ?? preparation.tokensBefore,
				},
			};
		});
		// The TUI reports a failed compaction itself instead of throwing;
		// onError sees it in every mode.
		let failure: string | undefined;
		try {
			await ctx.compact({ mode: "soft", suppressContinuation: true, onError: (e) => (failure = e.message) });
		} catch (e) {
			failure = e instanceof Error ? e.message : String(e);
		} finally {
			// omp turns background compaction off while any handler for this
			// event exists, and pi.on has no unsubscribe: drop it from the
			// extension's own handler map.
			const extension: unknown = "extension" in pi ? pi.extension : undefined;
			if (extension && typeof extension === "object" && "handlers" in extension && extension.handlers instanceof Map) {
				extension.handlers.delete("session_before_compact");
			}
		}
		if (failure && !failure.includes("Nothing to compact")) {
			ctx.ui.notify(`relay: could not trim to the last compaction (${failure}); older history is back in context`, "warning");
		}
	}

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

			const tokensBefore = ctx.getContextUsage()?.tokens ?? undefined;
			if (target && !(await pi.setModel(target))) {
				ctx.ui.notify(`relay: could not switch to ${target.provider}/${target.id}`, "error");
				return;
			}
			const current = target ?? ctx.model;

			// Raw branch entries: shake edits them in place in context but the
			// assistant turns (and their models) are the same either way.
			const branch = ctx.sessionManager.getBranch() as Entry[];
			const cut = current && unreadableCompaction(branch, current);
			if (cut) await trimToCompaction(ctx, cut, tokensBefore);

			const priorModels: string[] = [];
			for (const entry of branch) {
				const m = entry.type === "message" ? entry.message : undefined;
				if (m?.role === "assistant" && m.provider && m.model) priorModels.push(`${m.provider}/${m.model}`);
			}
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
