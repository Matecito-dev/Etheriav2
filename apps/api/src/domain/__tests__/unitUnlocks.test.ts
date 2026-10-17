import { beforeAll, describe, expect, it } from "vitest";
import { buildUnitCatalog, getUnitUnlockStatus, loadUnitConfigs } from "../units.js";

describe("unit technology unlocks", () => {
  beforeAll(async () => loadUnitConfigs());

  it("keeps baseline units available without research", () => {
    expect(getUnitUnlockStatus("WARRIOR", [])).toEqual({ unlocked: true, requiredTechId: null });
    expect(getUnitUnlockStatus("ARCHER", [])).toEqual({ unlocked: true, requiredTechId: null });
    expect(getUnitUnlockStatus("PIKEMAN", [])).toEqual({ unlocked: true, requiredTechId: null });
    expect(getUnitUnlockStatus("SPY", [])).toEqual({ unlocked: true, requiredTechId: null });
  });

  it.each([
    ["CAVALRY", "HORSE_BREEDING"],
    ["SIEGE", "SIEGE_ENGINEERING"],
    ["CROSSBOWMAN", "REINFORCED_BOWS"],
    ["CATAPULT", "SIEGE_ENGINEERING"],
  ] as const)("requires completed %s research gate %s before training", (unitType, requiredTechId) => {
    expect(getUnitUnlockStatus(unitType, [])).toEqual({ unlocked: false, requiredTechId });
    expect(getUnitUnlockStatus(unitType, [{ techId: requiredTechId, level: 0 }]).unlocked).toBe(false);
    expect(getUnitUnlockStatus(unitType, [{ techId: requiredTechId, level: 1 }])).toEqual({
      unlocked: true,
      requiredTechId,
    });
  });

  it("builds the player catalog from server costs, training times and researched combat bonuses", () => {
    const catalog = buildUnitCatalog(
      [{ techId: "HORSE_BREEDING", level: 1 }],
      { trainingCostReduction: 0.1, unitAttackBonus: { all: 0.2 } },
    );

    expect(Object.keys(catalog)).toHaveLength(8);
    expect(catalog.WARRIOR).toMatchObject({
      unlocked: true,
      costPerUnit: { gold: 18, wood: 27, stone: 0, food: 9, gems: 0 },
      baseTrainingTimeSeconds: 30,
      stats: { attack: 21 },
    });
    expect(catalog.CAVALRY.unlocked).toBe(true);
    expect(catalog.CROSSBOWMAN).toMatchObject({ unlocked: false, requiredTechId: "REINFORCED_BOWS" });
  });
});
