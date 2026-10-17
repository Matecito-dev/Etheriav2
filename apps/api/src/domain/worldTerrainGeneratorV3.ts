import type { TerrainKind } from "./worldTerrainConfigData.js";
import { fbmNoise } from "./azgaarHeightmap.js";
import { generateCellHeightmap } from "./voronoiHeightmap.js";
import { buildSiteOfPixel } from "./voronoiGraph.js";
import type { WorldTerrainPreset } from "./worldTerrainPresets.js";

export type TerrainV3Data = {
  cells: TerrainKind[];
  heights: Uint8Array;
  riverFlow: Uint8Array;
  lakeMask: Uint8Array;
  moisture: Uint8Array;
  mountainStrength: Uint8Array;
  mountainRanges: number;
  lakes: number;
};

type Point = { x: number; y: number };
type MountainRange = { points: Point[]; halfWidth: number; amplitude: number; seed: number };

const PRESET_SHAPING: Record<WorldTerrainPreset, {
  rangeCount: number; rangeWidth: number; elevation: number;
  temperature: number; moisture: number; lakes: number;
}> = {
  CLASSIC: { rangeCount: 0, rangeWidth: 1, elevation: 0, temperature: 0, moisture: 1, lakes: 1 },
  HIGHLANDS: { rangeCount: 2, rangeWidth: 1.28, elevation: 5, temperature: -0.03, moisture: 1.05, lakes: 1.3 },
  GREAT_PLAINS: { rangeCount: -2, rangeWidth: 0.68, elevation: -8, temperature: 0.02, moisture: 1.02, lakes: 0.7 },
  FROZEN_NORTH: { rangeCount: 0, rangeWidth: 1.05, elevation: 1, temperature: -0.32, moisture: 1.08, lakes: 1.1 },
  DRYLANDS: { rangeCount: 1, rangeWidth: 0.92, elevation: 3, temperature: 0.12, moisture: 0.52, lakes: 0.35 },
  BROKEN_KINGDOMS: { rangeCount: 3, rangeWidth: 1.18, elevation: 1, temperature: 0, moisture: 0.98, lakes: 1.2 },
  ANCIENT_WORLD: { rangeCount: 1, rangeWidth: 1.05, elevation: 0, temperature: 0.01, moisture: 1.08, lakes: 1.45 },
};

