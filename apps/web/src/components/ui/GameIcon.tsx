"use client";

import { GAME_ICON_PATHS } from "@/data/etheriaGameIcons";

export type GameIconName = keyof typeof GAME_ICON_PATHS;

export function GameIcon({
  name,
  size = 20,
  className = "",
}: {
  name: GameIconName;
  size?: number;
  className?: string;
}) {
  const path = GAME_ICON_PATHS[name];
  const mask = `url("${path}")`;

  return (
    <span
      aria-hidden="true"
      className={`inline-block shrink-0 bg-current ${className}`}
      style={{
        width: size,
        height: size,
        maskImage: mask,
        WebkitMaskImage: mask,
        maskPosition: "center",
        WebkitMaskPosition: "center",
        maskRepeat: "no-repeat",
        WebkitMaskRepeat: "no-repeat",
        maskSize: "contain",
        WebkitMaskSize: "contain",
      }}
    />
  );
}

export function getUnitGameIconName(unitType: string): GameIconName {
  switch (unitType) {
    case "ARCHER": return "archer";
    case "CAVALRY": return "cavalry";
    case "SPY": return "spy";
    case "SIEGE":
    case "CATAPULT": return "hammer";
    case "CROSSBOWMAN": return "bow";
    default: return "combat";
  }
}

export function getTechGameIconName(techId: string): GameIconName {
  const id = techId.toUpperCase();
  if (id.includes("BOW") || id.includes("ARROW") || id.includes("BALLISTIC")) return "bow";
  if (id.includes("CAVALRY") || id.includes("HORSE")) return "cavalry";
  if (id.includes("SPY")) return "spy";
  if (id.includes("WALL") || id.includes("FORTIFICATION") || id.includes("MASONRY")) return "shield";
  if (id.includes("STORAGE") || id.includes("ECONOMY") || id.includes("TRADE")) return "gold";
  if (id.includes("COLLECTION") || id.includes("SIEGE") || id.includes("FORGE")) return "hammer";
  return "combat";
}

export function getBuildingGameIconName(buildingType: string): GameIconName {
  const type = buildingType.toUpperCase();
  if (type.includes("BARRACK")) return "barracks";
  if (type.includes("FARM")) return "food";
  if (type.includes("MINE") || type.includes("STONE")) return "stone";
  if (type.includes("LUMBER") || type.includes("WOOD")) return "wood";
  if (type.includes("STABLE")) return "cavalry";
  if (type.includes("LIBRARY") || type.includes("ACADEMY")) return "research";
  if (type.includes("WALL") || type.includes("TOWER")) return "shield";
  if (type.includes("MARKET") || type.includes("WAREHOUSE")) return "gold";
  if (type.includes("CASTLE") || type.includes("FORT")) return "castle";
  return "village";
}

export function getResourceGameIconName(resource: string): GameIconName {
  switch (resource.toLowerCase()) {
    case "wood": return "wood";
    case "stone": return "stone";
    case "food": return "food";
    default: return "gold";
  }
}

export function getDailyEventGameIconName(eventId: string): GameIconName {
  switch (eventId) {
    case "loot_day": return "combat";
    case "market_day": return "scales";
    case "war_day": return "bow";
    case "research_day": return "research";
    case "production_day": return "hammer";
    case "wonder_siege": return "castle";
    case "training_day": return "shield";
    default: return "flag";
  }
}
