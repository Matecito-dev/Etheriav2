import { ensureWorldTerrain, type TerrainCache } from "./worldTerrainRuntime.js";

export type WorldRoutePoint = { x: number; y: number };
export type WorldMovementTerrainProfile = {
  path: WorldRoutePoint[];
  /** Multiplier applied to unit speed. Lower values mean slower terrain. */
  speedMultiplier: number;
  /** Combined detour, biome and slope cost applied to base travel time. */
  travelTimeMultiplier: number;
  terrainVersion: string;
};

const TERRAIN_KINDS = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"] as const;
type TerrainKind = typeof TERRAIN_KINDS[number];
const TERRAIN_TIME_COST: Record<TerrainKind, number> = {
  PLAINS: 1,
  FOREST: 1.06,
  MOUNTAIN: 1.28,
  WATER: 1.45,
  ROAD: 0.92,
  COAST: 1.02,
  DESERT: 1.08,
  SWAMP: 1.18,
  TUNDRA: 1.1,
  // Hills pay only for sampled elevation grade, avoiding a second biome penalty.
  HILLS: 1,
  JUNGLE: 1.12,
  SAVANNA: 1.02,
  TAIGA: 1.08,
};
const HEIGHT_SCALE = 12;
const NAV_CELL_TARGET = 300;
const NAV_DIM_MIN = 64;
const NAV_DIM_MAX = 320;
const navGridCache = new WeakMap<TerrainCache, ReturnType<typeof createNavGrid>>();
const pathCache = new WeakMap<TerrainCache, Map<string, WorldRoutePoint[]>>();
const PATH_CACHE_MAX_PER_TERRAIN = 2048;

function clamp(value: number, min: number, max: number) { return Math.max(min, Math.min(max, value)); }

export function worldTerrainKindAt(terrain: TerrainCache, x: number, y: number): TerrainKind {
  const col = clamp(Math.floor(((x + terrain.width / 2) / terrain.width) * terrain.cols), 0, terrain.cols - 1);
  const row = clamp(Math.floor(((y + terrain.height / 2) / terrain.height) * terrain.rows), 0, terrain.rows - 1);
  return TERRAIN_KINDS[terrain.cellsCode[row * terrain.cols + col]] ?? "PLAINS";
}

