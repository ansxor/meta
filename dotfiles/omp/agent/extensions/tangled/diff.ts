// Splits a pull request patch into one diff per file per commit.

export interface FileDiff {
	path: string;
	/** Subject of the commit it belongs to; empty when the patch is a bare diff. */
	commit: string;
	added: number;
	removed: number;
	text: string;
}

/** Tangled stores a round as a `git format-patch` series, so a file touched by two commits appears twice. */
export function splitPatch(patch: string): FileDiff[] {
	return patch.split(/^(?=From [0-9a-f]{40} Mon Sep 17 00:00:00 2001$)/m).flatMap((commit) => {
		const isMail = /^From [0-9a-f]{40} /.test(commit);
		// Skip the message, which may quote diffs, and the trailing Git version signature.
		const start = isMail ? commit.indexOf("\n---\n") : 0;
		const end = isMail ? commit.lastIndexOf("\n-- \n") + 1 : 0;
		const diffs = commit.slice(Math.max(start, 0), end || undefined);
		const subject = isMail ? readSubject(commit) : "";
		return diffs
			.split(/^(?=diff --git )/m)
			.filter((text) => text.startsWith("diff --git "))
			.map((text) => ({ path: readPath(text), commit: subject, ...countLines(text), text }));
	});
}

function readSubject(commit: string): string {
	const subject = commit.match(/^Subject: (.*(?:\n[ \t].*)*)/m)?.[1] ?? "";
	return subject.replace(/\n[ \t]/g, " ").replace(/^\[PATCH[^\]]*\] /, "");
}

function readPath(text: string): string {
	const header = text.split(/^@@ /m, 1)[0];
	const path =
		header.match(/^rename to (.*)$/m)?.[1] ??
		header.match(/^\+\+\+ "?b\/(.*?)"?\t?$/m)?.[1] ??
		header.match(/^--- "?a\/(.*?)"?\t?$/m)?.[1];
	// Mode-only, binary and empty-file changes only name the path twice in the first line.
	return path ?? header.match(/^diff --git "?a\/(.*?)"? "?b\/\1"?$/m)?.[1] ?? header.split("\n", 1)[0];
}

function countLines(text: string): { added: number; removed: number } {
	const hunks = text.split(/^(?=@@ )/m).slice(1).join("");
	return { added: hunks.match(/^\+/gm)?.length ?? 0, removed: hunks.match(/^-/gm)?.length ?? 0 };
}

export function listFiles(files: FileDiff[], diffUrl: string): string {
	const rows = files.map(
		({ path, commit, added, removed }, i) =>
			`${i + 1}. ${path}  +${added} -${removed}${commit && `  (${commit})`}\n   ${diffUrl}/${i + 1}`,
	);
	return `# ${files.length} changed file${files.length === 1 ? "" : "s"}\n\n${rows.join("\n")}\n\nFull patch: ${diffUrl}/all`;
}
