"use client";

import { useGameStore } from "@/stores/gameStore";
import { useI18n } from "@/i18n";

export function TerrainProductionBadge({ compact = false }: { compact?: boolean }) {
  const { t } = useI18n();
  const terrainKind = useGameStore((state) => state.worldTerrainKind);
  const modifiers = useGameStore((state) => state.terrainProductionModifier);
  if (!terrainKind || !modifiers) return null;

  const effects = Object.entries(modifiers)
    .filter(([, value]) => Math.abs(value - 1) >= 0.005)
    .sort((a, b) => Math.abs(b[1] - 1) - Math.abs(a[1] - 1));
  if (!effects.length) return null;

  const describe = ([resource, value]: [string, number]) => {
    const percentage = Math.round((value - 1) * 100);
    const sign = percentage > 0 ? "+" : "";
    return `${sign}${percentage}% ${t(`play.resources.${resource}`)}`;
  };
  const title = effects.map(describe).join(" · ");
  const mainEffect = describe(effects[0]);
  const terrainLabel = t(`play.terrain.${terrainKind.toLowerCase()}`);

  return (
    <span
      className={`terrain-production-badge pointer-events-auto inline-flex min-w-0 items-center gap-1.5 text-emerald-100/85 ${compact ? "is-compact px-2 py-1 text-[9px]" : "px-2.5 py-1.5 text-[10px]"}`}
      title={`${terrainLabel} · ${title}`}
      aria-label={`${terrainLabel} · ${title}`}
    >
      <span className="terrain-production-mark" aria-hidden="true">✦</span>
      <span className={`terrain-production-name truncate ${compact ? "max-w-[68px]" : "max-w-[120px]"}`}>{terrainLabel}</span>
      <span className={`truncate whitespace-nowrap text-emerald-200 ${compact ? "max-w-[90px]" : "max-w-[160px]"}`}>{mainEffect}</span>
    </span>
  );
}
