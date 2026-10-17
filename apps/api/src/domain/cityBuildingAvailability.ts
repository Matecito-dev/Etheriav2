import { BuildingTypeSchema, type BuildingType, type Resources } from "@etheria/shared";
import { BUILDING_SIZES, CITY_GRID_SIZE } from "./cityBuildingFootprints.js";
import { getBuildingCost } from "./buildings.js";
import { canAfford } from "./resources.js";

type BuildingRecord = {
  id?: string;
  type: BuildingType | string;
  level?: number;
  positionX?: number;
  positionY?: number;
};

/**
 * Read-only construction guidance for clients. The create action remains the
 * authority and revalidates cost, occupancy, and uniqueness when submitted.
 */
export function getCityBuildingAvailability(
  buildings: BuildingRecord[],
  resources: Resources,
  buildQueues: Array<{ buildingType?: string; isComplete?: boolean | string; targetLevel?: number; kind?: string; action?: string }> = [],
) {
  const activeQueue = (queue: { isComplete?: boolean | string }) => queue.isComplete !== true && queue.isComplete !== "true";
  const activeUpgrades = new Set(buildQueues.filter(activeQueue).map((queue) => queue.buildingType));

  return BuildingTypeSchema.options.map((type) => {
    const existing = buildings.find((building) => building.type === type || (type === "TOWER" && building.type === "WALL"));
    if (existing) {
      const queue = buildQueues.find((item) => activeQueue(item) && item.buildingType === type);
      const queueTargetLevel = Number(queue?.targetLevel);
      const isConstruction = Boolean(queue) && (
        (Number.isFinite(queueTargetLevel) && queueTargetLevel <= 1) ||
        queue?.kind === "BUILD" || queue?.action === "BUILD"
      );
      const state = isConstruction ? "UNDER_CONSTRUCTION" : activeUpgrades.has(type) ? "UPGRADING" : "OPERATIONAL";
      return {
        type,
        status: state === "UPGRADING" ? "UPGRADING" : state === "UNDER_CONSTRUCTION" ? "UNDER_CONSTRUCTION" : "BUILT",
        state,
        lifecycle: "BUILT",
        buildingId: existing.id ?? null,
        level: existing.level ?? 1,
        targetLevel: state !== "OPERATIONAL" ? queue?.targetLevel ?? null : null,
        reason: null,
        cost: null,
        suggestedPosition: null,
      };
    }

    const cost = getBuildingCost(type, 1);
    const suggestedPosition = findFreePosition(type, buildings);
    if (!suggestedPosition) {
      return { type, status: "BLOCKED", state: "UNBUILT", lifecycle: "UNBUILT", reason: "NO_SPACE", cost, suggestedPosition: null };
    }
    if (!canAfford(resources, cost)) {
      return { type, status: "BLOCKED", state: "UNBUILT", lifecycle: "UNBUILT", reason: "NOT_ENOUGH_RESOURCES", cost, suggestedPosition };
    }
    return { type, status: "AVAILABLE", state: "UNBUILT", lifecycle: "UNBUILT", reason: null, cost, suggestedPosition };
  });
}

function findFreePosition(type: BuildingType, buildings: BuildingRecord[]) {
  const size = BUILDING_SIZES[type] ?? { w: 1, h: 1 };
  for (let y = 0; y <= CITY_GRID_SIZE - size.h; y++) {
    for (let x = 0; x <= CITY_GRID_SIZE - size.w; x++) {
      const overlaps = buildings.some((building) => {
        const otherSize = BUILDING_SIZES[building.type] ?? { w: 1, h: 1 };
        const bx = building.positionX ?? 0;
        const by = building.positionY ?? 0;
        return x < bx + otherSize.w && x + size.w > bx && y < by + otherSize.h && y + size.h > by;
      });
      if (!overlaps) return { x, y };
    }
  }
  return null;
}
