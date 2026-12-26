// Entrypoint for Banxico FX & UDI native Valcast extension (apiVersion: 1).

import {
  actionCopy,
  completeEnvelope,
  errorEnvelope,
  node,
  renderEnvelope,
} from "../../shared/wire-v1.mjs";
import {
  convertForeignToMxnCentavos,
  convertMxnToForeignCentavos,
  fetchBanxicoRates,
  formatCentavos,
  parseDecimalToScaledInt,
} from "./sie.mjs";

function isParsableAmount(raw) {
  if (!raw || !String(raw).trim()) return false;
  try {
    parseDecimalToScaledInt(raw, 2);
    return true;
  } catch {
    return false;
  }
}

export function renderRatesTree(snapshot, { amount = "" } = {}) {
  const hasAmount = isParsableAmount(amount);
  const sections = [];

  if (hasAmount) {
    const fxAndUdi = snapshot.series.filter((s) => (s.kind === "fx" || s.kind === "udi") && s.available);
    const convItems = fxAndUdi.flatMap((s) => {
      const unitLabel = s.kind === "udi" ? "UDI" : "USD";
      const toMxn = convertForeignToMxnCentavos(amount, s.valueMicros);
      const fromMxn = convertMxnToForeignCentavos(amount, s.valueMicros);
      const toMxnText = formatCentavos(toMxn, "MXN");
      const fromMxnText = formatCentavos(fromMxn, unitLabel);

      return [
        node(
          "List.Item",
          {
            id: `conv-${s.id}-to-mxn`,
            title: `${amount} ${unitLabel} → ${toMxnText}`,
            subtitle: `${s.title} (${s.formattedRate})`,
            accessories: [{ text: s.date ?? snapshot.source }],
          },
          [node("ActionPanel", {}, [actionCopy("Copy MXN Result", toMxnText)])],
        ),
        node(
          "List.Item",
          {
            id: `conv-${s.id}-from-mxn`,
            title: `${amount} MXN → ${fromMxnText}`,
            subtitle: `${s.title} (${s.formattedRate})`,
            accessories: [{ text: s.date ?? snapshot.source }],
          },
          [node("ActionPanel", {}, [actionCopy(`Copy ${unitLabel} Result`, fromMxnText)])],
        ),
      ];
    });

    if (convItems.length > 0) {
      sections.push(node("List.Section", { title: `Exact Conversion (${amount})` }, convItems));
    }
  }

  sections.push(
    node(
      "List.Section",
      {
        title: snapshot.notice ?? "Official Banco de México (SIE) Series",
      },
      snapshot.series.map((s) =>
        node(
          "List.Item",
          {
            id: s.id,
            title: s.title,
            subtitle: `${s.id} · ${s.code}`,
            accessories: [{ text: s.formattedRate }, ...(s.date ? [{ text: s.date }] : [])],
          },
          [
            node("List.Item.Detail", {
              markdown: [
                `### ${s.title} (\`${s.id}\`)`,
                `- **Value:** **${s.formattedRate}**`,
                `- **Published:** ${s.date ?? "Unavailable"}`,
                `- **Source:** ${s.source === "live" ? "Banxico SIE API (live)" : "Offline fallback"}`,
              ].join("\n"),
            }),
            node("ActionPanel", {}, [
              actionCopy(`Copy ${s.code} Rate`, s.formattedRate),
              actionCopy("Copy Series ID", s.id),
            ]),
          ],
        ),
      ),
    ),
  );

  return node(
    "List",
    {
      navigationTitle: "Banxico · FIX & UDI",
      searchBarPlaceholder: "Filter series or pass amount…",
      isShowingDetail: !hasAmount,
    },
    sections,
  );
}

export function renderMenuTickerTree(snapshot) {
  const fix = snapshot.series.find((s) => s.id === "SF43718");
  const title = fix?.available ? `${fix.formattedRate.replace(" MXN", "")} FIX` : "Banxico Offline";
  return node("MenuBarExtra", { title, tooltip: "Official Banco de México FIX Rate" }, [
    node(
      "MenuBarExtra.Section",
      { title: snapshot.notice ?? "Banxico SIE" },
      snapshot.series.map((s) =>
        node("MenuBarExtra.Item", {
          title: `${s.code}: ${s.formattedRate}${s.date ? ` (${s.date})` : ""}`,
        }),
      ),
    ),
  ]);
}

export async function handleLaunch(message, host, { cachedSnapshot = null } = {}) {
  const { sessionId, command, arguments: args = {} } = message;

  try {
    const snapshot = await fetchBanxicoRates(host, { cachedSnapshot });

    if (command === "copy-fix") {
      const fix = snapshot.series.find((s) => s.id === "SF43718");
      if (!fix?.available) {
        return completeEnvelope(sessionId, {
          hud: "Banxico FIX unavailable (offline)",
        });
      }
      await host.clipboardCopy(fix.formattedRate);
      return completeEnvelope(sessionId, {
        hud: `Copied FIX: ${fix.formattedRate}`,
      });
    }

    if (command === "rates") {
      return renderEnvelope(sessionId, 1, renderRatesTree(snapshot, { amount: args.amount ?? "" }));
    }

    if (command === "menu-ticker") {
      return renderEnvelope(sessionId, 1, renderMenuTickerTree(snapshot));
    }

    return errorEnvelope(sessionId, `Unknown Banxico command "${command}".`, false);
  } catch (error) {
    return errorEnvelope(sessionId, error.message, true);
  }
}
