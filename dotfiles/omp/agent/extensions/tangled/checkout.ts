// Checks pull requests out into their own worktrees and pushes them back.

import { withRepoLock } from "@oh-my-pi/pi-coding-agent/utils/repo-lock";
import { getWorktreeDir, hashPath } from "@oh-my-pi/pi-utils";
import { dirname } from "node:path";
import { flags, git, recordRef, requireTangledRemote, type RunOptions, tg, tgJson } from "./tg";

interface PullRequest {
	rkey: string;
	uri: string;
	title: string;
	targetBranch: string;
	base: string;
	head: string;
	rounds: { sourceRepo?: string; sourceBranch?: string }[];
}

interface Repo {
	name: string;
	author: string;
	repoDid: string;
}

/** Where a worktree starts, and the remote branch that `pr_push` updates when there is one. */
interface Start {
	ref: string;
	upstream?: { remote: string; branch: string };
}

export async function checkoutPull(ref: string, force: boolean, options: RunOptions): Promise<string> {
	const origin = await requireTangledRemote(options);
	const [pull, { repoDid }, gitDir] = await Promise.all([
		tgJson<PullRequest>(["pr", "view", recordRef(ref)], options),
		tgJson<Repo>(["repo", "view", origin.repo], options),
		git(["rev-parse", "--path-format=absolute", "--git-common-dir"], options),
	]);
	const targetRepo = pull.uri.split("/")[2];
	const { sourceRepo, sourceBranch } = pull.rounds.at(-1) ?? {};
	if (repoDid !== targetRepo && repoDid !== sourceRepo) {
		throw new Error(`${ref} belongs to another repository; run this from a checkout of that one`);
	}

	const root = dirname(gitDir.trim());
	const branch = `pr-${pull.rkey}`;
	return withRepoLock(
		root,
		async () => {
			const existing = await findWorktree(branch, options);
			if (existing && !force) {
				return describe(pull, branch, existing, "Reused the existing worktree. Pass force to move it to the latest round.");
			}

			let upstream: Start["upstream"];
			if (sourceRepo && sourceBranch) {
				const remote = sourceRepo === repoDid ? origin.name : await addForkRemote(sourceRepo, options);
				if (await fetchBranch(remote, sourceBranch, options)) upstream = { remote, branch: sourceBranch };
			}
			const start: Start = upstream
				? { ref: `refs/remotes/${upstream.remote}/${upstream.branch}`, upstream }
				: { ref: await fetchBase(pull, targetRepo, options) };

			const path = existing ?? getWorktreeDir(`tangled-${pull.rkey}-${hashPath(root)}`);
			if (existing) {
				// `--keep` refuses to discard uncommitted changes.
				await git(["reset", "--keep", start.ref], { ...options, cwd: path });
			} else {
				await git(["worktree", "add", "--no-track", force ? "-B" : "-b", branch, path, start.ref], options);
			}
			if (start.upstream) {
				await rememberUpstream(branch, start.upstream, pull.uri, options);
				return describe(pull, branch, path, `Tracks ${start.upstream.remote}/${start.upstream.branch}; use pr_push to update the pull request.`);
			}
			await applyPatch(pull, { ...options, cwd: path });
			return describe(pull, branch, path, "The source branch is gone, so this was rebuilt from the patch and cannot be pushed back.");
		},
		options.signal,
	);
}

async function findWorktree(branch: string, options: RunOptions): Promise<string | undefined> {
	const listing = await git(["worktree", "list", "--porcelain"], options);
	const entry = listing.split("\n\n").find((text) => text.split("\n").includes(`branch refs/heads/${branch}`));
	return entry?.match(/^worktree (.*)$/m)?.[1];
}

/** False when the branch no longer exists. */
async function fetchBranch(remote: string, branch: string, options: RunOptions): Promise<boolean> {
	const listing = await git(["ls-remote", "--heads", remote, `refs/heads/${branch}`], options);
	if (!listing.trim()) return false;
	await git(["fetch", remote, `+refs/heads/${branch}:refs/remotes/${remote}/${branch}`], options);
	return true;
}

