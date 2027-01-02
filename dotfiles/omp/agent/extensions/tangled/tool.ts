// The `tangled` tool: everything that changes something, plus CI watching. Reading is `tangled://`.

import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";
import { checkoutPull, createPull, pushPull } from "./checkout";
import { watchRuns } from "./pipelines";
import { flags, git, recordRef, type RunOptions, tg } from "./tg";

interface Params {
	op: keyof typeof ops;
	repo?: string;
	pr?: string | string[];
	issue?: string;
	title?: string;
	body?: string;
	state?: "open" | "closed" | "completed";
	addLabels?: string[];
	removeLabels?: string[];
	addAssignees?: string[];
	removeAssignees?: string[];
	replyTo?: string;
	head?: string;
	base?: string;
	sourceRepo?: string;
	method?: "merge" | "squash" | "rebase";
	branch?: string;
	force?: boolean;
	forceWithLease?: boolean;
	pipeline?: string;
	commit?: string;
}

type Op = (params: Params, options: RunOptions, onProgress: (status: string) => void) => Promise<string>;

function required<T>(value: T | undefined, name: string): T {
	if (value === undefined) throw new Error(`"${name}" is required`);
	return value;
}

function onePull({ pr }: Params): string {
	if (Array.isArray(pr)) throw new Error("Only pr_checkout takes several pull requests");
	return recordRef(required(pr, "pr"));
}

const STATE_COMMANDS = { open: "reopen", closed: "close", completed: "complete" };

/** `tg` has one command each for text and labels, assignees, and state. */
async function updateTicket(kind: "pr" | "issue", ref: string, params: Params, options: RunOptions): Promise<string> {
	const { title, body, state, addLabels, removeLabels, addAssignees = [], removeAssignees = [] } = params;
	if (kind === "pr" && state === "completed") throw new Error("Only issues can be completed; use pr_merge or closed");
	const inRepo = flags("--repo", [params.repo]);
	const edits = [
		...flags("--title", [title]),
		...flags("--body", [body]),
		...flags("--add-label", addLabels),
		...flags("--remove-label", removeLabels),
	];
	const commands: string[][] = [];
	if (edits.length) commands.push([kind, "edit", ref, ...edits, ...inRepo]);
	if (addAssignees.length || removeAssignees.length) {
		commands.push([kind, "assign", ref, ...addAssignees, ...flags("--remove", removeAssignees), ...inRepo]);
	}
	if (state) commands.push([kind, STATE_COMMANDS[state], ref, ...inRepo]);
	if (!commands.length) throw new Error("Nothing to update");

	let output = "";
	for (const command of commands) output += await tg(command, options);
	return output;
}

const comment = (kind: "pr" | "issue", ref: string, { body, replyTo, repo }: Params, options: RunOptions) =>
	tg(
		[kind, "comment", ref, "--body", required(body, "body"), ...flags("--reply-to", [replyTo]), ...flags("--repo", [repo])],
		options,
	);

const ops = {
	issue_create: ({ title, body = "", repo, addLabels, addAssignees }, options) =>
		tg(
			[
				...["issue", "create", required(title, "title"), "--body", body],
				...flags("--label", addLabels),
				...flags("--assign", addAssignees),
				...flags("--repo", [repo]),
			],
			options,
		),
	issue_update: (params, options) => updateTicket("issue", recordRef(required(params.issue, "issue")), params, options),
	issue_comment: (params, options) => comment("issue", recordRef(required(params.issue, "issue")), params, options),

	pr_create: ({ title, addLabels: labels, addAssignees: assignees, ...pull }, options) =>
		createPull({ ...pull, title: required(title, "title"), labels, assignees }, options),
	pr_update: (params, options) => updateTicket("pr", onePull(params), params, options),
	pr_comment: (params, options) => comment("pr", onePull(params), params, options),
	pr_merge: (params, options) =>
		tg(["pr", "merge", onePull(params), `--${params.method ?? "merge"}`, ...flags("--repo", [params.repo])], options),

	async pr_checkout({ pr, force = false }, options) {
		const refs = [required(pr, "pr")].flat();
		const results: string[] = [];
		const failures: string[] = [];
		for (const ref of refs) {
			try {
				results.push(await checkoutPull(ref, force, options));
			} catch (error) {
				options.signal?.throwIfAborted();
				failures.push(`${ref}: ${error instanceof Error ? error.message : error}`);
			}
		}
		if (!results.length) throw new Error(failures.join("\n") || "No pull requests given");
		return [...results, ...(failures.length ? [`# Failed\n\n${failures.join("\n")}`] : [])].join("\n\n");
	},
	pr_push: ({ branch, forceWithLease = false }, options) => pushPull(branch, forceWithLease, options),

	async run_watch({ pipeline, commit, branch = "HEAD", repo }, options, onProgress) {
		if (pipeline) return watchRuns({ pipeline }, repo, options, onProgress);
		if (repo && !commit) throw new Error('Watching another repository needs "pipeline" or a full "commit" hash');
		const head = commit ?? (await git(["rev-parse", "--verify", `${branch}^{commit}`], options)).trim();
		return watchRuns({ commit: head }, repo, options, onProgress);
	},
	run_retry: ({ pipeline, repo }, options) =>
		tg(["pipeline", "retry", required(pipeline, "pipeline"), "--failed", ...flags("--repo", [repo])], options),
} satisfies Record<string, Op>;

