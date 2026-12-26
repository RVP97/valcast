// Banxico SIE API parser, exact BigInt integer/centavo FX & UDI converter, and offline fallback.
// Zero floating-point drift on monetary conversions; single read-only host `www.banxico.org.mx`.

export const BANXICO_SIE_BASE = "https://www.banxico.org.mx/SieAPIRest/service/v1/series";

export const BANXICO_SERIES = Object.freeze({
  SF43718: { id: "SF43718", code: "FIX", title: "USD / MXN FIX", unit: "MXN", kind: "fx", rateDecimals: 4 },
  SF60653: { id: "SF60653", code: "DOF", title: "USD / MXN DOF (Pago)", unit: "MXN", kind: "fx", rateDecimals: 4 },
  SP68257: { id: "SP68257", code: "UDI", title: "Valor de la UDI", unit: "MXN", kind: "udi", rateDecimals: 6 },
  SF43783: { id: "SF43783", code: "TIIE28", title: "TIIE a 28 días", unit: "%", kind: "yield", rateDecimals: 4 },
  SF43936: { id: "SF43936", code: "CETES28", title: "CETES a 28 días", unit: "%", kind: "yield", rateDecimals: 2 },
});

export const DEFAULT_SERIES_IDS = Object.freeze(["SF43718", "SF60653", "SP68257", "SF43783", "SF43936"]);

// Scaled to 10^6 micro-units (1.000000 === 1_000_000n) so 4-decimal FIX and 6-decimal UDI are exact.
export const RATE_SCALE = 1_000_000n;
export const CENTAVO_SCALE = 100n;

export class BanxicoApiError extends Error {
  constructor(code, message, { status = null, cause = null } = {}) {
    super(message);
    this.name = "BanxicoApiError";
    this.code = code;
    this.status = status;
    if (cause) this.cause = cause;
  }
}

/**
 * Parses a decimal string (e.g. "17.4215", "8.314521", "$1,250.50") into an exact scaled BigInt
 * with `decimals` fractional places (half-up rounding if extra precision is present).
 */
export function parseDecimalToScaledInt(raw, decimals = 6) {
  const cleaned = String(raw ?? "")
    .trim()
    .replace(/[$€,\s_]/g, "");
  const match = /^([+-])?(\d+)(?:\.(\d+))?$/.exec(cleaned);
  if (!match) {
    throw new RangeError(`Invalid decimal value "${raw}".`);
  }
  const negative = match[1] === "-";
  const intPart = match[2];
  const fracPart = match[3] ?? "";
  const factor = 10n ** BigInt(decimals);

  let scaled;
  if (fracPart.length <= decimals) {
    scaled = BigInt(intPart) * factor + BigInt(fracPart.padEnd(decimals, "0") || "0");
  } else {
    const kept = fracPart.slice(0, decimals);
    const nextDigit = Number(fracPart[decimals]);
    scaled = BigInt(intPart) * factor + BigInt(kept || "0");
    if (nextDigit >= 5) scaled += 1n;
  }
  return negative ? -scaled : scaled;
}

/** Integer division with symmetric half-up rounding for BigInt values. */
export function divRoundHalfUp(numerator, denominator) {
  if (denominator <= 0n) throw new RangeError("Denominator must be positive.");
  const negative = numerator < 0n;
  const absNum = negative ? -numerator : numerator;
  const quotient = (absNum * 2n + denominator) / (denominator * 2n);
  return negative ? -quotient : quotient;
}

/**
 * Converts `amountStr` (in USD or UDI) to exact MXN centavos using a micro-scaled rate (`10^6`).
 * Example: 100.00 USD * 17.4215 MXN/USD -> 174215 centavos ($1,742.15 MXN).
 */
export function convertForeignToMxnCentavos(amountStr, rateMicros) {
  const amountCentavos = parseDecimalToScaledInt(amountStr, 2);
  return divRoundHalfUp(amountCentavos * rateMicros, RATE_SCALE);
}

/**
 * Converts `mxnAmountStr` to exact foreign centavos (USD cents or UDI hundredths) using a micro-scaled rate.
 */
export function convertMxnToForeignCentavos(mxnAmountStr, rateMicros) {
  if (rateMicros <= 0n) throw new RangeError("Rate must be positive.");
  const mxnCentavos = parseDecimalToScaledInt(mxnAmountStr, 2);
  return divRoundHalfUp(mxnCentavos * RATE_SCALE, rateMicros);
}

/** Formats an integer scaled by 10^decimals with thousands separators (zero float rounding). */
export function formatScaledInt(value, decimals = 2, { prefix = "", suffix = "" } = {}) {
  const big = typeof value === "bigint" ? value : BigInt(value);
  const negative = big < 0n;
  const abs = negative ? -big : big;
  const factor = 10n ** BigInt(decimals);
  const whole = abs / factor;
  const frac = decimals > 0 ? `.${String(abs % factor).padStart(decimals, "0")}` : "";
  const grouped = whole.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return `${negative ? "-" : ""}${prefix}${grouped}${frac}${suffix}`;
}

export function formatCentavos(centavos, currency = "MXN") {
  const symbol = currency === "USD" ? "US$" : currency === "MXN" ? "$" : "";
  return formatScaledInt(centavos, 2, { prefix: symbol, suffix: ` ${currency}` });
}

