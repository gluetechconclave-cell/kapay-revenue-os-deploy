export interface SchedulerEnv {
  SYNC_ENABLED?: string;
  SYNC_ENDPOINT?: string;
  SYNC_TOKEN?: string;
}

export interface ScheduledEventLike {
  cron: string;
  scheduledTime?: number;
}

type Fetcher = typeof fetch;

function validateEndpoint(value: string): URL {
  let endpoint: URL;
  try {
    endpoint = new URL(value);
  } catch {
    throw new Error("scheduler_endpoint_invalid");
  }
  if (
    endpoint.protocol !== "https:" ||
    !endpoint.hostname.endsWith(".supabase.co") ||
    endpoint.pathname !== "/functions/v1/admitad-sync" ||
    endpoint.search.length > 0 ||
    endpoint.hash.length > 0 ||
    endpoint.username.length > 0 ||
    endpoint.password.length > 0
  ) {
    throw new Error("scheduler_endpoint_invalid");
  }
  return endpoint;
}

/**
 * Calls the private Supabase Edge Function only when explicitly enabled.
 * No public fetch route is exposed; the Cron Trigger is the only entry point.
 */
export async function runScheduledSync(
  env: SchedulerEnv,
  fetcher: Fetcher = fetch,
): Promise<void> {
  if (env.SYNC_ENABLED !== "true") return;
  if (!env.SYNC_ENDPOINT || !env.SYNC_TOKEN) {
    throw new Error("scheduler_configuration_incomplete");
  }
  const endpoint = validateEndpoint(env.SYNC_ENDPOINT);
  const response = await fetcher(endpoint.toString(), {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-kapay-sync-token": env.SYNC_TOKEN,
    },
    body: "{}",
    redirect: "error",
  });
  if (!response.ok) throw new Error("scheduled_sync_failed");
  let result: { ok?: boolean; cursor_committed?: boolean };
  try {
    result = await response.json() as { ok?: boolean; cursor_committed?: boolean };
  } catch {
    throw new Error("scheduled_sync_response_invalid");
  }
  if (result.ok !== true || result.cursor_committed !== true) {
    throw new Error("scheduled_sync_not_committed");
  }
}

export default {
  async scheduled(event: ScheduledEventLike, env: SchedulerEnv): Promise<void> {
    await runScheduledSync(env);
  },
  async fetch(): Promise<Response> {
    return new Response("Not found", {
      status: 404,
      headers: { "Cache-Control": "no-store" },
    });
  },
};
