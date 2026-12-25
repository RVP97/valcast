// Entrypoint for Mailroom Pulse native Valcast extension (apiVersion: 1).

import {
  actionCopy,
  actionOpenInBrowser,
  errorEnvelope,
  node,
  renderEnvelope,
} from "../../shared/wire-v1.mjs";
import { fetchDomainHealth, fetchQueuePulse } from "./client.mjs";

const GRADE_BADGE = {
  healthy: "Healthy",
  degraded: "Attention",
  critical: "Critical",
};

export function renderDomainPulseTree(domains, { filter = "" } = {}) {
  const needle = filter.trim().toLowerCase();
  const visible = needle ? domains.filter((d) => d.domain.includes(needle)) : domains;
  const attention = visible.filter((d) => d.health.grade !== "healthy");
  const healthy = visible.filter((d) => d.health.grade === "healthy");

  const renderItem = (d) =>
    node(
      "List.Item",
      {
        id: d.domain,
        title: d.domain,
        subtitle: `${d.sent24h.toLocaleString("en-US")} sent / 24h`,
        accessories: [{ text: GRADE_BADGE[d.health.grade] }],
      },
      [
        node("List.Item.Detail", {
          markdown: [
            `### ${d.domain} · ${GRADE_BADGE[d.health.grade]}`,
            `- **DNS Auth:** SPF ${d.spfValid ? "PASS" : "FAIL"} · DKIM ${d.dkimValid ? "PASS" : "FAIL"} · DMARC ${d.dmarcValid ? "PASS" : "MISSING"}`,
            `- **Bounce Rate (24h):** ${d.bounceRatePct.toFixed(2)}%`,
            `- **Complaint Rate (24h):** ${d.complaintRatePct.toFixed(3)}%`,
            `- **Warmup:** ${d.warmupStage}${d.autoPaused ? " · **AUTO-PAUSED**" : ""}`,
            ...(d.health.issues.length > 0
              ? ["", "**Active Alerts:**", ...d.health.issues.map((i) => `- ${i}`)]
              : ["", "All deliverability checks passing."]),
          ].join("\n"),
        }),
        node("ActionPanel", {}, [
          actionCopy(
            "Copy Health Summary",
            `${d.domain}: ${d.health.grade} (bounce ${d.bounceRatePct.toFixed(2)}%, complaint ${d.complaintRatePct.toFixed(3)}%)`,
          ),
          actionOpenInBrowser("Open Domain in Mailroom", `https://app.mailroom.app/domains/${d.domain}`),
        ]),
      ],
    );

  const sections = [];
  if (attention.length > 0) {
    sections.push(node("List.Section", { title: `Needs Attention (${attention.length})` }, attention.map(renderItem)));
  }
  sections.push(node("List.Section", { title: `Healthy Domains (${healthy.length})` }, healthy.map(renderItem)));

  return node(
    "List",
    {
      navigationTitle: "Mailroom · Domain Pulse",
      searchBarPlaceholder: "Filter sending domains…",
      isShowingDetail: true,
    },
    sections,
  );
}

export function renderQueuePulseTree(pulse) {
  return node(
    "List",
    {
      navigationTitle: "Mailroom · Queue Pulse",
      searchBarPlaceholder: "Filter sending queues…",
      isShowingDetail: true,
    },
    [
      node(
        "List.Section",
        { title: pulse.sampledAt ? `Sampled ${pulse.sampledAt}` : "Active Queues" },
        pulse.queues.map((q) =>
          node(
            "List.Item",
            {
              id: q.name,
              title: q.name,
              subtitle: `${q.lane} · ${q.queued} queued`,
              accessories: [{ text: q.paused ? "PAUSED" : `p95 ${q.p95LatencyMs}ms` }],
            },
            [
              node("List.Item.Detail", {
                markdown: [
                  `### Queue: ${q.name}`,
                  `- **State:** ${q.state.toUpperCase()}${q.pauseReason ? ` (${q.pauseReason})` : ""}`,
                  `- **Queued / Deferred:** ${q.queued} / ${q.deferred}`,
                  `- **Delivered (1h):** ${q.delivered1h}`,
                  `- **Bounced (1h):** ${q.bounced1h}`,
                  `- **p95 Delivery Latency:** ${q.p95LatencyMs} ms`,
                ].join("\n"),
              }),
              node("ActionPanel", {}, [
                actionCopy("Copy Queue Snapshot", `${q.name}: ${q.state} (${q.queued} queued, ${q.deferred} deferred)`),
              ]),
            ],
          ),
        ),
      ),
    ],
  );
}

export function renderHealthTickerTree(domains, pulse) {
  const criticalCount = domains.filter((d) => d.health.grade === "critical").length;
  const pausedCount = pulse.queues.filter((q) => q.paused).length;
  const title =
    criticalCount > 0 || pausedCount > 0
      ? `Mailroom !${criticalCount + pausedCount}`
      : `Mailroom OK (${domains.length})`;

  return node("MenuBarExtra", { title, tooltip: "Mailroom Deliverability & Queue Pulse" }, [
    node(
      "MenuBarExtra.Section",
      { title: "Domains" },
      domains.slice(0, 5).map((d) =>
        node("MenuBarExtra.Item", {
          title: `${d.domain} — ${GRADE_BADGE[d.health.grade]} (${d.bounceRatePct.toFixed(2)}% bounce)`,
        }),
      ),
    ),
    node(
      "MenuBarExtra.Section",
      { title: "Queues" },
      pulse.queues.slice(0, 5).map((q) =>
        node("MenuBarExtra.Item", {
          title: `${q.name} — ${q.paused ? "PAUSED" : `${q.queued} queued`}`,
        }),
      ),
    ),
  ]);
}

export async function handleLaunch(message, host) {
  const { sessionId, command, arguments: args = {}, preferences = {} } = message;

  try {
    if (command === "domain-pulse") {
      const domains = await fetchDomainHealth(host);
      const primary = preferences.default_domain?.toLowerCase();
      if (primary) {
        domains.sort((a, b) => (a.domain === primary ? -1 : b.domain === primary ? 1 : 0));
      }
      return renderEnvelope(sessionId, 1, renderDomainPulseTree(domains, { filter: args.domain ?? "" }));
    }

    if (command === "queue-pulse") {
      const pulse = await fetchQueuePulse(host);
      return renderEnvelope(sessionId, 1, renderQueuePulseTree(pulse));
    }

    if (command === "health-ticker") {
      const [domains, pulse] = await Promise.all([fetchDomainHealth(host), fetchQueuePulse(host)]);
      return renderEnvelope(sessionId, 1, renderHealthTickerTree(domains, pulse));
    }

    return errorEnvelope(sessionId, `Unknown Mailroom command "${command}".`, false);
  } catch (error) {
    return errorEnvelope(sessionId, error.message, true);
  }
}
