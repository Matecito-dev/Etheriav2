import { beforeAll, describe, expect, it } from "vitest";
import { getCityBuildingAvailability } from "../cityBuildingAvailability.js";
import { loadBuildingConfigs } from "../buildings.js";
import { CITY_GRID_SIZE } from "../cityBuildingFootprints.js";

const ampleResources = { gold: 1_000_000, wood: 1_000_000, stone: 1_000_000, food: 1_000_000, gems: 1_000_000 };

describe("city building availability", () => {
  beforeAll(async () => loadBuildingConfigs());

  it("returns server-suggested free positions and marks existing buildings", () => {
    const result = getCityBuildingAvailability(
      [{ id: "town-hall", type: "TOWN_HALL", level: 2, positionX: 10, positionY: 10 }],
      ampleResources,
    );

    expect(result.find((entry) => entry.type === "TOWN_HALL")).toMatchObject({ status: "BUILT", state: "OPERATIONAL", lifecycle: "BUILT" });
    expect(result.find((entry) => entry.type === "QUARRY")).toMatchObject({
      status: "AVAILABLE",
      state: "UNBUILT",
      lifecycle: "UNBUILT",
      suggestedPosition: { x: 0, y: 0 },
    });
  });

  it("explains resource blocks and reports an active upgrade", () => {
    const result = getCityBuildingAvailability(
      [{ id: "hall", type: "TOWN_HALL", level: 2, positionX: 0, positionY: 0 }],
      { gold: 0, wood: 0, stone: 0, food: 0, gems: 0 },
      [{ buildingType: "TOWN_HALL", targetLevel: 3, isComplete: false }],
    );

    expect(result.find((entry) => entry.type === "TOWN_HALL")).toMatchObject({ status: "UPGRADING", state: "UPGRADING", targetLevel: 3 });
    expect(result.find((entry) => entry.type === "QUARRY")).toMatchObject({ status: "BLOCKED", reason: "NOT_ENOUGH_RESOURCES" });
  });

  it("distinguishes initial construction from an upgrade when the server reports it", () => {
    const result = getCityBuildingAvailability(
      [{ id: "mine", type: "GOLD_MINE", level: 1, positionX: 0, positionY: 0 }],
      ampleResources,
      [{ buildingType: "GOLD_MINE", targetLevel: 1, kind: "BUILD", isComplete: false }],
    );

    expect(result.find((entry) => entry.type === "GOLD_MINE")).toMatchObject({
      status: "UNDER_CONSTRUCTION",
      state: "UNDER_CONSTRUCTION",
      lifecycle: "BUILT",
      targetLevel: 1,
    });
  });

  it("blocks placement when no valid footprint remains", () => {
    const fullGrid = Array.from({ length: CITY_GRID_SIZE * CITY_GRID_SIZE }, (_, index) => ({
      type: "BLOCKER",
      positionX: index % CITY_GRID_SIZE,
      positionY: Math.floor(index / CITY_GRID_SIZE),
    }));
    const quarry = getCityBuildingAvailability(fullGrid, ampleResources).find((entry) => entry.type === "QUARRY");
    expect(quarry).toMatchObject({ status: "BLOCKED", reason: "NO_SPACE", suggestedPosition: null });
  });
});
