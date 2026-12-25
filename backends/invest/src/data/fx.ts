/**
 * Money is fixed-precision decimal strings; conversion runs through this one
 * shared module (PRINCIPLES §15, ENGINE §Bookkeeping rules).
 *
 * Amounts are decimal strings ("1234.56"). Internally we compute on scaled
 * integers via BigInt; SCALE is fixed at 28 fractional digits, the core's maximum, which covers
 * crypto quantities and FX rates. Input needing more fractional precision is
 * rejected, never truncated. Arithmetic whose exact result needs another
 * digit rounds half away from zero at this scale; display rounding happens
 * at the edge.
 */

export const SCALE = 28;
const UNIT = 10n ** BigInt(SCALE);

/** String(1e-7) is "1e-7" — expand exponent notation into plain decimals. */
function expandExponential(s: string): string {
  const m = /^(-?\d+(?:\.\d+)?)[eE]([+-]?\d+)$/.exec(s);
  if (!m) return s;
  const neg = m[1].startsWith("-");
  const mant = neg ? m[1].slice(1) : m[1];
  const point = mant.indexOf(".");
  const digits = mant.replace(".", "");
  const newPoint = (point === -1 ? digits.length : point) + Number.parseInt(m[2], 10);
  let out: string;
  if (newPoint <= 0) out = `0.${"0".repeat(-newPoint)}${digits}`;
  else if (newPoint >= digits.length) out = digits + "0".repeat(newPoint - digits.length);
  else out = `${digits.slice(0, newPoint)}.${digits.slice(newPoint)}`;
  return (neg ? "-" : "") + out;
}

/**
 * User-typed amount → canonical decimal string, or null when the text isn't
 * a number. Accepts both locales' conventions: "." or "," decimal marks and
 * space/comma/dot thousands groupings ("0,5", "1 234,56", "1,234.56").
 * Writers pass the result to the engine/Postgres — raw field text is never a
 * valid decimal string (fr-CA types "0,5", a pasted mark reads "1,601.44").
 *
 * A lone comma is the one ambiguous mark: "1,500" is 1500 in en-CA and 1.5
 * in fr-CA, where thousands group with a space. Pass the UI language and fr
 * reads it as decimal; without one, comma-then-three-digits groups — except
 * after a leading zero ("0,125"), which is never a thousands grouping.
 */
export function parseAmount(raw: string, lang?: "en" | "fr"): string | null {
  let t = raw.replace(/\s/g, "");
  if (t === "") return null;
  const lastComma = t.lastIndexOf(",");
  const lastDot = t.lastIndexOf(".");
  if (lastComma !== -1 && lastDot !== -1) {
    // Both marks — the rightmost is the decimal separator.
    t = lastComma > lastDot ? t.replace(/\./g, "").replace(",", ".") : t.replace(/,/g, "");
  } else if (lastComma !== -1) {
    // Commas only — 3-digit groups strip (en, no leading zero); anything
    // else reads as decimal.
    const grouped = lang !== "fr" && /^-?[1-9]\d{0,2}(,\d{3})+$/.test(t);
    t = grouped ? t.replace(/,/g, "") : t.replace(",", ".");
  }
  if (t.startsWith(".")) t = `0${t}`;
  else if (t.startsWith("-.")) t = `-0${t.slice(1)}`;
  return /^-?\d+(\.\d+)?$/.test(t) ? t : null;
}

export function toScaled(amount: string | number): bigint {
  if (typeof amount === "number") {
    if (!Number.isFinite(amount)) throw new Error(`non-finite amount: ${amount}`);
    amount = String(amount);
  }
  const s = expandExponential(amount.trim());
  if (!/^-?\d+(\.\d+)?$/.test(s)) throw new Error(`bad decimal: ${amount}`);
  const neg = s.startsWith("-");
  const [intPart, fracPart = ""] = s.replace(/^-/, "").split(".");
  const exactFrac = fracPart.replace(/0+$/, "");
  if (exactFrac.length > SCALE) {
    throw new Error(`decimal outside fixed precision: ${amount}`);
  }
  const frac = (exactFrac + "0".repeat(SCALE)).slice(0, SCALE);
  const v = BigInt(intPart) * UNIT + BigInt(frac || "0");
  return neg ? -v : v;
}

export function fromScaled(v: bigint): string {
  const neg = v < 0n;
  const a = neg ? -v : v;
  const intPart = a / UNIT;
  let frac = (a % UNIT).toString().padStart(SCALE, "0").replace(/0+$/, "");
  const out = frac ? `${intPart}.${frac}` : intPart.toString();
  return neg && a !== 0n ? `-${out}` : out;
}

