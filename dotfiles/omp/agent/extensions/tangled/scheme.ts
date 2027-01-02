// The read-only `tangled://` scheme. Paths mirror tangled.org, so a web URL becomes one by swapping the prefix;
// without a handle and repository they mean the current checkout.

import type { InternalResource, InternalUrl, ResolveContext } from "@oh-my-pi/pi-coding-agent/internal-urls/types";
import { listFiles, splitPatch } from "./diff";
import { readLog } from "./pipelines";
import { flags, requireTangledRemote, type RunOptions, tg, tgJson, tgMarkdown } from "./tg";

interface Request {
	/** `handle/repo`; undefined for the current checkout. */
	repo?: string;
	/** URL of the repository, without a trailing slash. */
	base: string;
	args: string[];
	query: URLSearchParams;
	options: RunOptions;
}

interface Page {
	content: string | Buffer;
	contentType?: string;
	notes?: string[];
}

const LIST_FILTERS = ["state", "author", "label", "query", "since", "until", "sort", "order", "limit"];

const inRepo = ({ repo }: Request) => flags("--repo", [repo]);
const onRepo = ({ repo }: Request) => (repo ? [repo] : []);

function filters({ query }: Request, allowed: string[]): string[] {
	const unknown = [...query.keys()].find((name) => !allowed.includes(name));
	if (unknown) throw new Error(`Unknown filter "${unknown}"; use ${allowed.join(", ")}`);
	return [...query].flatMap(([name, value]) => [`--${name}`, value]);
}

function notFound({ base, args }: Request, section: string): never {
	throw new Error(`Nothing at ${base}/${[section, ...args].join("/")}`);
}

const sections: Record<string, (request: Request) => Promise<Page>> = {
	async pulls(request) {
		const [key, view, file, ...rest] = request.args;
		if (!key) return listTickets("pr", request);
		const diffUrl = `${request.base}/pulls/${key}/diff`;
		if (!view) {
			const command = ["pr", "view", key, ...inRepo(request), "--comments", "--checks"];
			return { content: await tgMarkdown(command, request.options), notes: [`Changed files: ${diffUrl}`] };
		}
		if (view !== "diff" || rest.length) notFound(request, "pulls");

		const patch = await tg(["pr", "diff", key, ...inRepo(request)], request.options);
		if (file === "all") return { content: patch, contentType: "text/plain" };
		const files = splitPatch(patch);
		if (!file) return { content: listFiles(files, diffUrl) };
		const diff = files[Number(file) - 1];
		if (!diff) throw new Error(`${diffUrl}/${file} is out of range; the pull request has ${files.length} file diffs`);
		return { content: diff.text, contentType: "text/plain", notes: [`File ${file} of ${files.length}: ${diff.path}`] };
	},

	async issues(request) {
		const [key, ...rest] = request.args;
		if (!key) return listTickets("issue", request);
		if (rest.length) notFound(request, "issues");
		return { content: await tgMarkdown(["issue", "view", key, ...inRepo(request), "--comments"], request.options) };
	},

	async tree(request) {
		const [ref = "HEAD", ...path] = request.args;
		const command = ["repo", "tree", ...onRepo(request), "--ref", ref, "--path", path.join("/")];
		return { content: await tgMarkdown(command, request.options) };
	},

	async blob(request) {
		const [ref, ...path] = request.args;
		if (!path.length) notFound(request, "blob");
		const file = path.join("/");
		const { encoding, content } = await tgJson<{ encoding: string; content: string }>(
			["repo", "blob", file, ...onRepo(request), "--ref", ref],
			request.options,
		);
		if (encoding !== "base64") return { content, contentType: "text/plain" };
		return { content: Buffer.from(content, "base64"), contentType: Bun.file(file).type };
	},

	async commits(request) {
		const [ref = "HEAD", ...rest] = request.args;
		if (rest.length) notFound(request, "commits");
		const command = ["repo", "commits", ...onRepo(request), "--ref", ref, ...filters(request, ["path", "limit"])];
		return { content: await tgMarkdown(command, request.options) };
	},

	async pipelines(request) {
		const [id, view, workflow, ...rest] = request.args;
		if (!id) {
			const command = ["pipeline", "list", ...onRepo(request), ...filters(request, ["commit", "trigger", "limit"])];
			return { content: await tgMarkdown(command, request.options) };
		}
		if (!view) {
			return {
				content: await tgMarkdown(["pipeline", "view", id, ...inRepo(request)], request.options),
				notes: [`Workflow log: ${request.base}/pipelines/${id}/workflow/<name>`],
			};
		}
		if (view !== "workflow" || !workflow || rest.length) notFound(request, "pipelines");
		return { content: await readLog(id, workflow, inRepo(request), request.options), contentType: "text/plain" };
	},
};