function heightAt(terrain: TerrainCache, x: number, y: number) {
  const col = clamp(((x / terrain.width) + 0.5) * (terrain.cols - 1), 0, terrain.cols - 1);
  const row = clamp(((y / terrain.height) + 0.5) * (terrain.rows - 1), 0, terrain.rows - 1);
  const c0 = Math.floor(col), r0 = Math.floor(row), c1 = Math.min(terrain.cols - 1, c0 + 1), r1 = Math.min(terrain.rows - 1, r0 + 1);
  const tx = col - c0, ty = row - r0;
  const a = terrain.heights[r0 * terrain.cols + c0] ?? 0;
  const b = terrain.heights[r0 * terrain.cols + c1] ?? a;
  const c = terrain.heights[r1 * terrain.cols + c0] ?? a;
  const d = terrain.heights[r1 * terrain.cols + c1] ?? a;
  return ((a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty) * HEIGHT_SCALE;
}

function isBlocked(terrain: TerrainCache, x: number, y: number) {
  const kind = worldTerrainKindAt(terrain, x, y);
  return kind === "WATER" || kind === "MOUNTAIN";
}

function createNavGrid(terrain: TerrainCache) {
  const cols = clamp(Math.ceil(terrain.width / NAV_CELL_TARGET), NAV_DIM_MIN, NAV_DIM_MAX);
  const rows = clamp(Math.ceil(terrain.height / NAV_CELL_TARGET), NAV_DIM_MIN, NAV_DIM_MAX);
  const cellW = terrain.width / cols, cellH = terrain.height / rows;
  const blocked = new Uint8Array(cols * rows);
  for (let row = 0; row < rows; row++) for (let col = 0; col < cols; col++) {
    let blockedSamples = 0;
    for (const oy of [0.2, 0.5, 0.8]) for (const ox of [0.2, 0.5, 0.8]) {
      const x = -terrain.width / 2 + (col + ox) * cellW;
      const y = -terrain.height / 2 + (row + oy) * cellH;
      if (isBlocked(terrain, x, y)) blockedSamples++;
    }
    if (blockedSamples / 9 >= 0.4) blocked[row * cols + col] = 1;
  }
  return { cols, rows, cellW, cellH, blocked };
}

function getNavGrid(terrain: TerrainCache) {
  let grid = navGridCache.get(terrain);
  if (!grid) { grid = createNavGrid(terrain); navGridCache.set(terrain, grid); }
  return grid;
}

function findOpen(grid: ReturnType<typeof createNavGrid>, col: number, row: number) {
  if (col >= 0 && row >= 0 && col < grid.cols && row < grid.rows && !grid.blocked[row * grid.cols + col]) return { col, row };
  for (let radius = 1; radius <= 8; radius++) for (let y = row - radius; y <= row + radius; y++) for (let x = col - radius; x <= col + radius; x++) {
    if (Math.abs(x - col) !== radius && Math.abs(y - row) !== radius) continue;
    if (x >= 0 && y >= 0 && x < grid.cols && y < grid.rows && !grid.blocked[y * grid.cols + x]) return { col: x, row: y };
  }
  return null;
}

function computePath(terrain: TerrainCache, from: WorldRoutePoint, to: WorldRoutePoint): WorldRoutePoint[] {
  const grid = getNavGrid(terrain);
  const toCell = (p: WorldRoutePoint) => ({ col: clamp(Math.floor((p.x + terrain.width / 2) / grid.cellW), 0, grid.cols - 1), row: clamp(Math.floor((p.y + terrain.height / 2) / grid.cellH), 0, grid.rows - 1) });
  const startCell = toCell(from);
  const start = findOpen(grid, startCell.col, startCell.row);
  const endCell = toCell(to);
  const end = findOpen(grid, endCell.col, endCell.row);
  if (!start || !end) return [from, to];
  const { cols, rows, cellW, cellH, blocked } = grid;
  const total = cols * rows, startId = start.row * cols + start.col, endId = end.row * cols + end.col;
  const costs = new Float64Array(total).fill(Infinity), previous = new Int32Array(total).fill(-1), closed = new Uint8Array(total);
  const open: Array<{ id: number; f: number }> = [];
  // ROAD has the lowest terrain factor (0.92) and downhill grades can reach
  // 0.92 as well, so this remains an admissible lower bound for A*.
  const heuristic = (col: number, row: number) => Math.hypot((end.col - col) * cellW, (end.row - row) * cellH) * 0.8464;
  const push = (id: number, f: number) => { open.push({ id, f }); let i = open.length - 1; while (i) { const p = (i - 1) >> 1; if (open[p].f <= f) break; open[i] = open[p]; i = p; } open[i] = { id, f }; };
  const pop = () => { const first = open[0]; const last = open.pop()!; if (open.length) { let i = 0; while (true) { const l = i * 2 + 1, r = l + 1; if (l >= open.length) break; const c = r < open.length && open[r].f < open[l].f ? r : l; if (open[c].f >= last.f) break; open[i] = open[c]; i = c; } open[i] = last; } return first; };
  costs[startId] = 0; push(startId, heuristic(start.col, start.row));
  const neighbors = [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, -1], [-1, 1], [1, 1]] as const;
  let visited = 0;
  while (open.length && visited++ < total) {
    const current = pop().id;
    if (closed[current]) continue;
    closed[current] = 1;
    if (current === endId) break;
    const col = current % cols, row = Math.floor(current / cols);
    for (const [dx, dy] of neighbors) {
      const nx = col + dx, ny = row + dy;
      if (nx < 0 || ny < 0 || nx >= cols || ny >= rows) continue;
      const next = ny * cols + nx;
      if (blocked[next] || closed[next]) continue;
      if (dx && dy && (blocked[row * cols + nx] || blocked[ny * cols + col])) continue;
      const fromX = -terrain.width / 2 + (col + 0.5) * cellW;
      const fromY = -terrain.height / 2 + (row + 0.5) * cellH;
      const toX = -terrain.width / 2 + (nx + 0.5) * cellW;
      const toY = -terrain.height / 2 + (ny + 0.5) * cellH;
      const segmentLength = Math.hypot(dx * cellW, dy * cellH);
      const slope = (heightAt(terrain, toX, toY) - heightAt(terrain, fromX, fromY)) / Math.max(1, segmentLength);
      const slopeCost = slope > 0 ? Math.min(1.3, 1 + slope * 2) : Math.max(0.92, 1 + slope * 0.5);
      const kind = worldTerrainKindAt(terrain, toX, toY);
      const nextCost = costs[current] + segmentLength * TERRAIN_TIME_COST[kind] * slopeCost;
      if (nextCost >= costs[next]) continue;
      costs[next] = nextCost; previous[next] = current; push(next, nextCost + heuristic(nx, ny));
    }
  }
  if (startId !== endId && previous[endId] === -1) return [from, to];
  const cells: number[] = []; let cursor = endId;
  while (cursor !== -1) { cells.push(cursor); if (cursor === startId) break; cursor = previous[cursor]; }
  cells.reverse();
  const route: WorldRoutePoint[] = [from];
  for (let i = 1; i < cells.length - 1; i++) {
    const col = cells[i] % cols, row = Math.floor(cells[i] / cols);
    const previousId = cells[i - 1], nextId = cells[i + 1];
    const directionA = `${Math.sign(col - previousId % cols)},${Math.sign(row - Math.floor(previousId / cols))}`;
    const directionB = `${Math.sign(nextId % cols - col)},${Math.sign(Math.floor(nextId / cols) - row)}`;
    if (directionA !== directionB) route.push({ x: Math.round(-terrain.width / 2 + (col + 0.5) * cellW), y: Math.round(-terrain.height / 2 + (row + 0.5) * cellH) });
  }
  route.push(to);
  return route;
}