/** Converts Banxico's `DD/MM/YYYY` date string to ISO `YYYY-MM-DD`. */
export function parseBanxicoDate(fecha) {
  const match = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(String(fecha ?? "").trim());
  if (!match) return null;
  const [, dd, mm, yyyy] = match;
  return `${yyyy}-${mm}-${dd}`;
}

/**
 * Parses a Banxico SIE `/series/.../datos/oportuno` (or date-range) JSON response.
 * Skips `"N/E"` holiday/non-business-day sentinels and picks the most recent numeric observation.
 */
export function parseSieResponse(payload) {
  const seriesList = payload?.bmx?.series;
  if (!Array.isArray(seriesList)) {
    throw new BanxicoApiError("INVALID_RESPONSE", "Banxico SIE response missing bmx.series array.");
  }

  const parsed = [];
  for (const entry of seriesList) {
    const id = String(entry?.idSerie ?? "").trim();
    if (!id) continue;
    const meta = BANXICO_SERIES[id] ?? {
      id,
      code: id,
      title: String(entry.titulo ?? id),
      unit: "",
      kind: "other",
      rateDecimals: 4,
    };

    const datos = Array.isArray(entry.datos) ? entry.datos : [];
    // Walk backward to find the latest published numeric value (skipping Banxico's "N/E" sentinel).
    let latest = null;
    for (let i = datos.length - 1; i >= 0; i--) {
      const obs = datos[i];
      const rawDato = String(obs?.dato ?? "").trim();
      if (!rawDato || rawDato.toUpperCase() === "N/E") continue;
      try {
        const valueMicros = parseDecimalToScaledInt(rawDato, 6);
        latest = {
          rawValue: rawDato,
          valueMicros,
          date: parseBanxicoDate(obs.fecha) ?? String(obs.fecha ?? ""),
          rawDate: String(obs.fecha ?? ""),
        };
        break;
      } catch {
        continue;
      }
    }

    parsed.push({
      id,
      code: meta.code,
      title: meta.title,
      unit: meta.unit,
      kind: meta.kind,
      rateDecimals: meta.rateDecimals,
      available: latest !== null,
      valueMicros: latest?.valueMicros ?? null,
      formattedRate:
        latest !== null
          ? formatScaledInt(
              divRoundHalfUp(latest.valueMicros, 10n ** BigInt(6 - meta.rateDecimals)),
              meta.rateDecimals,
              { suffix: meta.unit === "%" ? "%" : ` ${meta.unit}` },
            )
          : "N/E",
      date: latest?.date ?? null,
      source: "live",
    });
  }

  return parsed;
}

/**
 * Formats an offline fallback snapshot when Banxico SIE is unreachable or token is missing,
 * clearly labeling `source: "offline-cache"` so users never confuse stale rates with live FIX.
 */
export function buildOfflineFallbackRates(cachedSnapshot = null) {
  if (cachedSnapshot && Array.isArray(cachedSnapshot.series) && cachedSnapshot.series.length > 0) {
    return {
      source: "offline-cache",
      cachedAt: cachedSnapshot.cachedAt ?? null,
      notice: `Offline fallback · showing cached Banxico rates from ${cachedSnapshot.cachedAt ?? "earlier session"}`,
      series: cachedSnapshot.series.map((s) => ({ ...s, source: "offline-cache" })),
    };
  }
  return {
    source: "offline-unavailable",
    cachedAt: null,
    notice: "Offline fallback · no cached Banxico rates available yet. Configure your SIE token and retry when online.",
    series: DEFAULT_SERIES_IDS.map((id) => {
      const meta = BANXICO_SERIES[id];
      return {
        id,
        code: meta.code,
        title: meta.title,
        unit: meta.unit,
        kind: meta.kind,
        rateDecimals: meta.rateDecimals,
        available: false,
        valueMicros: null,
        formattedRate: "Offline (N/E)",
        date: null,
        source: "offline-unavailable",
      };
    }),
  };
}

export async function fetchBanxicoRates(host, { seriesIds = DEFAULT_SERIES_IDS, cachedSnapshot = null } = {}) {
  const token = await host.keychainGet("sie_api_token");
  if (!token || !String(token).trim()) {
    return buildOfflineFallbackRates(cachedSnapshot);
  }

  const joined = seriesIds.join(",");
  const url = `${BANXICO_SIE_BASE}/${joined}/datos/oportuno`;

  let response;
  try {
    response = await host.httpFetch(url, {
      method: "GET",
      headers: {
        "Bmx-Token": String(token).trim(),
        Accept: "application/json",
      },
    });
  } catch {
    return buildOfflineFallbackRates(cachedSnapshot);
  }

  if (response.status === 401 || response.status === 403) {
    throw new BanxicoApiError("UNAUTHORIZED", "Banxico SIE token was rejected.", { status: response.status });
  }
  if (response.status < 200 || response.status >= 300) {
    return buildOfflineFallbackRates(cachedSnapshot);
  }

  let json;
  try {
    json = typeof response.body === "string" ? JSON.parse(response.body) : response.body;
  } catch (error) {
    throw new BanxicoApiError("INVALID_RESPONSE", "Banxico SIE returned malformed JSON.", {
      status: response.status,
      cause: error,
    });
  }

  return {
    source: "live",
    cachedAt: null,
    notice: null,
    series: parseSieResponse(json),
  };
}
