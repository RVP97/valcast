// Fiscalisto /v1 API client with typed error handling and zero hardcoded secrets.
// All HTTP calls go through Valcast's capability-checked host bridge (`api.fiscalisto.mx`).

import { validateRfc } from "./rfc.mjs";

export const FISCALISTO_API_BASE = "https://api.fiscalisto.mx/v1";

export class FiscalistoApiError extends Error {
  constructor(code, message, { status = null, retryAfterSeconds = null, cause = null } = {}) {
    super(message);
    this.name = "FiscalistoApiError";
    this.code = code;
    this.status = status;
    this.retryAfterSeconds = retryAfterSeconds;
    if (cause) this.cause = cause;
  }
}

export function formatMxnCentavos(centavos) {
  const big = typeof centavos === "bigint" ? centavos : BigInt(Math.round(Number(centavos)));
  const negative = big < 0n;
  const abs = negative ? -big : big;
  const whole = abs / 100n;
  const frac = String(abs % 100n).padStart(2, "0");
  const grouped = whole.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return `${negative ? "-" : ""}$${grouped}.${frac} MXN`;
}

export function parseSatStatusResponse(payload) {
  if (!payload || typeof payload !== "object" || typeof payload.rfc !== "string") {
    throw new FiscalistoApiError("INVALID_RESPONSE", "Fiscalisto /v1/status payload missing rfc.");
  }
  const opinion = payload.opinion32d ?? {};
  const efirma = payload.efirma ?? {};
  const sync = payload.satSync ?? {};
  return {
    rfc: payload.rfc.toUpperCase(),
    legalName: String(payload.legalName ?? payload.rfc),
    opinion32dStatus: String(opinion.status ?? "unknown"),
    opinion32dCheckedAt: opinion.checkedAt ? String(opinion.checkedAt) : null,
    efos69bStatus: String(payload.efos69bStatus ?? "clean"),
    efirmaDaysRemaining: Number.isFinite(Number(efirma.daysRemaining)) ? Number(efirma.daysRemaining) : null,
    efirmaExpiresAt: efirma.expiresAt ? String(efirma.expiresAt) : null,
    pendingCfdiCount: Math.max(0, Number(sync.pendingCfdiCount ?? 0) | 0),
    unreconciledCount: Math.max(0, Number(sync.unreconciledCount ?? 0) | 0),
    lastSyncedAt: sync.lastSyncedAt ? String(sync.lastSyncedAt) : null,
  };
}

export function parseCfdiListResponse(payload) {
  if (!payload || !Array.isArray(payload.items)) {
    throw new FiscalistoApiError("INVALID_RESPONSE", "Fiscalisto /v1/cfdi payload missing items array.");
  }
  return payload.items.map((item) => {
    if (!item || typeof item.uuid !== "string") {
      throw new FiscalistoApiError("INVALID_RESPONSE", "CFDI item missing uuid.");
    }
    return {
      uuid: item.uuid.toUpperCase(),
      direction: item.direction === "emitido" ? "emitido" : "recibido",
      issuerRfc: String(item.issuerRfc ?? "").toUpperCase(),
      issuerName: String(item.issuerName ?? "Desconocido"),
      issuedAt: String(item.issuedAt ?? ""),
      subtotalCentavos: BigInt(item.subtotalCentavos ?? 0),
      ivaCentavos: BigInt(item.ivaCentavos ?? 0),
      retencionesCentavos: BigInt(item.retencionesCentavos ?? 0),
      totalCentavos: BigInt(item.totalCentavos ?? 0),
      satState: item.satState === "cancelado" ? "cancelado" : "vigente",
      reconciled: Boolean(item.reconciled),
      pdfPath: item.pdfPath ? String(item.pdfPath) : null,
      xmlPath: item.xmlPath ? String(item.xmlPath) : null,
    };
  });
}

async function requestJson(host, path, { query = {} } = {}) {
  const token = await host.keychainGet("api_token");
  if (!token || !String(token).trim()) {
    throw new FiscalistoApiError(
      "MISSING_TOKEN",
      "Fiscalisto API token is not configured in Valcast Keychain.",
    );
  }

  const url = new URL(`${FISCALISTO_API_BASE}${path}`);
  for (const [k, v] of Object.entries(query)) {
    if (v !== undefined && v !== null && String(v).trim() !== "") {
      url.searchParams.set(k, String(v).trim());
    }
  }

  let response;
  try {
    response = await host.httpFetch(url.toString(), {
      method: "GET",
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: "application/json",
      },
    });
  } catch (error) {
    throw new FiscalistoApiError("NETWORK_ERROR", `Failed to reach Fiscalisto API: ${error.message}`, {
      cause: error,
    });
  }

  if (response.status === 401) {
    throw new FiscalistoApiError("UNAUTHORIZED", "Fiscalisto API token was rejected (401).", { status: 401 });
  }
  if (response.status === 403) {
    throw new FiscalistoApiError("FORBIDDEN", "Token lacks access to this RFC workspace (403).", { status: 403 });
  }
  if (response.status === 404) {
    throw new FiscalistoApiError("NOT_FOUND", "Requested SAT resource was not found (404).", { status: 404 });
  }
  if (response.status === 429) {
    const retryAfter = Number(response.headers?.["retry-after"] ?? response.headers?.["Retry-After"] ?? 30);
    throw new FiscalistoApiError("RATE_LIMITED", "Fiscalisto API rate limit reached (429).", {
      status: 429,
      retryAfterSeconds: Number.isFinite(retryAfter) ? retryAfter : 30,
    });
  }
  if (response.status < 200 || response.status >= 300) {
    throw new FiscalistoApiError(
      "UPSTREAM_ERROR",
      `Fiscalisto API returned HTTP ${response.status}.`,
      { status: response.status },
    );
  }

  try {
    return typeof response.body === "string" ? JSON.parse(response.body) : response.body;
  } catch (error) {
    throw new FiscalistoApiError("INVALID_RESPONSE", "Fiscalisto API returned malformed JSON.", {
      status: response.status,
      cause: error,
    });
  }
}

export async function fetchSatStatus(host, rfc) {
  if (rfc) {
    const check = validateRfc(rfc);
    if (!check.valid) {
      throw new FiscalistoApiError("INVALID_RFC", check.reason);
    }
  }
  const payload = await requestJson(host, "/status", { query: rfc ? { rfc } : {} });
  return parseSatStatusResponse(payload);
}

export async function searchCfdis(host, { rfc, query = "", filter = "all" } = {}) {
  const payload = await requestJson(host, "/cfdi", {
    query: {
      rfc,
      q: query,
      filter: filter === "all" ? undefined : filter,
    },
  });
  return parseCfdiListResponse(payload);
}