function mulberry32(seed: number) {
  let state = seed | 0;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function clamp(value: number, min: number, max: number) {
  return Math.max(min, Math.min(max, value));
}

function createMountainRanges(seed: number, cols: number, rows: number, preset: WorldTerrainPreset): MountainRange[] {
  const rng = mulberry32(seed ^ 0x4d4f554e);
  const shaping = PRESET_SHAPING[preset];
  const count = clamp(3 + Math.floor(rng() * 6) + shaping.rangeCount, 2, 10);
  const size = Math.min(cols, rows);
  const ranges: MountainRange[] = [];

  for (let index = 0; index < count; index++) {
    const angle = rng() * Math.PI;
    const dirX = Math.cos(angle), dirY = Math.sin(angle);
    const perpX = -dirY, perpY = dirX;
    const centerX = cols * (0.25 + rng() * 0.5);
    const centerY = rows * (0.25 + rng() * 0.5);
    const halfLength = size * (0.22 + rng() * 0.20);
    const waveAmplitude = size * (0.018 + rng() * 0.025);
    const phaseA = rng() * Math.PI * 2;
    const phaseB = rng() * Math.PI * 2;
    const frequencyA = 1.1 + rng() * 1.3;
    const frequencyB = 2.2 + rng() * 2.0;
    const points: Point[] = [];

    for (let step = 0; step <= 12; step++) {
      const t = step / 12;
      const along = (t * 2 - 1) * halfLength;
      const lateral = waveAmplitude * (
        Math.sin(t * frequencyA * Math.PI * 2 + phaseA) * 0.72
        + Math.sin(t * frequencyB * Math.PI * 2 + phaseB) * 0.28
      );
      points.push({
        x: clamp(centerX + dirX * along + perpX * lateral, cols * 0.025, cols * 0.975),
        y: clamp(centerY + dirY * along + perpY * lateral, rows * 0.025, rows * 0.975),
      });
    }

    ranges.push({
      points,
      halfWidth: size * (0.010 + rng() * 0.010) * shaping.rangeWidth,
      amplitude: (15 + rng() * 11) * shaping.rangeWidth,
      seed: seed + index * 7919,
    });
  }

  return ranges;
}

function distanceToSegmentSquared(x: number, y: number, a: Point, b: Point) {
  const dx = b.x - a.x, dy = b.y - a.y;
  const lengthSq = dx * dx + dy * dy || 1;
  const t = clamp(((x - a.x) * dx + (y - a.y) * dy) / lengthSq, 0, 1);
  const ox = x - (a.x + t * dx), oy = y - (a.y + t * dy);
  return ox * ox + oy * oy;
}

function smoothElevation(source: Float32Array, cols: number, rows: number) {
  const horizontal = new Float32Array(source.length);
  const result = new Float32Array(source.length);
  for (let row = 0; row < rows; row++) {
    const offset = row * cols;
    for (let col = 0; col < cols; col++) {
      const left = source[offset + Math.max(0, col - 1)];
      const right = source[offset + Math.min(cols - 1, col + 1)];
      horizontal[offset + col] = (left + 2 * source[offset + col] + right) * 0.25;
    }
  }
  for (let row = 0; row < rows; row++) {
    const above = Math.max(0, row - 1) * cols;
    const here = row * cols;
    const below = Math.min(rows - 1, row + 1) * cols;
    for (let col = 0; col < cols; col++) {
      result[here + col] = (horizontal[above + col] + 2 * horizontal[here + col] + horizontal[below + col]) * 0.25;
    }
  }
  return result;
}

function carveOptionalLakes(
  heights: Float32Array,
  mountainStrength: Uint8Array,
  cols: number,
  rows: number,
  seed: number,
  preset: WorldTerrainPreset,
): { lakeMask: Uint8Array; count: number } {
  const rng = mulberry32(seed ^ 0x4c414b45);
  const lakeMask = new Uint8Array(heights.length);
  const lakeScale = PRESET_SHAPING[preset].lakes;
  const count = rng() < 0.05 / Math.max(0.2, lakeScale)
    ? 0
    : Math.min(3, Math.max(0, Math.round((1 + Math.floor(rng() * 2)) * lakeScale)));
  const centers: Point[] = [];
  const minSize = Math.min(cols, rows);

  for (let lake = 0; lake < count; lake++) {
    let center: Point | null = null;
    for (let attempt = 0; attempt < 24; attempt++) {
      const x = cols * (0.15 + rng() * 0.70);
      const y = rows * (0.15 + rng() * 0.70);
      const ix = Math.min(cols - 1, Math.floor(x));
      const iy = Math.min(rows - 1, Math.floor(y));
      const tooClose = centers.some(p => Math.hypot(p.x - x, p.y - y) < minSize * 0.18);
      if (!tooClose && mountainStrength[iy * cols + ix] < 190) { center = { x, y }; break; }
    }
    if (!center) continue;

    centers.push(center);
    const radiusX = minSize * (0.010 + rng() * 0.008);
    const radiusY = radiusX * (0.62 + rng() * 0.76);
    const minCol = Math.max(1, Math.floor(center.x - radiusX * 1.2));
    const maxCol = Math.min(cols - 2, Math.ceil(center.x + radiusX * 1.2));
    const minRow = Math.max(1, Math.floor(center.y - radiusY * 1.2));
    const maxRow = Math.min(rows - 2, Math.ceil(center.y + radiusY * 1.2));

    for (let row = minRow; row <= maxRow; row++) {
      for (let col = minCol; col <= maxCol; col++) {
        const nx = (col - center.x) / radiusX;
        const ny = (row - center.y) / radiusY;
        const distance = Math.sqrt(nx * nx + ny * ny);
        if (distance >= 1.04) continue;
        const edgeNoise = fbmNoise(col * 0.035, row * 0.035, seed + lake * 1013, 2);
        const irregularEdge = 0.94 + (edgeNoise - 0.5) * 0.18;
        if (distance >= irregularEdge) continue;
        const i = row * cols + col;
        heights[i] = Math.min(heights[i], 9 + 10 * distance);
        lakeMask[i] = 1;
      }
    }
  }

  return { lakeMask, count: centers.length };
}

function buildClimate(
  heights: Float32Array,
  cols: number,
  rows: number,
  seed: number,
  preset: WorldTerrainPreset,
): { temperature: Float32Array; moisture: Uint8Array } {
  const temperature = new Float32Array(heights.length);
  const moisture = new Uint8Array(heights.length);
  const rng = mulberry32(seed ^ 0x57494e44);
  const shaping = PRESET_SHAPING[preset];
  const windAlongX = rng() < 0.5;
  const windForward = rng() < 0.5 ? 1 : -1;
  const scanCount = windAlongX ? rows : cols;
  const scanLength = windAlongX ? cols : rows;

  for (let line = 0; line < scanCount; line++) {
    let rainShadow = 0;
    for (let step = 0; step < scanLength; step++) {
      const axis = windForward > 0 ? step : scanLength - 1 - step;
      const col = windAlongX ? axis : line;
      const row = windAlongX ? line : axis;
      const i = row * cols + col;
      const lat = row / Math.max(1, rows - 1);
      const elevation = heights[i];
      const climateNoise = fbmNoise(col / cols * 5.2 + 4.1, row / rows * 5.2 + 8.7, seed ^ 0x434c494d, 3);
      const baseMoisture = 0.35 + climateNoise * 0.90;
      const tempNoise = (climateNoise - 0.5) * 0.12;
      temperature[i] = clamp(0.18 + lat * 0.74 - ((elevation - 20) / 80) * 0.38 + tempNoise + shaping.temperature, 0, 1);
      const localMoisture = clamp((baseMoisture - rainShadow) * shaping.moisture, 0.025, 0.98);
      moisture[i] = Math.round(localMoisture * 255);

      rainShadow = Math.max(0, rainShadow * 0.985 - 0.0025);
      if (elevation >= 68) {
        rainShadow = Math.min(0.56, rainShadow + ((elevation - 68) / 32) * 0.15);
      }
    }
  }

  return { temperature, moisture };
}

type FloodResult = { order: Int32Array; parent: Int32Array; filled: Uint8Array };

/** Priority Flood using 101 elevation buckets; the parent tree provides D8 flow direction. */
function priorityFlood(heights: Uint8Array, lakeMask: Uint8Array, cols: number, rows: number): FloodResult {
  const n = heights.length;
  const visited = new Uint8Array(n);
  const parent = new Int32Array(n).fill(-1);
  const filled = new Uint8Array(n);
  const next = new Int32Array(n);
  const heads = new Int32Array(101).fill(-1);
  const tails = new Int32Array(101).fill(-1);
  const order = new Int32Array(n);
  let orderLength = 0;
  let currentLevel = 0;

  const enqueue = (index: number, level: number) => {
    const priority = Math.max(0, Math.min(100, level));
    next[index] = -1;
    if (heads[priority] < 0) heads[priority] = index;
    else next[tails[priority]] = index;
    tails[priority] = index;
  };
  const seedOutlet = (index: number) => {
    if (visited[index]) return;
    visited[index] = 1;
    filled[index] = heights[index];
    enqueue(index, heights[index]);
  };

  for (let col = 0; col < cols; col++) {
    seedOutlet(col);
    seedOutlet((rows - 1) * cols + col);
  }
  for (let row = 0; row < rows; row++) {
    seedOutlet(row * cols);
    seedOutlet(row * cols + cols - 1);
  }
  for (let i = 0; i < n; i++) if (lakeMask[i]) seedOutlet(i);

  while (orderLength < n) {
    while (currentLevel <= 100 && heads[currentLevel] < 0) currentLevel++;
    if (currentLevel > 100) break;
    const i = heads[currentLevel];
    heads[currentLevel] = next[i];
    if (heads[currentLevel] < 0) tails[currentLevel] = -1;
    order[orderLength++] = i;

    const row = Math.floor(i / cols), col = i - row * cols;
    for (let dr = -1; dr <= 1; dr++) {
      const nr = row + dr;
      if (nr < 0 || nr >= rows) continue;
      for (let dc = -1; dc <= 1; dc++) {
        if (!dr && !dc) continue;
        const nc = col + dc;
        if (nc < 0 || nc >= cols) continue;
        const ni = nr * cols + nc;
        if (visited[ni]) continue;
        visited[ni] = 1;
        parent[ni] = i;
        const priority = Math.max(heights[ni], filled[i]);
        filled[ni] = priority;
        enqueue(ni, priority);
      }
    }
  }

  return { order: order.subarray(0, orderLength), parent, filled };
}

function flowThreshold(flow: Float32Array, lakeMask: Uint8Array): number {
  let max = 0, landCount = 0;
  for (let i = 0; i < flow.length; i++) {
    if (lakeMask[i]) continue;
    landCount++;
    if (flow[i] > max) max = flow[i];
  }
  if (max <= 0 || landCount === 0) return Infinity;

  const bins = new Uint32Array(512);
  const logMax = Math.log1p(max);
  for (let i = 0; i < flow.length; i++) {
    if (lakeMask[i]) continue;
    const bin = Math.min(511, Math.floor((Math.log1p(flow[i]) / logMax) * 511));
    bins[bin]++;
  }
  const keepTop = Math.max(64, Math.ceil(landCount * 0.0015));
  const targetRank = Math.max(0, landCount - keepTop);
  let cumulative = 0, thresholdBin = 0;
  for (; thresholdBin < bins.length - 1; thresholdBin++) {
    cumulative += bins[thresholdBin];
    if (cumulative > targetRank) break;
  }
  return Math.max(2.5, Math.expm1((thresholdBin / 511) * logMax));
}

function buildRiverNetwork(
  heights: Uint8Array,
  moisture: Uint8Array,
  lakeMask: Uint8Array,
  cols: number,
  rows: number,
): Uint8Array {
  const { order, parent } = priorityFlood(heights, lakeMask, cols, rows);
  const accumulation = new Float32Array(heights.length);
  for (let i = 0; i < accumulation.length; i++) {
    if (!lakeMask[i]) accumulation[i] = 0.25 + (moisture[i] / 255) * 1.1;
  }
  for (let pos = order.length - 1; pos >= 0; pos--) {
    const i = order[pos];
    const downstream = parent[i];
    if (downstream >= 0) accumulation[downstream] += accumulation[i];
  }

  const threshold = flowThreshold(accumulation, lakeMask);
  if (!Number.isFinite(threshold)) return new Uint8Array(heights.length);
  let maxFlow = 0;
  for (let i = 0; i < accumulation.length; i++) if (accumulation[i] > maxFlow) maxFlow = accumulation[i];
  const rivers = new Uint8Array(heights.length);
  for (let i = 0; i < rivers.length; i++) {
    if (lakeMask[i] || accumulation[i] < threshold) continue;
    const ratio = Math.log1p(accumulation[i]) / Math.log1p(maxFlow);
    rivers[i] = Math.round(48 + Math.sqrt(clamp(ratio, 0, 1)) * 207);
  }

  // Keep tributaries visible when downsampling to 512px tiles. Main channels
  // widen one additional cell according to accumulated flow.
  const widened = rivers.slice();
  for (let row = 0; row < rows; row++) {
    for (let col = 0; col < cols; col++) {
      const i = row * cols + col;
      const strength = rivers[i];
      if (!strength) continue;
      const radius = accumulation[i] >= threshold * 5 ? 2 : 1;
      for (let dr = -radius; dr <= radius; dr++) {
        for (let dc = -radius; dc <= radius; dc++) {
          if (Math.abs(dr) + Math.abs(dc) > radius) continue;
          const nr = row + dr, nc = col + dc;
          if (nr < 0 || nc < 0 || nr >= rows || nc >= cols) continue;
          const ni = nr * cols + nc;
          if (!lakeMask[ni]) widened[ni] = Math.max(widened[ni], Math.round(strength * (radius === 2 ? 0.68 : 0.78)));
        }
      }
    }
  }
  return widened;
}

function classifyBiomes(
  heights: Float32Array,
  temperature: Float32Array,
  moisture: Uint8Array,
  lakeMask: Uint8Array,
  mountainStrength: Uint8Array,
): TerrainKind[] {
  const cells: TerrainKind[] = new Array(heights.length);
  for (let i = 0; i < cells.length; i++) {
    if (lakeMask[i]) { cells[i] = "WATER"; continue; }
    const h = heights[i];
    const t = temperature[i];
    const m = moisture[i] / 255;
    const ridge = mountainStrength[i] / 255;

    if (h >= 84 || (h >= 75 && ridge >= 0.72)) {
      cells[i] = "MOUNTAIN";
    } else if (h >= 63 || (h >= 57 && ridge >= 0.35)) {
      cells[i] = "HILLS";
    } else if (h < 38 && m > 0.79 && t > 0.44) {
      cells[i] = "SWAMP";
    } else if (t < 0.20) {
      cells[i] = m > 0.55 ? "TAIGA" : "TUNDRA";
    } else if (t < 0.38 && m > 0.48) {
      cells[i] = "TAIGA";
    } else if (t > 0.73 && m > 0.68) {
      cells[i] = "JUNGLE";
    } else if (t > 0.60 && m > 0.33 && m < 0.52) {
      cells[i] = "SAVANNA";
    } else if (t > 0.65 && m < 0.33) {
      cells[i] = "DESERT";
    } else if (m > 0.48) {
      cells[i] = "FOREST";
    } else {
      cells[i] = "PLAINS";
    }
  }

  // COAST means a land shore beside an actual lake. Rivers stay in riverFlow.
  return cells;
}

function markLakeCoasts(cells: TerrainKind[], lakeMask: Uint8Array, cols: number, rows: number) {
  const next = cells.slice();
  for (let row = 0; row < rows; row++) {
    for (let col = 0; col < cols; col++) {
      const i = row * cols + col;
      if (lakeMask[i] || cells[i] === "MOUNTAIN") continue;
      let nearLake = false;
      for (let dr = -1; dr <= 1 && !nearLake; dr++) {
        for (let dc = -1; dc <= 1; dc++) {
          const nr = row + dr, nc = col + dc;
          if (nr >= 0 && nc >= 0 && nr < rows && nc < cols && lakeMask[nr * cols + nc]) {
            nearLake = true;
            break;
          }
        }
      }
      if (nearLake) next[i] = "COAST";
    }
  }
  return next;
}

/**
 * WorldMap V3: Voronoi base relief, 2–10 explicit mountain chains,
 * zero forced ocean, 0–3 optional basins, Priority Flood/D8 drainage,
 * rainfall-aware rivers, and climate with directional rain shadows.
 */
export function generateTerrainDataV3(seed: number, cols: number, rows: number, preset: WorldTerrainPreset = "CLASSIC"): TerrainV3Data {
  const n = cols * rows;
  const shaping = PRESET_SHAPING[preset];
  const targetCells = Math.max(2_000, Math.min(30_000, Math.round(n / 18)));
  const cellHeightmap = generateCellHeightmap(seed, cols, rows, targetCells);
  const ranges = createMountainRanges(seed, cols, rows, preset);
  const graph = cellHeightmap.graph;
  const siteElevation = new Float32Array(graph.count);
  const siteRangeStrength = new Float32Array(graph.count);

  for (let site = 0; site < graph.count; site++) {
    const x = graph.px[site], y = graph.py[site];
    let strongest = 0;
    let foothillStrength = 0;
    for (const range of ranges) {
      let distanceSq = Infinity;
      for (let point = 0; point < range.points.length - 1; point++) {
        distanceSq = Math.min(distanceSq, distanceToSegmentSquared(x, y, range.points[point], range.points[point + 1]));
      }
      const widthSq = range.halfWidth * range.halfWidth;
      strongest = Math.max(strongest, Math.exp(-distanceSq / (widthSq * 0.95)));
      foothillStrength = Math.max(foothillStrength, Math.exp(-distanceSq / (widthSq * 7)));
    }
    const normalizedBase = clamp((cellHeightmap.height[site] - 20) / 80, 0, 1);
    const ridgeNoise = 1 - Math.abs(2 * fbmNoise(x * 0.035, y * 0.035, seed + site % 97, 3) - 1);
    siteElevation[site] = clamp(
      26 + normalizedBase * 16 + foothillStrength * 16 + strongest * (37 + ridgeNoise * 18) + shaping.elevation,
      22,
      100,
    );
    siteRangeStrength[site] = Math.max(strongest, foothillStrength * 0.55);
  }

  const owners = buildSiteOfPixel(graph, { seed: (seed * 7919 + 29) | 0, warpAmp: 4, warpScale: 0.035 });
  const rawHeights = new Float32Array(n);
  const mountainStrength = new Uint8Array(n);
  for (let i = 0; i < n; i++) {
    const owner = owners[i];
    const col = i % cols;
    const row = Math.floor(i / cols);
    const localRelief = (fbmNoise(col * 0.024, row * 0.024, seed ^ 0x52454c49, 3) - 0.5) * 5.5;
    rawHeights[i] = siteElevation[owner] + localRelief;
    mountainStrength[i] = Math.round(siteRangeStrength[owner] * 255);
  }
  const heights = smoothElevation(rawHeights, cols, rows);
  const { lakeMask, count: lakeCount } = carveOptionalLakes(heights, mountainStrength, cols, rows, seed, preset);
  const heightBytes = new Uint8Array(n);
  for (let i = 0; i < n; i++) heightBytes[i] = Math.round(clamp(heights[i], 0, 100));

  const { temperature, moisture } = buildClimate(heights, cols, rows, seed, preset);
  const riverFlow = buildRiverNetwork(heightBytes, moisture, lakeMask, cols, rows);
  const cells = markLakeCoasts(classifyBiomes(heights, temperature, moisture, lakeMask, mountainStrength), lakeMask, cols, rows);

  return { cells, heights: heightBytes, riverFlow, lakeMask, moisture, mountainStrength, mountainRanges: ranges.length, lakes: lakeCount };
}
