"use client";

import { GameIcon, type GameIconName } from "@/components/ui/GameIcon";

type SidebarNavIconId = "summary" | "village" | "buildings" | "army" | "research" | "map" | "quests" | "mail" | "alliance" | "market";

const ICON_NAME: Record<SidebarNavIconId, GameIconName> = {
  summary: "summary",
  village: "village",
  buildings: "house",
  army: "crossed-swords",
  research: "research",
  map: "map",
  quests: "checklist",
  mail: "mail",
  alliance: "alliance",
  market: "market",
};

export function SidebarNavIcon({
  id,
  size = 28,
  className = "",
}: {
  id: SidebarNavIconId;
  size?: number;
  className?: string;
}) {
  return <GameIcon name={ICON_NAME[id]} size={size} className={className} />;
}
