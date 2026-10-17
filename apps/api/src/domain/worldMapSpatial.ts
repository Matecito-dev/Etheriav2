import type { WorldConfigDoc } from "./worldConfigData.js";

export const WORLD_MAP_CHUNK_CELLS = 64;

export type WorldMapViewport = { minX: number; minY: number; maxX: number; maxY: number; zoom: number };

export function worldPositionToCell(x: number, y: number, config: WorldConfigDoc) {
  const { width, height, terrainCols, terrainRows } = config.map;
  const col = Math.max(0, Math.min(terrainCols - 1, Math.floor(((x + width / 2) / width) * (terrainCols - 1))));
  const row = Math.max(0, Math.min(terrainRows - 1, Math.floor(((y + height / 2) / height) * (terrainRows - 1))));
  return { col, row, sectorX: Math.floor(col / WORLD_MAP_CHUNK_CELLS), sectorY: Math.floor(row / WORLD_MAP_CHUNK_CELLS) };
}

export function validateWorldMapViewport(input: Record<string, unknown>, config: WorldConfigDoc): WorldMapViewport | null {
  const values = [input.minX, input.minY, input.maxX, input.maxY, input.zoom].map(Number);
  if (values.some((value) => !Number.isFinite(value))) return null;
  const [minX, minY, maxX, maxY, zoom] = values;
  if (minX >= maxX || minY >= maxY || zoom < 0 || zoom > 4) return null;
  const { width, height } = config.map;
  const clipped = {
    minX: Math.max(minX, -width / 2), minY: Math.max(minY, -height / 2),
    maxX: Math.min(maxX, width / 2), maxY: Math.min(maxY, height / 2), zoom,
  };
  if (clipped.minX >= clipped.maxX || clipped.minY >= clipped.maxY) return null;
  return clipped;
}

export function viewportSectorRange(viewport: WorldMapViewport, config: WorldConfigDoc) {
  const topLeft = worldPositionToCell(viewport.minX, viewport.minY, config);
  const bottomRight = worldPositionToCell(viewport.maxX, viewport.maxY, config);
  return { minX: topLeft.sectorX, minY: topLeft.sectorY, maxX: bottomRight.sectorX, maxY: bottomRight.sectorY };
}

export function pointInViewport(x: number, y: number, viewport: WorldMapViewport, padding = 0): boolean {
  return x >= viewport.minX - padding && x <= viewport.maxX + padding && y >= viewport.minY - padding && y <= viewport.maxY + padding;
}

export function pathIntersectsViewport(path: unknown, viewport: WorldMapViewport): boolean {
  if (!Array.isArray(path)) return false;
  let previous: { x: number; y: number } | null = null;
  for (const point of path) {
    if (!point || typeof point !== "object") continue;
    const x = Number((point as any).x), y = Number((point as any).y);
    if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
    if (pointInViewport(x, y, viewport)) return true;
    if (previous && segmentIntersectsRect(previous.x, previous.y, x, y, viewport)) return true;
    previous = { x, y };
  }
  return false;
}

function segmentIntersectsRect(x0: number, y0: number, x1: number, y1: number, r: WorldMapViewport) {
  // Liang-Barsky segment/rectangle test; catches a route that crosses the AOI
  // even when both endpoints are outside it.
  const dx = x1 - x0, dy = y1 - y0;
  let t0 = 0, t1 = 1;
  for (const [p, q] of [[-dx, x0 - r.minX], [dx, r.maxX - x0], [-dy, y0 - r.minY], [dy, r.maxY - y0]]) {
    if (p === 0) { if (q < 0) return false; continue; }
    const t = q / p;
    if (p < 0) t0 = Math.max(t0, t); else t1 = Math.min(t1, t);
    if (t0 > t1) return false;
  }
  return true;
}
