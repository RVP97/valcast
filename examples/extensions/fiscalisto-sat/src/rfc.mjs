// Official Mexican SAT RFC (Registro Federal de Contribuyentes) validator.
// Verifies Persona Física (13 chars), Persona Moral (12 chars), generic SAT RFCs,
// calendar date validity (YYMMDD), and the SAT Anexo 20 mod-11 check digit.

// Official SAT character-value table (indices 0..38).
const SAT_CHAR_TABLE = "0123456789ABCDEFGHIJKLMN&OPQRSTUVWXYZ Ñ";
const SAT_CHAR_VALUE = new Map(
  Array.from(SAT_CHAR_TABLE).map((ch, index) => [ch, index]),
);

const PERSONA_FISICA_RE = /^([A-ZÑ&]{4})(\d{2})(\d{2})(\d{2})([A-Z0-9]{2})([0-9A])$/;
const PERSONA_MORAL_RE = /^([A-ZÑ&]{3})(\d{2})(\d{2})(\d{2})([A-Z0-9]{2})([0-9A])$/;

export const GENERIC_RFCS = Object.freeze({
  XAXX010101000: "Público en General (Nacional)",
  XEXX010101000: "Residente en el Extranjero",
});

/** Normalizes user input by trimming, stripping spaces/hyphens, and uppercasing. */
export function normalizeRfc(raw) {
  if (typeof raw !== "string") return "";
  return raw.trim().replace(/[\s-]+/g, "").toUpperCase();
}

/**
 * Computes the official SAT mod-11 check digit (dígito verificador) for the
 * 12-character Persona Moral prefix (11 chars) or 13-character Persona Física prefix (12 chars).
 */
export function computeSatCheckDigit(rfcWithoutCheckDigit) {
  const clean = normalizeRfc(rfcWithoutCheckDigit);
  if (clean.length !== 11 && clean.length !== 12) {
    throw new RangeError(`Expected 11 or 12 RFC prefix characters, received ${clean.length}.`);
  }
  const padded = clean.length === 11 ? ` ${clean}` : clean;
  let sum = 0;
  for (let i = 0; i < 12; i++) {
    const val = SAT_CHAR_VALUE.get(padded[i]);
    if (val === undefined) {
      throw new RangeError(`Unsupported RFC character "${padded[i]}" at position ${i}.`);
    }
    sum += val * (13 - i);
  }
  const remainder = sum % 11;
  if (remainder === 0) return "0";
  if (remainder === 1) return "A";
  return String(11 - remainder);
}

function isValidCalendarDate(yy, mm, dd) {
  if (mm < 1 || mm > 12 || dd < 1 || dd > 31) return false;
  // Use century 2000 for leap-year check on 00..29 (e.g. 2000, 2024 are leap years) and 1900 for 30..99.
  const year = yy <= 29 ? 2000 + yy : 1900 + yy;
  const candidate = new Date(Date.UTC(year, mm - 1, dd));
  return (
    candidate.getUTCFullYear() === year &&
    candidate.getUTCMonth() === mm - 1 &&
    candidate.getUTCDate() === dd
  );
}

/**
 * Validates a Mexican RFC offline:
 * - Syntax (12 chars Persona Moral or 13 chars Persona Física)
 * - Generic SAT RFC detection (XAXX010101000 / XEXX010101000)
 * - Calendar date validity (YYMMDD including leap years)
 * - SAT mod-11 check digit verification
 */
export function validateRfc(raw) {
  const rfc = normalizeRfc(raw);
  if (!rfc) {
    return { valid: false, rfc, kind: null, reason: "RFC is empty." };
  }
  if (rfc in GENERIC_RFCS) {
    return {
      valid: true,
      rfc,
      kind: "generic",
      label: GENERIC_RFCS[rfc],
      datePart: "010101",
      checkDigit: "0",
      expectedCheckDigit: "0",
    };
  }

  let kind = null;
  let match = null;
  if (rfc.length === 13) {
    kind = "persona_fisica";
    match = PERSONA_FISICA_RE.exec(rfc);
  } else if (rfc.length === 12) {
    kind = "persona_moral";
    match = PERSONA_MORAL_RE.exec(rfc);
  } else {
    return {
      valid: false,
      rfc,
      kind: null,
      reason: `RFC must be 12 (Persona Moral) or 13 (Persona Física) characters; got ${rfc.length}.`,
    };
  }

  if (!match) {
    return {
      valid: false,
      rfc,
      kind,
      reason: "RFC does not match SAT character structure.",
    };
  }

  const [, , yyStr, mmStr, ddStr, , providedDigit] = match;
  const yy = Number(yyStr);
  const mm = Number(mmStr);
  const dd = Number(ddStr);
  if (!isValidCalendarDate(yy, mm, dd)) {
    return {
      valid: false,
      rfc,
      kind,
      reason: `Invalid date segment "${yyStr}${mmStr}${ddStr}" in RFC.`,
    };
  }

  const expectedCheckDigit = computeSatCheckDigit(rfc.slice(0, -1));
  if (providedDigit !== expectedCheckDigit) {
    return {
      valid: false,
      rfc,
      kind,
      datePart: `${yyStr}${mmStr}${ddStr}`,
      checkDigit: providedDigit,
      expectedCheckDigit,
      reason: `Invalid SAT check digit "${providedDigit}" (expected "${expectedCheckDigit}").`,
    };
  }

  return {
    valid: true,
    rfc,
    kind,
    label: kind === "persona_moral" ? "Persona Moral" : "Persona Física",
    datePart: `${yyStr}${mmStr}${ddStr}`,
    checkDigit: providedDigit,
    expectedCheckDigit,
  };
}
