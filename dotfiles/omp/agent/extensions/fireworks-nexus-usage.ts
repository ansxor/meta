// Fireworks Nexus plan usage (Pro, Team, Nexus Pass) in `omp usage`, which is
// what Tern's AI usage widgets read, so `usage:fireworks` sits beside Claude
// and Codex. The endpoint is the one the Nexus web app reads
// (gateway.GetNexusPlanUsage). Fireworks does not document it, and it reports
// percentages only: the dollar amounts are superuser-only.

import type { UsageFetchContext, UsageFetchParams, UsageLimit, UsageReport, UsageStatus } from "@oh-my-pi/pi-ai";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

const PROVIDER = "fireworks";
const API = "https://api.fireworks.ai";
const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;

interface PlanWindow {
	usedPercent?: number;
	startTime?: string;
	endTime?: string;
}

interface PlanUsage {
	monthly?: PlanWindow | null;
	rollingWindow?: PlanWindow | null;
	overageStatus?: string;
}

// API key -> `accounts/<account>/users/<user>`; a key never changes owner.
const userNames = new Map<string, string>();

async function userName(apiKey: string, ctx: UsageFetchContext, signal?: AbortSignal): Promise<string | undefined> {
	const known = userNames.get(apiKey);
	if (known) return known;
	const headers = { authorization: `Bearer ${apiKey}` };
	const verified = await ctx.fetch(`${API}/verifyApiKey`, { headers, signal });
	const account = verified.headers.get("x-fireworks-account-id");
	const email = verified.headers.get("x-fireworks-developer-email");
	if (!verified.ok || !account || !email) return undefined;
	const filter = encodeURIComponent(`email="${email}"`);
	const listed = await ctx.fetch(`${API}/v1/accounts/${account}/users?filter=${filter}`, { headers, signal });
	if (!listed.ok) return undefined;
	const { users = [] } = (await listed.json()) as { users?: { name: string; email?: string }[] };
	const name = users.find(user => user.email === email)?.name;
	if (name) userNames.set(apiKey, name);
	return name;
}

function compact(ms: number): string {
	return ms % DAY_MS === 0 ? `${ms / DAY_MS}d` : `${Math.round(ms / HOUR_MS)}h`;
}

function status(usedFraction: number): UsageStatus {
	if (usedFraction >= 1) return "exhausted";
	if (usedFraction >= 0.8) return "warning";
	return "ok";
}

function limit(id: string, label: string, window: PlanWindow | null | undefined): UsageLimit | undefined {
	if (typeof window?.usedPercent !== "number") return undefined;
	const start = Date.parse(window.startTime ?? "");
	const end = Date.parse(window.endTime ?? "");
	if (!Number.isFinite(start) || !Number.isFinite(end)) return undefined;
	const usedFraction = Math.min(1, Math.max(0, window.usedPercent / 100));
	const windowId = compact(end - start);
	return {
		id: `${PROVIDER}:${id}`,
		label,
		scope: { provider: PROVIDER, windowId, shared: true },
		window: { id: windowId, label: windowId, durationMs: end - start, resetsAt: end },
		amount: {
			used: window.usedPercent,
			limit: 100,
			usedFraction,
			remainingFraction: 1 - usedFraction,
			unit: "percent",
		},
		status: status(usedFraction),
	};
}

async function fetchUsage(params: UsageFetchParams, ctx: UsageFetchContext): Promise<UsageReport | null> {
	const apiKey = params.credential.apiKey;
	if (!apiKey) return null;
	try {
		const user = await userName(apiKey, ctx, params.signal);
		if (!user) {
			ctx.logger?.warn("Fireworks Nexus usage: cannot resolve the key's user");
			return null;
		}
		const response = await ctx.fetch(`${API}/v1/${user}/nexusPlanUsage`, {
			headers: { authorization: `Bearer ${apiKey}` },
			signal: params.signal,
		});
		if (!response.ok) {
			ctx.logger?.warn("Fireworks Nexus usage fetch failed", { status: response.status });
			return null;
		}
		const plan = (await response.json()) as PlanUsage;
		const limits = [
			limit("rolling", "Rolling window", plan.rollingWindow),
			limit("period", "Plan period", plan.monthly),
		].filter(entry => entry !== undefined);
		return {
			provider: PROVIDER,
			fetchedAt: Date.now(),
			limits,
			metadata: { planType: "Nexus", overageStatus: plan.overageStatus },
			raw: plan,
		};
	} catch (error) {
		ctx.logger?.warn("Fireworks Nexus usage fetch error", { error: String(error) });
		return null;
	}
}

export default function (pi: ExtensionAPI) {
	pi.registerProvider(PROVIDER, {
		usage: {
			id: PROVIDER,
			cacheVersion: 1,
			fetchUsage,
			supports: params => params.provider === PROVIDER && params.credential.type === "api_key",
		},
	});
}