const DESCRIPTION = `Act on Tangled (tangled.org) through \`tg\`. To read PRs, issues, files, commits or CI logs, or to search, \`read\` a tangled:// URL instead.

- \`pr\`/\`issue\`: record key, tangled:// or web URL. \`repo\` (\`handle/repo\`) defaults to the current checkout.
- \`pr_create\`: push the branch first. A PR from a fork needs \`repo\` (target), \`sourceRepo\` and \`base\`.
- \`pr_update\`/\`issue_update\`: \`title\`, \`body\`, \`state\`, add/remove labels and assignees.
- \`pr_checkout\`: PR(s) → dedicated worktrees, never the working tree. \`force\` moves an existing one to the latest round.
- \`pr_push\`: pushes a \`pr_checkout\` branch, then submits the new round. Pushing alone does not update a Tangled PR.
- \`run_watch\`: waits for CI on \`pipeline\`, \`commit\` or \`branch\` (default: HEAD); returns at the first failure with its log tail.
- \`run_retry\`: reruns the failed workflows of \`pipeline\`.
- Writes need \`tg auth login <handle>\`, which the user must run.`;

export function registerTangledTool(pi: ExtensionAPI): void {
	const z = pi.zod;
	const names = z.array(z.string()).optional();
	const parameters = z.object({
		op: z.enum(Object.keys(ops) as [string, ...string[]]),
		repo: z.string().optional(),
		pr: z.union([z.string(), z.array(z.string())]).optional(),
		issue: z.string().optional(),
		title: z.string().optional(),
		body: z.string().describe("Markdown").optional(),
		state: z.enum(["open", "closed", "completed"]).describe("completed: issues only").optional(),
		addLabels: names,
		removeLabels: names,
		addAssignees: names,
		removeAssignees: names,
		replyTo: z.string().describe("key of the comment to reply to").optional(),
		head: z.string().describe("pr_create source branch; default: current").optional(),
		base: z.string().describe("pr_create target branch").optional(),
		sourceRepo: z.string().optional(),
		method: z.enum(["merge", "squash", "rebase"]).describe("pr_merge; default: merge").optional(),
		branch: z.string().describe("local branch for pr_push or run_watch").optional(),
		force: z.boolean().optional(),
		forceWithLease: z.boolean().optional(),
		pipeline: z.string().optional(),
		commit: z.string().describe("full hash").optional(),
	});
	pi.registerTool({
		name: "tangled",
		label: "Tangled",
		description: DESCRIPTION,
		parameters,
		approval: (args) => ((args as Params).op === "run_watch" ? "read" : "exec"),
		async execute(_id, params, signal, onUpdate, ctx) {
			// OMP validates against `parameters` but types this as unknown.
			const input = params as Params;
			const op: Op = ops[input.op];
			const text = await op(input, { cwd: ctx.cwd, signal }, (status) =>
				onUpdate?.({ content: [{ type: "text", text: status }], details: undefined }),
			);
			return { content: [{ type: "text", text: text.trim() }], details: undefined };
		},
	});
}