/** Canonical decimal text for a numeric-or-string input, or null when it is
    outside the fixed-precision representation. */
export function decimalText(value: unknown): string | null {
  if (typeof value !== "string" && typeof value !== "number") return null;
  try {
    return fromScaled(toScaled(value));
  } catch {
    return null;
  }
}

/** Largest positive quantity, price or ratio accepted from a member/device. */
export const MEMBER_DECIMAL_MAX = "1000000000000";

/**
 * Canonical positive decimal text at the member-input boundary. The core
 * applies the same anti-typo ceiling and 28-fractional-digit representation;
 * the server repeats it because callers can reach the edge directly. Raw
 * localized text, exponent text, zero/negatives, fractional text longer
 * than 28 digits (even when its last digits are zeros), and values above
 * the ceiling are rejected rather than rounded or coerced.
 */
export function positiveMemberDecimalText(value: string): string | null {
  const raw = value.trim();
  if (!/^\d+(\.\d+)?$/.test(raw)) return null;
  const fraction = raw.split(".")[1] ?? "";
  if (fraction.length > 28) return null;
  const exact = decimalText(raw);
  if (exact === null) return null;
  if (decCmp(exact, "0") <= 0 || decCmp(exact, MEMBER_DECIMAL_MAX) > 0) return null;
  return exact;
}

/** Largest positive cash entry accepted from a member/device. */
export const MEMBER_CASH_MAX = "1000000000";

/** Canonical positive cash text at the member-input boundary. Unlike a
    fill's exact settlement decimal, one member cash entry carries at most
    two fractional digits; the server repeats the core's anti-typo ceiling
    rather than trusting PostgreSQL's broader numeric domain. */
export function positiveCashAmountText(value: string): string | null {
  const raw = value.trim();
  if (!/^\d+(\.\d+)?$/.test(raw)) return null;
  const fraction = raw.split(".")[1] ?? "";
  if (fraction.length > 2) return null;
  const exact = decimalText(raw);
  if (exact === null) return null;
  if (decCmp(exact, "0") <= 0 || decCmp(exact, MEMBER_CASH_MAX) > 0) return null;
  return exact;
}

export function decAdd(a: string, b: string): string {
  return fromScaled(toScaled(a) + toScaled(b));
}

export function decSub(a: string, b: string): string {
  return fromScaled(toScaled(a) - toScaled(b));
}

/** Divide with the fixed decimal representation's one rounding rule: half away from zero. */
function divRoundHalfAway(numerator: bigint, denominator: bigint): bigint {
  if (denominator === 0n) throw new Error("division by zero");
  const quotient = numerator / denominator;
  const remainder = numerator % denominator;
  const absRemainder = remainder < 0n ? -remainder : remainder;
  const absDenominator = denominator < 0n ? -denominator : denominator;
  if (absRemainder * 2n < absDenominator) return quotient;
  const positive = (numerator < 0n) === (denominator < 0n);
  return quotient + (positive ? 1n : -1n);
}

export function decMul(a: string, b: string): string {
  return fromScaled(divRoundHalfAway(toScaled(a) * toScaled(b), UNIT));
}

export function decDiv(a: string, b: string): string {
  return fromScaled(divRoundHalfAway(toScaled(a) * UNIT, toScaled(b)));
}

/** `part / whole * 100` as one fixed-decimal division, with no rounded ratio in between. */
export function decPercent(part: string, whole: string): string {
  return fromScaled(divRoundHalfAway(toScaled(part) * 100n * UNIT, toScaled(whole)));
}

const WORK_EXTRA_DIGITS = 10;
const WORK_FACTOR = 10n ** BigInt(WORK_EXTRA_DIGITS);
const WORK_UNIT = UNIT * WORK_FACTOR;

const toWork = (value: string | number): bigint => toScaled(value) * WORK_FACTOR;
const fromWork = (value: bigint): string => fromScaled(divRoundHalfAway(value, WORK_FACTOR));
const workMul = (a: bigint, b: bigint): bigint => divRoundHalfAway(a * b, WORK_UNIT);
const workDiv = (a: bigint, b: bigint): bigint => divRoundHalfAway(a * WORK_UNIT, b);

const WORK_TWO = WORK_UNIT * 2n;
const LN2_WORK = BigInt("69314718055994530941723212145817656807");

