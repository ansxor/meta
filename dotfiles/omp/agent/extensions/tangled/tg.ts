// Runs `tg` and `git`.

export interface RunOptions {
	cwd: string;
	signal?: AbortSignal;
	stdin?: string;
}

async function run(command: string[], { cwd, signal, stdin }: RunOptions): Promise<string> {
	const child = Bun.spawn(command, {
		cwd,
		signal,
		stdin: stdin === undefined ? "ignore" : new Blob([stdin]),
		stdout: "pipe",
		stderr: "pipe",
		env: { ...process.env, GIT_TERMINAL_PROMPT: "0" },
	});
	const [stdout, stderr, code] = await Promise.all([
		new Response(child.stdout).text(),
		new Response(child.stderr).text(),
		child.exited,
	]);
	signal?.throwIfAborted();
	if (code !== 0) throw new Error(stderr.trim() || `${command.slice(0, 3).join(" ")} exited with code ${code}`);
	return stdout;
}

export const git = (args: string[], options: RunOptions) => run(["git", ...args], options);

export const tg = (args: string[], options: RunOptions) =>
	run(["tg", ...args, "--non-interactive", "--no-pager"], options);

export const tgMarkdown = (args: string[], options: RunOptions) => tg([...args, "--markdown"], options);

export const tgJson = async <T>(args: string[], options: RunOptions): Promise<T> =>
	JSON.parse(await tg([...args, "--json"], options));

/** Every value as a repeated flag: `["--label", "bug", "--label", "ci"]`. */
export const flags = (name: string, values: (string | undefined)[] = []): string[] =>
	values.flatMap((value) => (value === undefined ? [] : [name, value]));

/** `tg` takes record keys and web URLs, so turn a `tangled://` reference into one of those. */
export const recordRef = (ref: string): string =>
	ref
		.replace(/^tangled:\/\/(?:pulls|issues)\/([^/?#]+).*$/, "$1")
		.replace(/^tangled:\/\/([^?#]*?)(?:\/diff.*)?$/, "https://tangled.org/$1");

/** A Git remote on Tangled; `repo` is its `handle/repo` or repository DID. */
export interface TangledRemote {
	name: string;
	repo: string;
}

/** The checkout's Tangled remote, preferring `origin`; undefined when it has none. */
export async function tangledRemote(options: RunOptions): Promise<TangledRemote | undefined> {
	const listing = await git(["remote", "-v"], options).catch(() => "");
	const remotes = [...listing.matchAll(/^(\S+)\t\S*\btangled\.(?:org|sh)(?::\d+\/|[:/])(\S+?)(?:\.git)?\/? /gm)];
	const remote = remotes.find(([, name]) => name === "origin") ?? remotes[0];
	return remote && { name: remote[1], repo: remote[2] };
}

export async function requireTangledRemote(options: RunOptions): Promise<TangledRemote> {
	const remote = await tangledRemote(options);
	if (!remote) throw new Error(`${options.cwd} is not a checkout of a Tangled repository`);
	return remote;
}
