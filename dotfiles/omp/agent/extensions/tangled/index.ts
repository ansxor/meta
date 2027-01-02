// Tangled for OMP, matching its GitHub integration: `tangled://` URLs, a `tangled` tool, `#123` completion
// and /tangled-review. Everything goes through the `tg` CLI; without it this does nothing.

import type { AutocompleteProviderFactory, ExtensionAPI } from "@oh-my-pi/pi-coding-agent";
import { InternalUrlRouter } from "@oh-my-pi/pi-coding-agent/internal-urls/router";
import { fromWebUrl, tangledScheme } from "./scheme";
import { git, recordRef, tangledRemote, tg } from "./tg";
import { registerTangledTool } from "./tool";

export default function tangled(pi: ExtensionAPI) {
	if (!Bun.which("tg")) return;

	InternalUrlRouter.instance().register(tangledScheme);
	registerTangledTool(pi);

	pi.on("tool_call", (event) => {
		if (event.toolName !== "read" || typeof event.input.path !== "string") return;
		const path = fromWebUrl(event.input.path);
		if (path) return { input: { ...event.input, path } };
	});

	pi.on("session_start", async (_event, ctx) => {
		if (!ctx.hasUI || !(await tangledRemote({ cwd: ctx.cwd }))) return;
		const remotes = await git(["remote", "-v"], { cwd: ctx.cwd });
		ctx.ui.addAutocompleteProvider(completeReferences(remotes.includes("github.com")));
	});

	pi.registerCommand("tangled-review", {
		description: "Review a Tangled pull request: /tangled-review <key or URL> [focus]",
		async handler(args, ctx) {
			const [ref, ...focus] = args.trim().split(/\s+/);
			if (!ref) return ctx.ui.notify("Usage: /tangled-review <key or URL> [focus]", "error");
			const diff = await tg(["pr", "diff", recordRef(ref)], { cwd: ctx.cwd });
			await ctx.annotations.submit({
				source: { kind: "diff", diff, label: `Tangled pull request ${ref}` },
				notes: [],
				review: true,
				focus: focus.join(" ") || undefined,
			});
		},
	});
}

const KINDS = [
	{ word: "pr", section: "pulls", label: "PR", description: "Tangled pull request" },
	{ word: "issue", section: "issues", label: "Issue", description: "Tangled issue" },
];

/** Matches the text before the cursor when it ends in `#123`, `pr #123` or `issue #123`. */
const REFERENCE = /(?:^|[\s"'`(<=])((?:(pr|pull|issue)\s*)?#([1-9]\d*))$/i;

/** The composer asks this method before `getSuggestions`; the exported provider type lacks it. */
interface MentionSource {
	trySyncMentionCompletion?(lines: string[], line: number, column: number, lock?: string): unknown;
}

/** Turn a reference into a `tangled://` URL. GitHub's suggestions stay only if it is a remote too. */
const completeReferences =
	(hasGitHub: boolean): AutocompleteProviderFactory =>
	(current) => {
		const mentions = current as typeof current & MentionSource;
		// Declining a reference here makes the composer fall back to `getSuggestions`.
		const trySyncMentionCompletion = (lines: string[], line: number, column: number, lock?: string) =>
			REFERENCE.test(lines[line]?.slice(0, column) ?? "")
				? null
				: (mentions.trySyncMentionCompletion?.(lines, line, column, lock) ?? null);

		const getSuggestions: typeof current.getSuggestions = async (lines, line, column, signal, onPartial) => {
			const match = lines[line]?.slice(0, column).match(REFERENCE);
			if (!match) return current.getSuggestions(lines, line, column, signal, onPartial);
			const [, prefix, word, key] = match;
			const kind = word?.toLowerCase().replace("pull", "pr");
			const items = KINDS.filter((k) => !kind || k.word === kind).map(({ section, label, description }) => ({
				value: `tangled://${section}/${key}`,
				label: `${label} #${key}`,
				description,
			}));
			const builtIn = hasGitHub ? await current.getSuggestions(lines, line, column, signal) : null;
			return { items: [...items, ...(builtIn?.items ?? [])], prefix };
		};

		const applyCompletion: typeof current.applyCompletion = (lines, line, column, item, prefix) => {
			if (!item.value.startsWith("tangled://") || !prefix.includes("#")) {
				return current.applyCompletion(lines, line, column, item, prefix);
			}
			const before = `${lines[line].slice(0, column - prefix.length)}${item.value} `;
			return {
				lines: lines.with(line, before + lines[line].slice(column)),
				cursorLine: line,
				cursorCol: before.length,
			};
		};

		const overrides = { trySyncMentionCompletion, getSuggestions, applyCompletion };
		return new Proxy(current, {
			get(target, name) {
				if (Object.hasOwn(overrides, name)) return overrides[name as keyof typeof overrides];
				// Bound because the provider keeps its state in private fields.
				const value = Reflect.get(target, name, target);
				return typeof value === "function" ? value.bind(target) : value;
			},
		});
	};
