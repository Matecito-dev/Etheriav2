import { z } from "zod";

export const HeraldryShapeSchema = z.enum(["heater", "round", "kite", "banner"]);
export const HeraldryPatternSchema = z.enum(["solid", "diagonal", "perPale", "perFess", "quartered", "chevron"]);
export const HeraldrySymbolSchema = z.enum(["wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star"]);

export const HeraldryConfigSchema = z.object({
  shape: HeraldryShapeSchema,
  primaryColor: z.string().regex(/^#[0-9a-fA-F]{6}$/),
  secondaryColor: z.string().regex(/^#[0-9a-fA-F]{6}$/),
  symbol: HeraldrySymbolSchema,
  pattern: HeraldryPatternSchema,
}).strict();

export type HeraldryShape = z.infer<typeof HeraldryShapeSchema>;
export type HeraldryPattern = z.infer<typeof HeraldryPatternSchema>;
export type HeraldrySymbol = z.infer<typeof HeraldrySymbolSchema>;
export type HeraldryConfig = z.infer<typeof HeraldryConfigSchema>;
export type HeraldryDisplay = "shield" | "city-banner" | "alliance-standard";

export const HERALDRY_COLORS = [
  "#24472e", "#173f66", "#762f32", "#49316b", "#a75d24", "#18716b",
  "#be9a42", "#d4c6a1", "#272b31", "#9b3c68", "#66743b", "#3f7180",
] as const;

/** Stable, lightweight fallback for old accounts and alliances without a saved design. */
export function createDefaultHeraldry(seed: string): HeraldryConfig {
  let hash = 2166136261;
  for (let i = 0; i < seed.length; i++) hash = Math.imul(hash ^ seed.charCodeAt(i), 16777619);
  hash >>>= 0;
  const patterns: HeraldryPattern[] = ["solid", "diagonal", "perPale", "perFess", "quartered", "chevron"];
  const shapes: HeraldryShape[] = ["heater", "round", "kite", "banner"];
  const symbols: HeraldrySymbol[] = ["wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star"];
  const primaryIndex = hash % HERALDRY_COLORS.length;
  const secondaryIndex = (hash >>> 7) % HERALDRY_COLORS.length;
  const primary = HERALDRY_COLORS[primaryIndex];
  const secondary = HERALDRY_COLORS[secondaryIndex === primaryIndex ? (secondaryIndex + 1) % HERALDRY_COLORS.length : secondaryIndex];
  return {
    shape: shapes[(hash >>> 3) % shapes.length],
    primaryColor: primary,
    secondaryColor: secondary,
    symbol: symbols[(hash >>> 11) % symbols.length],
    pattern: patterns[(hash >>> 17) % patterns.length],
  };
}

export function normalizeHeraldry(value: unknown, seed = "etheria"): HeraldryConfig {
  const parsed = HeraldryConfigSchema.safeParse(value);
  return parsed.success ? parsed.data : createDefaultHeraldry(seed);
}

const SHIELD_PATHS: Record<HeraldryShape, string> = {
  heater: "M16 12 Q64 2 112 12 L108 76 Q103 112 64 136 Q25 112 20 76 Z",
  round: "M64 7 C96 7 116 28 116 58 C116 94 91 121 64 137 C37 121 12 94 12 58 C12 28 32 7 64 7 Z",
  kite: "M18 12 H110 L103 76 Q96 113 64 137 Q32 113 25 76 Z",
  banner: "M18 12 H110 V108 L64 136 L18 108 Z",
};

const SYMBOLS: Record<HeraldrySymbol, string> = {
  wolf: '<path d="M34 31 22 19l3 27-5 15 12-4 9 19 10-9 13 4 10-14-2-20-16-13-12 10-10-3Z"/><path d="m43 49 5 2m18-2-5 2" fill="none" stroke="currentColor" stroke-width="4" stroke-linecap="round"/><path d="m48 61 8 3 7-4" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"/>',
  eagle: '<path d="M64 49 55 37 10 22l18 30-18 7 33 5 21 22 21-22 33-5-18-7 18-30-45 15-9 12Z"/><path d="M64 43v46" fill="none" stroke="currentColor" stroke-width="5"/><path d="m64 45 13-12-3 21-10 9-10-9-3-21 13 12Z"/>',
  dragon: '<path d="M94 28 72 20 48 29 34 44l15 4-9 12 18-2 13 9-3 22 14-15 14-4 9-13-17-5 16-9-18-3 8-12Z"/><path d="m58 36-21-15 8 25m26 12 19 17" fill="none" stroke="currentColor" stroke-width="5" stroke-linejoin="round"/>',
  castle: '<path d="M26 86V43h13V28h16v15h18V28h16v15h13v43h-22V65H48v21H26Z"/><path d="M20 91h88v10H20zM57 71h14v20H57z"/><path d="M27 50h10v14H27zm50 0h10v14H77z"/>',
  sword: '<path d="m64 14 13 42-13 13-13-13 13-42Z"/><path d="M59 68h10v26H59zM43 88h42v9H43zM53 101h22v7H53z"/>',
  crown: '<path d="m19 44 23 17 22-35 22 35 23-17-9 49H28l-9-49Z"/><path d="M30 101h68v8H30zM19 37h10v10H19zm40-17h10v10H59zm39 17h10v10H98z"/>',
  axe: '<path d="M61 25h9v82h-9zM70 30c27-2 37 11 35 31-2 14-14 20-35 18V30Zm0 11v27c10 1 17-4 18-13 1-9-5-14-18-14Z"/>',
  tree: '<path d="m64 14 30 34H77l24 27H71v19h18v10H39V94h18V75H27l24-27H34l30-34Z"/><path d="M59 101h10v9H59z"/>',
  star: '<path d="m64 15 13 30 33 3-25 22 8 33-29-18-29 18 8-33-25-22 33-3 13-30Z"/>',
};

function patternMarkup(config: HeraldryConfig) {
  const secondary = config.secondaryColor;
  switch (config.pattern) {
    case "diagonal": return `<path d="M-12 36 38-14h22L10 36Zm0 44 94-94h22L10 80Zm44 44 94-94v22l-72 72Z" fill="${secondary}" opacity=".78"/>`;
    case "perPale": return `<path d="M0 0h64v144H0z" fill="${secondary}" opacity=".82"/>`;
    case "perFess": return `<path d="M0 0h128v72H0z" fill="${secondary}" opacity=".82"/>`;
    case "quartered": return `<path d="M0 0h64v72H0zm64 72h64v72H64z" fill="${secondary}" opacity=".82"/>`;
    case "chevron": return `<path d="m-8 20 72 40 72-40v25L64 85-8 45Zm0 49 72 40 72-40v25l-72 40-72-40Z" fill="${secondary}" opacity=".78"/>`;
    default: return "";
  }
}

/** Generate safe inline SVG from the validated design; the same art can be framed as a shield or banner. */
export function createHeraldrySvg(input: unknown, display: HeraldryDisplay = "shield", size = 128, instanceId = "etheria"): string {
  const config = normalizeHeraldry(input);
  const safeInstanceId = instanceId.replace(/[^a-zA-Z0-9_-]/g, "-").slice(0, 80) || "etheria";
  const id = `heraldry-${safeInstanceId}-${display}-${display === "shield" ? config.shape : "standard"}`;
  const shield = display === "shield";
  const path = shield
    ? SHIELD_PATHS[config.shape]
    : display === "city-banner"
      ? "M22 12 H106 V105 L64 132 L22 105 Z"
      : "M20 12 H108 V104 Q103 121 64 138 Q25 121 20 104 Z";
  const innerPath = shield
    ? "M22 17 Q64 8 106 17 L102 75 Q98 106 64 128 Q30 106 26 75 Z"
    : display === "city-banner" ? "M27 18 H101 V101 L64 124 L27 101 Z" : "M25 18 H103 V101 Q98 116 64 130 Q30 116 25 101 Z";
  const motif = SYMBOLS[config.symbol].replaceAll("currentColor", "#f5e6bd");
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 128 144" role="img" aria-label="Emblema heráldico"><defs><clipPath id="${id}-clip"><path d="${path}"/></clipPath><linearGradient id="${id}-shade" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#fff"/><stop offset=".48" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#000"/></linearGradient></defs><path d="${path}" fill="${config.primaryColor}"/><g clip-path="url(#${id}-clip)">${patternMarkup(config)}</g><path d="${path}" fill="none" stroke="#d8bc79" stroke-width="5" stroke-linejoin="round"/><path d="${innerPath}" fill="none" stroke="#f2e2b7" stroke-width="1.5" opacity=".82"/><g color="#f5e6bd" fill="#f5e6bd" stroke="#f5e6bd" stroke-linejoin="round" transform="translate(0 4)">${motif}</g><path d="${path}" fill="url(#${id}-shade)" opacity=".13"/></svg>`;
}