/** Fetches over HTTPS, which needs no key; pushes over SSH. */
async function addForkRemote(repoDid: string, options: RunOptions): Promise<string> {
	const { author, name } = await tgJson<Repo>(["repo", "view", repoDid], options);
	const remote = `fork-${author}-${name}`;
	await git(["config", `remote.${remote}.url`, `https://tangled.org/${repoDid}`], options);
	await git(["config", `remote.${remote}.pushurl`, `git@tangled.org:${repoDid}`], options);
	await git(["config", `remote.${remote}.fetch`, `+refs/heads/*:refs/remotes/${remote}/*`], options);
	return remote;
}

async function fetchBase(pull: PullRequest, targetRepo: string, options: RunOptions): Promise<string> {
	const isLocal = await git(["cat-file", "-e", `${pull.base}^{commit}`], options).then(() => true, () => false);
	if (!isLocal) await git(["fetch", `https://tangled.org/${targetRepo}`, `refs/heads/${pull.targetBranch}`], options);
	return pull.base;
}

async function applyPatch(pull: PullRequest, options: RunOptions): Promise<void> {
	const patch = await tg(["pr", "diff", pull.uri], options);
	await git(["-c", "commit.gpgSign=false", "am", "--3way"], { ...options, stdin: patch });
}

async function rememberUpstream(
	branch: string,
	upstream: { remote: string; branch: string },
	uri: string,
	options: RunOptions,
): Promise<void> {
	await git(["config", `branch.${branch}.remote`, upstream.remote], options);
	await git(["config", `branch.${branch}.merge`, `refs/heads/${upstream.branch}`], options);
	await git(["config", `branch.${branch}.tangledPr`, uri], options);
}

const describe = (pull: PullRequest, branch: string, path: string, note: string) =>
	`# Pull request ${pull.rkey}: ${pull.title}\n\n- Worktree: ${path}\n- Branch: ${branch}\n- Head: ${pull.head}\n- Target: ${pull.targetBranch}\n\n${note}`;

/** Push a branch from `checkoutPull`, then submit it as the pull request's next round. */
export async function pushPull(branch: string | undefined, forceWithLease: boolean, options: RunOptions): Promise<string> {
	const local = branch ?? (await git(["branch", "--show-current"], options)).trim();
	const setting = async (name: string) =>
		(await git(["config", "--get", `branch.${local}.${name}`], options).catch(() => "")).trim();
	const [uri, remote, upstream] = await Promise.all([setting("tangledPr"), setting("remote"), setting("merge")]);
	if (!uri) throw new Error(`Branch "${local}" has no pull request to push to; check it out with pr_checkout first`);

	const lease = forceWithLease ? ["--force-with-lease"] : [];
	await git(["push", ...lease, remote, `refs/heads/${local}:${upstream}`], options);

	const head = (await git(["rev-parse", `refs/heads/${local}`], options)).trim();
	const target = `${remote}/${upstream.replace("refs/heads/", "")}`;
	const round = await submitPublished(["pr", "update", uri, "--head", head], options).catch((error) => {
		throw new Error(`Pushed ${local} to ${target}, but no new round was submitted: ${error.message}`);
	});
	return `Pushed ${local} to ${target}.\n${round}`;
}

export function createPull(
	pull: { title: string; body?: string; head?: string; base?: string; repo?: string; sourceRepo?: string; labels?: string[]; assignees?: string[] },
	options: RunOptions,
): Promise<string> {
	return submitPublished(
		[
			...["pr", "create", "--title", pull.title, "--body", pull.body ?? ""],
			...flags("--head", [pull.head]),
			...flags("--base", [pull.base]),
			...flags("--repo", [pull.repo]),
			...flags("--source-repo", [pull.sourceRepo]),
			...flags("--label", pull.labels),
			...flags("--assign", pull.assignees),
		],
		options,
	);
}

/** Tangled reads pushed branches from a mirror that trails the push by a moment. */
async function submitPublished(command: string[], options: RunOptions): Promise<string> {
	for (let attempt = 1; ; attempt++) {
		try {
			return await tg(command, options);
		} catch (error) {
			const isMirrorBehind = /is not the published tip|confirm published source branch/.test(String(error));
			if (!isMirrorBehind || attempt === 5) throw error;
			await Bun.sleep(2_000);
			options.signal?.throwIfAborted();
		}
	}
}
