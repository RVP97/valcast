// Mailroom /v1 deliverability & sending queue pulse client.
// Read-only network access scoped strictly to `api.mailroom.app` with zero hardcoded secrets.

export const MAILROOM_API_BASE = "https://api.mailroom.app/v1";

export class MailroomApiError extends Error {
  constructor(code, message, { status = null, cause = null } = {}) {
    super(message);
    this.name = "MailroomApiError";
    this.code = code;
    this.status = status;
    if (cause) this.cause = cause;
  }
}

/**
 * Classifies domain deliverability health using SES / industry thresholds:
 * - critical: bounceRatePct >= 5.0 OR complaintRatePct >= 0.10 OR unverified DNS (DKIM/SPF missing)
 * - degraded: bounceRatePct >= 2.0 OR complaintRatePct >= 0.08 OR missing DMARC OR paused
 * - healthy:  all checks within safe thresholds
 */
export function classifyDomainHealth(domain) {
  const issues = [];
  let severity = "healthy";

  const escalate = (next) => {
    if (next === "critical" || severity === "healthy") severity = next;
  };

  if (!domain.dkimValid) {
    issues.push("DKIM record missing or invalid");
    escalate("critical");
  }
  if (!domain.spfValid) {
    issues.push("SPF record missing or invalid");
    escalate("critical");
  }
  if (!domain.dmarcValid) {
    issues.push("DMARC policy missing");
    escalate("degraded");
  }
  if (domain.bounceRatePct >= 5.0) {
    issues.push(`Bounce rate ${domain.bounceRatePct.toFixed(2)}% (>= 5% critical)`);
    escalate("critical");
  } else if (domain.bounceRatePct >= 2.0) {
    issues.push(`Bounce rate ${domain.bounceRatePct.toFixed(2)}% (>= 2% warning)`);
    escalate("degraded");
  }
  if (domain.complaintRatePct >= 0.1) {
    issues.push(`Complaint rate ${domain.complaintRatePct.toFixed(3)}% (>= 0.10% critical)`);
    escalate("critical");
  } else if (domain.complaintRatePct >= 0.08) {
    issues.push(`Complaint rate ${domain.complaintRatePct.toFixed(3)}% (>= 0.08% warning)`);
    escalate("degraded");
  }
  if (domain.autoPaused) {
    issues.push("Auto-paused by deliverability guard");
    escalate("critical");
  }

  return { grade: severity, issues };
}

export function parseDomainHealthResponse(payload) {
  if (!payload || !Array.isArray(payload.domains)) {
    throw new MailroomApiError("INVALID_RESPONSE", "Mailroom /v1/domains payload missing domains array.");
  }
  return payload.domains.map((raw) => {
    if (!raw || typeof raw.domain !== "string") {
      throw new MailroomApiError("INVALID_RESPONSE", "Domain entry missing domain hostname.");
    }
    const normalized = {
      domain: raw.domain.toLowerCase(),
      verified: Boolean(raw.verified),
      dkimValid: Boolean(raw.dns?.dkim),
      spfValid: Boolean(raw.dns?.spf),
      dmarcValid: Boolean(raw.dns?.dmarc),
      bounceRatePct: Number.isFinite(Number(raw.metrics?.bounceRatePct)) ? Number(raw.metrics.bounceRatePct) : 0,
      complaintRatePct: Number.isFinite(Number(raw.metrics?.complaintRatePct))
        ? Number(raw.metrics.complaintRatePct)
        : 0,
      sent24h: Math.max(0, Number(raw.metrics?.sent24h ?? 0) | 0),
      warmupStage: raw.warmupStage ? String(raw.warmupStage) : "steady",
      autoPaused: Boolean(raw.autoPaused),
    };
    return {
      ...normalized,
      health: classifyDomainHealth(normalized),
    };
  });
}

export function parseQueuePulseResponse(payload) {
  if (!payload || !Array.isArray(payload.queues)) {
    throw new MailroomApiError("INVALID_RESPONSE", "Mailroom /v1/queues/pulse payload missing queues array.");
  }
  return {
    sampledAt: payload.sampledAt ? String(payload.sampledAt) : null,
    queues: payload.queues.map((q) => {
      if (!q || typeof q.name !== "string") {
        throw new MailroomApiError("INVALID_RESPONSE", "Queue entry missing name.");
      }
      const queued = Math.max(0, Number(q.queued ?? 0) | 0);
      const deferred = Math.max(0, Number(q.deferred ?? 0) | 0);
      const delivered1h = Math.max(0, Number(q.delivered1h ?? 0) | 0);
      const bounced1h = Math.max(0, Number(q.bounced1h ?? 0) | 0);
      const p95LatencyMs = Math.max(0, Number(q.p95LatencyMs ?? 0));
      const paused = Boolean(q.paused);
      const state = paused
        ? "paused"
        : deferred >= 50 || p95LatencyMs >= 5000
          ? "degraded"
          : "healthy";
      return {
        name: q.name,
        lane: String(q.lane ?? "transactional"),
        queued,
        deferred,
        delivered1h,
        bounced1h,
        p95LatencyMs,
        paused,
        pauseReason: q.pauseReason ? String(q.pauseReason) : null,
        state,
      };
    }),
  };
}

async function requestJson(host, path) {
  const token = await host.keychainGet("api_token");
  if (!token || !String(token).trim()) {
    throw new MailroomApiError("MISSING_TOKEN", "Mailroom API token is not configured in Valcast Keychain.");
  }

  let response;
  try {
    response = await host.httpFetch(`${MAILROOM_API_BASE}${path}`, {
      method: "GET",
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: "application/json",
      },
    });
  } catch (error) {
    throw new MailroomApiError("NETWORK_ERROR", `Failed to reach Mailroom API: ${error.message}`, {
      cause: error,
    });
  }

  if (response.status === 401) {
    throw new MailroomApiError("UNAUTHORIZED", "Mailroom API token was rejected (401).", { status: 401 });
  }
  if (response.status === 429) {
    throw new MailroomApiError("RATE_LIMITED", "Mailroom API rate limit reached (429).", { status: 429 });
  }
  if (response.status < 200 || response.status >= 300) {
    throw new MailroomApiError("UPSTREAM_ERROR", `Mailroom API returned HTTP ${response.status}.`, {
      status: response.status,
    });
  }

  try {
    return typeof response.body === "string" ? JSON.parse(response.body) : response.body;
  } catch (error) {
    throw new MailroomApiError("INVALID_RESPONSE", "Mailroom API returned malformed JSON.", {
      status: response.status,
      cause: error,
    });
  }
}

export async function fetchDomainHealth(host) {
  return parseDomainHealthResponse(await requestJson(host, "/domains"));
}

export async function fetchQueuePulse(host) {
  return parseQueuePulseResponse(await requestJson(host, "/queues/pulse"));
}
