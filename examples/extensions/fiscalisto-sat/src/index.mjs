// Entrypoint for Fiscalisto SAT native Valcast extension (apiVersion: 1).

import {
  actionCopy,
  actionOpenInBrowser,
  actionQuickLook,
  actionSendToShelf,
  completeEnvelope,
  errorEnvelope,
  node,
  renderEnvelope,
} from "../../shared/wire-v1.mjs";
import { fetchSatStatus, formatMxnCentavos, searchCfdis } from "./client.mjs";
import { validateRfc } from "./rfc.mjs";

export function renderSatStatusTree(status, rfcCheck) {
  const opinionTag = status.opinion32dStatus === "positiva" ? "Positiva" : status.opinion32dStatus;
  const efirmaText =
    status.efirmaDaysRemaining === null
      ? "Not synced"
      : `${status.efirmaDaysRemaining}d remaining (${status.efirmaExpiresAt ?? "—"})`;

  return node(
    "List",
    {
      navigationTitle: `Fiscalisto SAT · ${status.rfc}`,
      searchBarPlaceholder: "Filter SAT compliance checks…",
      isShowingDetail: true,
    },
    [
      node("List.Section", { title: `${status.legalName} (${rfcCheck.label ?? "RFC"})` }, [
        node(
          "List.Item",
          {
            id: "opinion-32d",
            title: "Opinión de Cumplimiento (32-D)",
            subtitle: opinionTag,
            accessories: [{ text: status.opinion32dCheckedAt ?? "—" }],
          },
          [
            node("List.Item.Detail", {
              markdown: `### Opinión 32-D: **${opinionTag}**\n\nRFC: \`${status.rfc}\`\nÚltima verificación: ${status.opinion32dCheckedAt ?? "Pendiente"}`,
            }),
            node("ActionPanel", {}, [
              actionCopy("Copy RFC", status.rfc),
              actionOpenInBrowser("Open in Fiscalisto", `https://app.fiscalisto.mx/sat/${status.rfc}`),
            ]),
          ],
        ),
        node(
          "List.Item",
          {
            id: "efos-69b",
            title: "Lista Negra SAT (69-B / EFOS)",
            subtitle: status.efos69bStatus === "clean" ? "Sin observaciones" : status.efos69bStatus,
          },
          [
            node("ActionPanel", {}, [actionCopy("Copy 69-B Status", `${status.rfc}: ${status.efos69bStatus}`)]),
          ],
        ),
        node(
          "List.Item",
          {
            id: "efirma",
            title: "Vigencia e.firma (FIEL)",
            subtitle: efirmaText,
          },
          [
            node("ActionPanel", {}, [actionCopy("Copy Expiry", efirmaText)]),
          ],
        ),
        node(
          "List.Item",
          {
            id: "cfdi-sync",
            title: "Bóveda CFDI 4.0",
            subtitle: `${status.unreconciledCount} sin conciliar · ${status.pendingCfdiCount} pendientes`,
          },
          [
            node("ActionPanel", {}, [
              actionCopy(
                "Copy Sync Summary",
                `${status.rfc} — ${status.unreconciledCount} sin conciliar, ${status.pendingCfdiCount} pendientes`,
              ),
            ]),
          ],
        ),
      ]),
    ],
  );
}

export function renderCfdiListTree(items) {
  return node(
    "List",
    {
      navigationTitle: "Fiscalisto · CFDIs",
      searchBarPlaceholder: "Buscar por emisor, RFC o folio fiscal (UUID)…",
      isShowingDetail: true,
    },
    [
      node(
        "List.Section",
        { title: `${items.length} CFDI(s)` },
        items.map((cfdi) => {
          const actions = [
            actionCopy("Copy UUID", cfdi.uuid),
            actionCopy("Copy Total", formatMxnCentavos(cfdi.totalCentavos)),
          ];
          if (cfdi.pdfPath) actions.push(actionQuickLook("Quick Look PDF", cfdi.pdfPath));
          const shelfFiles = [cfdi.pdfPath, cfdi.xmlPath].filter(Boolean);
          if (shelfFiles.length > 0) actions.push(actionSendToShelf("Send PDF + XML to Shelf", shelfFiles));

          return node(
            "List.Item",
            {
              id: cfdi.uuid,
              title: cfdi.issuerName,
              subtitle: cfdi.issuerRfc,
              accessories: [{ text: formatMxnCentavos(cfdi.totalCentavos) }],
            },
            [
              node("List.Item.Detail", {
                markdown: [
                  `### ${cfdi.issuerName}`,
                  `- **UUID:** \`${cfdi.uuid}\``,
                  `- **RFC:** \`${cfdi.issuerRfc}\``,
                  `- **Subtotal:** ${formatMxnCentavos(cfdi.subtotalCentavos)}`,
                  `- **IVA 16%:** ${formatMxnCentavos(cfdi.ivaCentavos)}`,
                  `- **Retenciones:** ${formatMxnCentavos(cfdi.retencionesCentavos)}`,
                  `- **Total:** **${formatMxnCentavos(cfdi.totalCentavos)}**`,
                  `- **Estado SAT:** ${cfdi.satState} · ${cfdi.reconciled ? "Conciliado" : "Sin conciliar"}`,
                ].join("\n"),
              }),
              node("ActionPanel", {}, actions),
            ],
          );
        }),
      ),
    ],
  );
}

export async function handleLaunch(message, host) {
  const { sessionId, command, arguments: args = {}, preferences = {} } = message;

  try {
    if (command === "validate-rfc") {
      const check = validateRfc(args.rfc ?? "");
      if (!check.valid) {
        return completeEnvelope(sessionId, { hud: `Invalid RFC · ${check.reason}` });
      }
      await host.clipboardCopy(check.rfc);
      return completeEnvelope(sessionId, {
        hud: `Valid RFC · ${check.label} (${check.rfc})`,
      });
    }

    if (command === "sat-status") {
      const targetRfc = args.rfc || preferences.workspace_rfc || "";
      const status = await fetchSatStatus(host, targetRfc || undefined);
      const rfcCheck = validateRfc(status.rfc);
      return renderEnvelope(sessionId, 1, renderSatStatusTree(status, rfcCheck));
    }

    if (command === "search-cfdi") {
      const items = await searchCfdis(host, {
        rfc: preferences.workspace_rfc || undefined,
        query: args.query ?? "",
      });
      return renderEnvelope(sessionId, 1, renderCfdiListTree(items));
    }

    return errorEnvelope(sessionId, `Unknown Fiscalisto command "${command}".`, false);
  } catch (error) {
    return errorEnvelope(sessionId, error.message, true);
  }
}
