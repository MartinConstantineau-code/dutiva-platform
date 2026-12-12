import type { Lang } from "./bi.ts";

/** Locale-aware number/currency formatting. Currency is never a bare $. */
export function formatNum(value: number, lang: Lang, opts?: Intl.NumberFormatOptions): string {
  return new Intl.NumberFormat(lang === "fr" ? "fr-CA" : "en-CA", opts).format(value);
}

export function formatMoneyParts(
  amount: number | string,
  currency: string,
  lang: Lang,
): { ccy: string; amount: string; suffix: boolean } {
  const n = typeof amount === "string" ? Number(amount) : amount;
  if (!Number.isFinite(n)) return { ccy: currency, amount: String(amount), suffix: true };
  const formatted = formatNum(n, lang, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  return lang === "fr"
    ? {
        ccy: `$ ${currency === "CAD" ? "CA" : currency === "USD" ? "US" : currency}`,
        amount: formatted,
        suffix: true,
      }
    : {
        ccy: currency === "CAD" ? "CA$" : currency === "USD" ? "US$" : `${currency} `,
        amount: formatted,
        suffix: false,
      };
}

export function formatMoney(amount: number | string, currency: string, lang: Lang): string {
  const { ccy, amount: a, suffix } = formatMoneyParts(amount, currency, lang);
  // en: CA$1,234.56 / US$1,234.56 — fr: 1 234,56 $ CA / 1 234,56 $ US
  return suffix ? `${a} ${ccy}` : `${ccy}${a}`;
}

/* fr-CA sets a narrow no-break space before % ("12,34 %"); en doesn't. */
const pctSuffix = (lang: Lang) => (lang === "fr" ? " %" : "%");

export function formatSignedPct(value: number, lang: Lang): string {
  const sign = value > 0 ? "+" : value < 0 ? "−" : "";
  return `${sign}${formatNum(Math.abs(value), lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}${pctSuffix(lang)}`;
}

/** Unsigned percent at fixed precision — weights, drift, goal progress. */
export function formatPct(value: number, lang: Lang, digits = 1): string {
  return `${formatNum(value, lang, { minimumFractionDigits: digits, maximumFractionDigits: digits })}${pctSuffix(lang)}`;
}

/** A calendar day ("Nov 1, 2026" / "1 nov. 2026"). Date-only ISO strings
    are read as UTC so a 2026-11-01 mark never renders as Oct 31. */
export function formatDay(iso: string | null | undefined, lang: Lang): string | null {
  if (!iso) return null;
  const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(iso);
  const d = new Date(dateOnly ? `${iso}T00:00:00Z` : iso);
  if (Number.isNaN(d.getTime())) return null;
  return new Intl.DateTimeFormat(lang === "fr" ? "fr-CA" : "en-CA", {
    year: "numeric",
    month: "short",
    day: "numeric",
    ...(dateOnly ? { timeZone: "UTC" } : {}),
  }).format(d);
}

export function formatSignedMoney(amount: number, currency: string, lang: Lang): string {
  const sign = amount > 0 ? "+" : amount < 0 ? "−" : "";
  return `${sign}${formatMoney(Math.abs(amount), currency, lang)}`;
}

/** Quantities keep stored precision (≤8dp) — locale grouping, trailing zeros trimmed. */
export function formatQty(amount: number | string, lang: Lang): string {
  const n = typeof amount === "string" ? Number(amount) : amount;
  if (!Number.isFinite(n)) return String(amount);
  return formatNum(n, lang, { maximumFractionDigits: 8 });
}

/** "3h ago" / "1d ago" / "il y a 3 h" — relative age for any dated row;
    rows in a day group must all carry a stamp, not just the <24h ones.
    Null only for undated or future stamps. */
export function formatAgo(iso: string | null | undefined, lang: Lang): string | null {
  if (!iso) return null;
  const ms = Date.now() - Date.parse(iso);
  if (!Number.isFinite(ms) || ms < 0) return null;
  const min = Math.floor(ms / 60_000);
  if (min < 1) return lang === "fr" ? "à l'instant" : "just now";
  if (min < 60) return lang === "fr" ? `il y a ${min} min` : `${min}m ago`;
  const h = Math.floor(min / 60);
  if (h < 24) return lang === "fr" ? `il y a ${h} h` : `${h}h ago`;
  return lang === "fr" ? `il y a ${Math.floor(h / 24)} j` : `${Math.floor(h / 24)}d ago`;
}