export function getWorldTerrainPath(terrain: TerrainCache, from: WorldRoutePoint, to: WorldRoutePoint): WorldRoutePoint[] {
  let paths = pathCache.get(terrain);
  if (!paths) {
    paths = new Map();
    pathCache.set(terrain, paths);
  }
  const key = `${from.x},${from.y}:${to.x},${to.y}`;
  const cached = paths.get(key);
  if (cached) {
    paths.delete(key);
    paths.set(key, cached);
    return cached;
  }
  const route = computePath(terrain, from, to);
  paths.set(key, route);
  while (paths.size > PATH_CACHE_MAX_PER_TERRAIN) paths.delete(paths.keys().next().value!);
  return route;
}

function terrainTimeMultiplier(terrain: TerrainCache, path: WorldRoutePoint[]) {
  let distanceSum = 0, costSum = 0;
  for (let i = 1; i < path.length; i++) {
    const a = path[i - 1], b = path[i];
    const length = Math.hypot(b.x - a.x, b.y - a.y);
    if (length <= 0) continue;
    const steps = Math.max(1, Math.ceil(length / Math.max(80, Math.min(260, Math.min(terrain.width / terrain.cols, terrain.height / terrain.rows) * 0.65))));
    let previousHeight = heightAt(terrain, a.x, a.y);
    for (let step = 1; step <= steps; step++) {
      const t = step / steps, x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t;
      const segmentLength = length / steps;
      const nextHeight = heightAt(terrain, x, y);
      const grade = (nextHeight - previousHeight) / Math.max(1, segmentLength);
      const slope = grade > 0 ? Math.min(1.3, 1 + grade * 2) : Math.max(0.92, 1 + grade * 0.5);
      const kind = worldTerrainKindAt(terrain, x, y);
      costSum += segmentLength * TERRAIN_TIME_COST[kind] * slope;
      distanceSum += segmentLength;
      previousHeight = nextHeight;
    }
  }
  const straight = Math.max(1, Math.hypot(path.at(-1)!.x - path[0].x, path.at(-1)!.y - path[0].y));
  const terrainCost = distanceSum ? costSum / distanceSum : 1;
  return clamp((distanceSum / straight) * terrainCost, 0.65, 4.5);
}

export async function calculateWorldMovementTerrainProfile(worldId: string | undefined, from: WorldRoutePoint, to: WorldRoutePoint): Promise<WorldMovementTerrainProfile> {
  const terrain = await ensureWorldTerrain(worldId);
  const path = getWorldTerrainPath(terrain, from, to);
  const travelTimeMultiplier = terrainTimeMultiplier(terrain, path);
  return {
    path,
    speedMultiplier: clamp(1 / travelTimeMultiplier, 0.15, 1.4),
    travelTimeMultiplier,
    terrainVersion: terrain.version,
  };
}

export async function isWorldTerrainRouteReachable(worldId: string | undefined, from: WorldRoutePoint, to: WorldRoutePoint) {
  const terrain = await ensureWorldTerrain(worldId);
  const grid = getNavGrid(terrain);
  const path = getWorldTerrainPath(terrain, from, to);
  for (let i = 1; i < path.length; i++) {
    const a = path[i - 1], b = path[i];
    const steps = Math.max(1, Math.ceil(Math.hypot((b.x - a.x) / grid.cellW, (b.y - a.y) / grid.cellH) * 2));
    for (let step = 0; step <= steps; step++) {
      const t = step / steps;
      const x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t;
      const col = clamp(Math.floor((x + terrain.width / 2) / grid.cellW), 0, grid.cols - 1);
      const row = clamp(Math.floor((y + terrain.height / 2) / grid.cellH), 0, grid.rows - 1);
      if (grid.blocked[row * grid.cols + col]) return false;
    }
  }
  return true;
}

export function isWorldTerrainBuildable(terrain: TerrainCache, x: number, y: number) {
  const kind = worldTerrainKindAt(terrain, x, y);
  return kind !== "WATER" && kind !== "MOUNTAIN";
}
