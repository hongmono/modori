// How much of Cloudflare's free daily limit is used today. Run it every hour: node usage.ts
// Exit code 0: fine, 1: above 70%, or above the number given (node usage.ts 50000), 2: the question itself failed.
// Needs CLOUDFLARE_ACCOUNT_ID and a CLOUDFLARE_API_TOKEN that can only read Account Analytics.

/** Both limits are 100,000 a day for the whole account, not for one Worker. */
const LIMIT = 100_000;
const WARN = 70_000;
const QUERY = `query ($account: string!, $start: Time!, $end: Time!, $day: Date!) {
  viewer { accounts(filter: { accountTag: $account }) {
    workers: workersInvocationsAdaptive(limit: 10000, filter: { datetime_geq: $start, datetime_leq: $end }) { sum { requests } }
    objects: durableObjectsInvocationsAdaptiveGroups(limit: 10000, filter: { date_geq: $day }) { sum { requests } }
  } }
}`;

export async function usage(account: string, token: string, now = new Date(), warn = WARN): Promise<{ line: string; high: boolean }> {
  const day = now.toISOString().slice(0, 10);
  const response = await fetch("https://api.cloudflare.com/client/v4/graphql", {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({ query: QUERY, variables: { account, day, start: `${day}T00:00:00Z`, end: now.toISOString() } }),
    signal: AbortSignal.timeout(20_000),
  });
  const { data, errors } = (await response.json()) as any;
  const found = data?.viewer?.accounts?.[0];
  // No answer must not look like no traffic.
  if (!response.ok || errors?.length || !Array.isArray(found?.workers) || !Array.isArray(found.objects)) {
    throw new Error(`Cloudflare answered ${response.status}: ${errors?.[0]?.message ?? "no numbers"}`);
  }
  const total = (groups: any[]) => groups.reduce((sum, group) => sum + group.sum.requests, 0) as number;
  const parts = ([["Workers", total(found.workers)], ["Durable Objects", total(found.objects)]] as const)
    .map(([name, used]) => ({ text: `${name} ${used}/${LIMIT} (${Math.round((used / LIMIT) * 100)}%)`, high: used > warn }));
  return { line: `${day} UTC: ${parts.map((p) => p.text).join(", ")}`, high: parts.some((p) => p.high) };
}

if (import.meta.main) {
  const { CLOUDFLARE_ACCOUNT_ID: account, CLOUDFLARE_API_TOKEN: token } = process.env;
  try {
    if (!account || !token) throw new Error("CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN are required");
    const warn = Number(process.argv[2] ?? WARN);
    if (!(warn > 0)) throw new Error("the number of requests to warn at must be above 0");
    const { line, high } = await usage(account, token, new Date(), warn);
    console.log(line);
    if (high) process.exitCode = 1;
  } catch (error) {
    console.error((error as Error).message);
    process.exitCode = 2;
  }
}
