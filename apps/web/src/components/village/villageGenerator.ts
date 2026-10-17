import type { VillageDecorationAsset } from "@/lib/villageLayout";

export interface VillageGeneratorBuilding {
  id: string;
  type: string;
  x: number;
  z: number;
}

export interface GeneratedVillageDecoration {
  id: string;
  asset: VillageDecorationAsset;
  x: number;
  z: number;
  scale: number;
  rotation: number;
}

function createRandom(seed: number) {
  let state = seed >>> 0;
  return () => {
    state += 0x6d2b79f5;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 0x1_0000_0000;
  };
}

function footprintRadius(type: string) {
  if (type === "TOWN_HALL") return 4.2;
  if (["GOLD_MINE", "QUARRY", "BARRACKS", "MARKET", "TOWER", "SAWMILL", "LUMBER_MILL", "ALLIANCE_CENTER"].includes(type)) return 3.1;
  return 2.5;
}

/**
 * Adds a small, repeatable residential edge and work props around the authored
 * building layout. Returned records are presentation only: they never enter
 * city state or affect construction, collision, or production rules.
 */
export function generateVillageDecorations(
  buildings: VillageGeneratorBuilding[],
  visualTier: number,
  seed = 0x37e7a,
): GeneratedVillageDecoration[] {
  if (buildings.length < 4) return [];
  const random = createRandom(seed);
  const minX = Math.min(...buildings.map((building) => building.x));
  const maxX = Math.max(...buildings.map((building) => building.x));
  const minZ = Math.min(...buildings.map((building) => building.z));
  const maxZ = Math.max(...buildings.map((building) => building.z));
  const insetX = Math.min(2.8, Math.max(0.8, (maxX - minX) * 0.12));
  const insetZ = Math.min(2.3, Math.max(0.7, (maxZ - minZ) * 0.12));
  const townHall = buildings.find((building) => building.type === "TOWN_HALL");
  const tier = Math.min(5, Math.max(1, visualTier));
  const targetHomes = 1 + tier;
  const targetProps = 2 + Math.floor(tier / 2);
  const output: GeneratedVillageDecoration[] = [];
  const homes = ["house", "house", "well", "garden", "tree", "bush"] as const;
  const props = ["barrel", "crate", "cart", "crate"] as const;
  const target = targetHomes + targetProps;

  for (let attempt = 0; attempt < target * 100 && output.length < target; attempt++) {
    const x = minX + insetX + random() * Math.max(0.1, maxX - minX - insetX * 2);
    const z = minZ + insetZ + random() * Math.max(0.1, maxZ - minZ - insetZ * 2);
    const isHome = output.filter((item) => item.asset === "house" || item.asset === "well" || item.asset === "garden").length < targetHomes;
    const asset = isHome ? homes[Math.floor(random() * homes.length)] : props[Math.floor(random() * props.length)];
    const clearance = asset === "house" ? 2.2 : asset === "tree" ? 1.4 : 0.9;
    if (buildings.some((building) => Math.hypot(x - building.x, z - building.z) < footprintRadius(building.type) + clearance)) continue;
    if (townHall && Math.hypot(x - townHall.x, z - townHall.z) < 5.1) continue;
    if (output.some((item) => Math.hypot(x - item.x, z - item.z) < (asset === "house" ? 3.2 : 1.8))) continue;
    output.push({
      id: `generated-v1-${output.length}`,
      asset,
      x,
      z,
      scale: asset === "house" ? 1.42 : asset === "well" ? 0.9 : asset === "garden" ? 0.72 : asset === "tree" ? 0.62 : asset === "bush" ? 0.52 : 0.65,
      rotation: random() * Math.PI * 2,
    });
  }

  return output;
}