/** Natural logarithm for positive fixed-decimal input, at extra working precision. */
function workLn(x: bigint): bigint {
  if (x <= 0n) throw new Error("logarithm of a non-positive decimal");
  let normalized = x;
  let powers = 0n;
  const lower = (WORK_UNIT * 4n) / 5n;
  const upper = (WORK_UNIT * 5n) / 4n;
  while (normalized < lower) {
    normalized = workMul(normalized, WORK_TWO);
    powers -= 1n;
  }
  while (normalized > upper) {
    normalized = workDiv(normalized, WORK_TWO);
    powers += 1n;
  }
  const z = workDiv(normalized - WORK_UNIT, normalized + WORK_UNIT);
  const z2 = workMul(z, z);
  let term = z;
  let sum = z;
  for (let k = 1; k < 200; k++) {
    term = workMul(term, z2);
    const add = divRoundHalfAway(term, BigInt(2 * k + 1));
    if (add === 0n) break;
    sum += add;
  }
  return powers * LN2_WORK + sum * 2n;
}

/** Exponential for the small logarithm magnitudes used in projection powers. */
function workExp(x: bigint): bigint {
  let term = WORK_UNIT;
  let sum = WORK_UNIT;
  for (let n = 1; n < 200; n++) {
    term = workMul(term, x);
    term = divRoundHalfAway(term, BigInt(n));
    if (term === 0n) break;
    sum += term;
  }
  return sum;
}

function workPowInteger(base: bigint, exponent: bigint): bigint {
  let result = WORK_UNIT;
  let factor = base;
  let remaining = exponent;
  while (remaining > 0n) {
    if (remaining & 1n) result = workMul(result, factor);
    remaining >>= 1n;
    if (remaining) factor = workMul(factor, factor);
  }
  return result;
}

/** Fixed-decimal power, including fractional exponents of positive bases and integer exponents of negative bases, rounded at the fixed scale. */
export function decPow(base: string | number, exponent: string | number): string {
  const canonicalBase = decimalText(base);
  const canonicalExponent = decimalText(exponent);
  if (canonicalBase === null || canonicalExponent === null) {
    throw new Error(`bad decimal power: ${base}^${exponent}`);
  }
  if (decCmp(canonicalExponent, "0") === 0) return "1";
  const baseW = toWork(canonicalBase);
  if (baseW === 0n) {
    if (decCmp(canonicalExponent, "0") < 0) throw new Error("zero to a negative power");
    return "0";
  }
  const exponentW = toWork(canonicalExponent);
  const negative = exponentW < 0n;
  const magnitude = negative ? -exponentW : exponentW;
  const whole = magnitude / WORK_UNIT;
  const fraction = magnitude % WORK_UNIT;
  const negativeBase = baseW < 0n;
  if (negativeBase && fraction !== 0n) throw new Error("fractional power of a negative decimal");
  const baseMagnitude = negativeBase ? -baseW : baseW;
  let result = workPowInteger(baseMagnitude, whole);
  if (fraction !== 0n) {
    result = workMul(result, workExp(workMul(fraction, workLn(baseMagnitude))));
  }
  if (negativeBase && (whole & 1n) === 1n) result = -result;
  if (negative) result = workDiv(WORK_UNIT, result);
  return fromWork(result);
}

/** Floor at a decimal place without passing through binary floating point. */
export function decFloor(value: string | number, places: number): string {
  if (!Number.isInteger(places) || places < 0 || places > SCALE) {
    throw new Error(`bad decimal places: ${places}`);
  }
  const factor = 10n ** BigInt(SCALE - places);
  const scaled = toScaled(value);
  let quotient = scaled / factor;
  if (scaled < 0n && scaled % factor !== 0n) quotient -= 1n;
  return fromScaled(quotient * factor);
}

/** Floor the quotient at a decimal place by exact integer division. */
export function decDivFloor(a: string | number, b: string | number, places: number): string {
  if (!Number.isInteger(places) || places < 0 || places > SCALE) {
    throw new Error(`bad decimal places: ${places}`);
  }
  const denominator = toScaled(b);
  if (denominator === 0n) throw new Error("division by zero");
  const numerator = toScaled(a) * 10n ** BigInt(places);
  let quotient = numerator / denominator;
  if (numerator % denominator !== 0n && (numerator < 0n) !== (denominator < 0n)) quotient -= 1n;
  return fromScaled(quotient * 10n ** BigInt(SCALE - places));
}

/** Decimal places needed to keep `sig` significant figures, never fewer than four. */
export function significantPlaces(value: string | number, sig = 8): number {
  const d = decimalText(value);
  if (d === null) throw new Error(`bad decimal: ${value}`);
  const plain = d.replace(/^-/, "");
  const [intPart, fracPart = ""] = plain.split(".");
  let exponent: number;
  if (intPart !== "0") {
    exponent = intPart.length - 1;
  } else {
    const zeros = fracPart.match(/^0*/)?.[0].length ?? 0;
    if (zeros === fracPart.length) return Math.max(4, sig - 1);
    exponent = -(zeros + 1);
  }
  return Math.min(SCALE, Math.max(4, sig - 1 - exponent));
}

