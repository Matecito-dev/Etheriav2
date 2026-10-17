const HERALDRY_COLORS = [0xb6473e, 0x4474b8, 0x378263, 0x9b6c35, 0x8057a1, 0x27818b] as const;

export function getAllianceHeraldry(allianceId: string) {
  let hash = 2166136261;
  for (let i = 0; i < allianceId.length; i++) hash = Math.imul(hash ^ allianceId.charCodeAt(i), 16777619);
  hash >>>= 0;
  const color = HERALDRY_COLORS[hash % HERALDRY_COLORS.length];
  return {
    color,
    colorHex: `#${color.toString(16).padStart(6, "0")}`,
    motif: (hash >>> 5) % 4,
  };
}
