// Reads and watches Spindle CI pipelines.

import { type RunOptions, tgJson, tg } from "./tg";

interface Workflow {
	name: string;
	status: string;
	error?: string;
}

interface Pipeline {
	id: string;
	createdAt: string;
	trigger: { $type: string };
	workflows: Workflow[];
}

type Run = Workflow & { pipeline: string };

type LogEvent = {
	control?: { status: string; content: string };
	data?: { content: string };
};

const LOG_TAIL_LINES = 40;
const APPEAR_TIMEOUT_MS = 60_000;

const isUnfinished = ({ status }: Workflow) => ["pending", "running", "blocked"].includes(status);

export async function readLog(id: string, workflow: string, inRepo: string[], options: RunOptions): Promise<string> {
	const { workflows } = await tgJson<Pipeline>(["pipeline", "view", id, ...inRepo], options);
	const run = workflows.find(({ name }) => name === workflow);
	if (!run) throw new Error(`Pipeline ${id} has no workflow "${workflow}"; it has ${workflows.map((w) => w.name).join(", ")}`);
	// `tg pipeline logs` follows an unfinished workflow until it ends.
	if (isUnfinished(run)) throw new Error(`${workflow} is still ${run.status}; its log can be read once it finishes`);

	const output = await tg(["pipeline", "logs", id, "--workflow", workflow, ...inRepo, "--json"], options);
	const events = output.split("\n").filter(Boolean).map((line): LogEvent => JSON.parse(line));
	const log = events.map(({ control, data }) => {
		if (data) return data.content;
		return control?.status === "start" ? `=== ${control.content} ===\n` : "";
	});
	return [run.error && `Error: ${run.error}\n`, ...log].filter(Boolean).join("");
}

/** The newest run of each workflow, so a retry replaces the failure it reruns. */
function latestRuns(pipelines: Pipeline[]): Run[] {
	const newestFirst = pipelines.toSorted((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
	const runs = new Map<string, Run>();
	for (const { id, trigger, workflows } of newestFirst) {
		for (const workflow of workflows) {
			const key = `${trigger.$type} ${workflow.name}`;
			if (!runs.has(key)) runs.set(key, { ...workflow, pipeline: id });
		}
	}
	return [...runs.values()];
}

const listRuns = (runs: Run[]) => runs.map(({ name, status, pipeline }) => `- ${name}: ${status} (${pipeline})`).join("\n");

/**
 * Wait until every workflow passes, one fails, or only ones awaiting approval remain.
 * `target` is a pipeline id, or a commit whose pipelines are all watched.
 */
export async function watchRuns(
	target: { pipeline: string } | { commit: string },
	repo: string | undefined,
	options: RunOptions,
	onProgress: (status: string) => void,
): Promise<string> {
	const inRepo = repo ? ["--repo", repo] : [];
	const fetchPipelines = async () =>
		"pipeline" in target
			? [await tgJson<Pipeline>(["pipeline", "view", target.pipeline, ...inRepo], options)]
			: ((await tgJson<Pipeline[] | null>(
					["pipeline", "list", ...(repo ? [repo] : []), "--commit", target.commit],
					options,
				)) ?? []);

	const startedAt = Date.now();
	while (true) {
		const runs = latestRuns(await fetchPipelines());
		const elapsed = Date.now() - startedAt;

		const unfinished = runs.filter(isUnfinished);
		const failed = runs.filter((run) => !isUnfinished(run) && !["success", "skipped"].includes(run.status));
		if (failed.length) return reportFailures(runs, failed, repo, options);
		if (runs.length && !unfinished.length) return `# All workflows passed\n\n${listRuns(runs)}`;
		if (runs.length && unfinished.every(({ status }) => status === "blocked")) {
			return `# Awaiting approval\n\n${listRuns(runs)}\n\nA maintainer must approve these: \`tg pipeline approve <id>\`.`;
		}
		if (!runs.length && elapsed > APPEAR_TIMEOUT_MS) throw new Error("No pipeline has run for this commit");

		onProgress(runs.length ? listRuns(runs) : "Waiting for a pipeline to start");
		await sleep(elapsed < 60_000 ? 3_000 : 15_000, options.signal);
	}
}

async function reportFailures(runs: Run[], failed: Run[], repo: string | undefined, options: RunOptions) {
	const inRepo = repo ? ["--repo", repo] : [];
	const base = repo ? `tangled://${repo}` : "tangled:/";
	const logs = await Promise.all(
		failed.map(async ({ name, pipeline }) => {
			const log = await readLog(pipeline, name, inRepo, options);
			const tail = log.trimEnd().split("\n").slice(-LOG_TAIL_LINES).join("\n");
			return `## ${name}\n\nFull log: ${base}/pipelines/${pipeline}/workflow/${encodeURIComponent(name)}\n\n${tail}`;
		}),
	);
	return [`# ${failed.length} failed`, listRuns(runs), ...logs].join("\n\n");
}

function sleep(ms: number, signal?: AbortSignal): Promise<void> {
	const { promise, resolve, reject } = Promise.withResolvers<void>();
	const abort = () => {
		clearTimeout(timer);
		reject(signal?.reason);
	};
	const timer = setTimeout(() => {
		signal?.removeEventListener("abort", abort);
		resolve();
	}, ms);
	signal?.addEventListener("abort", abort, { once: true });
	return promise;
}