/** Round half away from zero to significant figures, with the price path's four-decimal floor. */
export function decRoundSignificant(value: string | number, sig = 8): string {
  return decRound(value, significantPlaces(value, sig));
}

function integerSqrt(n: bigint): bigint {
  if (n < 0n) throw new Error("square root of a negative");
  if (n === 0n) return 0n;
  let x = n;
  let y = (x + 1n) / 2n;
  while (y < x) {
    x = y;
    y = (x + n / x) / 2n;
  }
  return x;
}

/** Square root rounded to nearest at the fixed decimal representation. */
export function decSqrt(value: string | number): string {
  const scaled = toScaled(value);
  if (scaled < 0n) throw new Error("square root of a negative");
  if (scaled === 0n) return "0";
  const target = scaled * UNIT;
  const root = integerSqrt(target);
  const low = target - root * root;
  const high = (root + 1n) * (root + 1n) - target;
  return fromScaled(low >= high ? root + 1n : root);
}

export function decCmp(a: string | number, b: string | number): number {
  const d = toScaled(a) - toScaled(b);
  return d < 0n ? -1 : d > 0n ? 1 : 0;
}

export function decIsZero(a: string): boolean {
  return toScaled(a) === 0n;
}

export function decIsPositive(a: string): boolean {
  return toScaled(a) > 0n;
}

export function decIsNegative(a: string): boolean {
  return toScaled(a) < 0n;
}

export function decAbs(a: string): string {
  const v = toScaled(a);
  return fromScaled(v < 0n ? -v : v);
}

/** Round half away from zero to `places` decimals (-1.005 → -1.01); returns a decimal string. */
export function decRound(a: string | number, places: number): string {
  const v = toScaled(a);
  const factor = 10n ** BigInt(SCALE - places);
  const half = factor / 2n;
  const rounded = v >= 0n ? (v + half) / factor : (v - half) / factor;
  return fromScaled(rounded * factor);
}

/**
 * FX rates as a map "FROM:TO" -> rate (decimal string). One FX path: every
 * conversion in engine, theses, goals, and surfaces goes through convert().
 * `asOf` ("FROM:TO" -> ISO stamp) rides along when the rates came from
 * stored rows, so readers can say a rate is old instead of using it quietly.
 */
export type FxRates = Map<string, string> & { asOf?: Map<string, string> };

/** fx_rates rows → FxRates; prefers the exact `rate_text` cast over the JSON number. */
export function fxRatesFromRows(rows: Record<string, unknown>[]): FxRates {
  const rates: FxRates = new Map();
  const asOf = new Map<string, string>();
  for (const r of rows) {
    const from = r.from_ccy;
    const to = r.to_ccy;
    const raw = typeof r.rate_text === "string" ? r.rate_text : r.rate;
    if (typeof from !== "string" || typeof to !== "string" || raw === null || raw === undefined) {
      continue;
    }
    let rate: string;
    try {
      rate = fromScaled(toScaled(typeof raw === "number" ? raw : String(raw)));
    } catch {
      continue;
    }
    rates.set(`${from}:${to}`, rate);
    if (typeof r.as_of === "string") asOf.set(`${from}:${to}`, r.as_of);
  }
  rates.asOf = asOf;
  return rates;
}

/** A stored rate that is zero, negative, or malformed is no rate at all. */
function usable(rate: string | undefined): rate is string {
  if (rate === undefined) return false;
  try {
    return toScaled(rate) > 0n;
  } catch {
    return false;
  }
}

export function fxRate(from: string, to: string, rates: FxRates): string | null {
  if (from === to) return "1";
  const direct = rates.get(`${from}:${to}`);
  if (usable(direct)) return direct;
  const inverse = rates.get(`${to}:${from}`);
  if (usable(inverse)) return decDiv("1", inverse);
  return null;
}

/** Stamp of the row fxRate would use for from→to; null when unknown or identity. */
export function fxRateAsOf(from: string, to: string, rates: FxRates): string | null {
  if (from === to || !rates.asOf) return null;
  if (usable(rates.get(`${from}:${to}`))) return rates.asOf.get(`${from}:${to}`) ?? null;
  if (usable(rates.get(`${to}:${from}`))) return rates.asOf.get(`${to}:${from}`) ?? null;
  return null;
}

/** Returns converted amount in `to`, or null when no usable rate exists. */
export function convert(amount: string, from: string, to: string, rates: FxRates): string | null {
  try {
    const rate = fxRate(from, to, rates);
    return rate === null ? null : decMul(amount, rate);
  } catch {
    // A malformed or zero rate row degrades to "unobservable", never a crash.
    return null;
  }
}