async function listTickets(kind: "pr" | "issue", request: Request): Promise<Page> {
	const limit = request.query.has("limit") ? [] : ["--limit", "30"];
	const command = [kind, "list", ...onRepo(request), ...limit, ...filters(request, LIST_FILTERS)];
	return { content: await tgMarkdown(command, request.options) };
}

async function readPage(url: InternalUrl, context?: ResolveContext): Promise<Page> {
	const cwd = context?.cwd ?? process.cwd();
	const { signal } = context ?? {};
	const query = url.searchParams;
	const path = (url.rawPathname ?? "").split("/").filter(Boolean).map(decodeURIComponent);
	const host = url.rawHost.replace(/^@/, "");

	if (host === "search") {
		const command = ["repo", "search", query.get("query") ?? "", "--limit", query.get("limit") ?? "30"];
		return { content: await tgMarkdown(command, { cwd, signal }) };
	}

	// Only handles and DIDs contain these, so section names never look like an owner.
	const isOwner = /[.:]/.test(host);
	if (isOwner && !path.length) return { content: await tgMarkdown(["repo", "list", host], { cwd, signal }) };

	const repo = isOwner ? `${host}/${path[0]}` : undefined;
	const [section, ...args] = isOwner ? path.slice(1) : [host, ...path].filter(Boolean);
	const request: Request = {
		repo,
		base: repo ? `tangled://${repo}` : "tangled:/",
		args,
		query,
		options: { cwd: (isOwner ? undefined : context?.activeRepoRoot) ?? cwd, signal },
	};
	if (!section) {
		const target = repo ?? (await requireTangledRemote(request.options)).repo;
		return { content: await tgMarkdown(["repo", "view", target], request.options) };
	}
	if (!Object.hasOwn(sections, section)) {
		throw new Error(`Unknown section "${section}"; use ${Object.keys(sections).join(", ")}`);
	}
	return sections[section](request);
}

export const tangledScheme = {
	scheme: "tangled",
	spec: { backing: "remote", selectors: "lines", immutable: true } as const,

	promptDoc: () =>
		"- tangled://<handle>/<repo>/pulls/<key> / …/issues/<key> (tangled://pulls/<key> in a Tangled checkout): Tangled (tangled.org) PR/issue with comments and checks; without <key>: list; …/pulls/<key>/diff: changed files, /diff/<i> one, /diff/all full. Also …/blob/<ref>/<path>, …/tree/<ref>/<path>, …/commits/<ref>, …/pipelines[/<id>[/workflow/<name>]]; bare repo: overview + README.",

	promptReference: () =>
		`tangled:// paths match tangled.org web URLs; percent-encode slashes in <ref>. PR and issue lists take ?${LIST_FILTERS.map((name) => `${name}=`).join("&")} (any state unless given; dates YYYY-MM-DD). tangled://search?query= finds repositories.`,

	async resolve(url: InternalUrl, context?: ResolveContext): Promise<InternalResource<string | Buffer>> {
		const { content, contentType = "text/markdown", notes } = await readPage(url, context);
		return { url: url.href, content, contentType, size: Buffer.byteLength(content), notes };
	},
};

const WEB_REPO = /[^/?#]*[.:][^/?#]*\/[^/?#:]+/.source;
const WEB_PAGE = /(?:pulls|issues)(?:\/[^/?#:]+)?|(?:tree|blob|commits|pipelines)(?:\/[^?#:]+)?/.source;
const WEB_URL = new RegExp(`^https://tangled\\.org/@?(${WEB_REPO}(?:/(?:${WEB_PAGE}))?(?:[#:].*)?)$`);

/**
 * The `tangled://` form of a tangled.org page this scheme can read, keeping any `:10-20` selector.
 * Undefined for other pages and for queries, whose names differ on the web.
 */
export function fromWebUrl(url: string): string | undefined {
	const path = url.match(WEB_URL)?.[1];
	return path && `tangled://${path}`;
}
