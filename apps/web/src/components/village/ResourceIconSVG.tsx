"use client";

import { GameIcon, type GameIconName } from "@/components/ui/GameIcon";

const RESOURCE_ICON: Record<string, GameIconName> = {
  gold: "gold",
  wood: "wood",
  stone: "stone",
  food: "food",
  gems: "gem",
};

const RESOURCE_TONE: Record<string, string> = {
  gold: "text-amber-300",
  wood: "text-emerald-300",
  stone: "text-slate-300",
  food: "text-yellow-200",
  gems: "text-cyan-300",
};

export function ResourceIconSVG({
  type,
  size = 20,
  className = "",
}: {
  type: string;
  size?: number;
  className?: string;
}) {
  const icon = RESOURCE_ICON[type];
  if (!icon) return null;
  return <GameIcon name={icon} size={size} className={`${RESOURCE_TONE[type] ?? "text-amber-200"} ${className}`} />;
}
