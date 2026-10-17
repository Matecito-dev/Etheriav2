type TerrainKind = "PLAINS" | "FOREST" | "MOUNTAIN" | "WATER" | "ROAD" | "COAST" | "DESERT" | "SWAMP" | "TUNDRA" | "HILLS" | "JUNGLE" | "SAVANNA" | "TAIGA";
type WorkerMessage =
  | { type: "init"; buffer: ArrayBuffer }
  | { type: "chunk"; cx: number; cy: number; step: number; requestId: number };

const scope = globalThis as unknown as {
  onmessage: ((event: MessageEvent<WorkerMessage>) => void) | null;
  postMessage(message: unknown, transfer?: Transferable[]): void;
};
const KINDS: TerrainKind[] = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"];
const CHUNK_CELLS = 64;
const HEIGHT_SCALE = 12;
const COLORS: Record<TerrainKind, [number, number, number]> = {
  PLAINS: [0.32, 0.47, 0.22], FOREST: [0.16, 0.34, 0.18], MOUNTAIN: [0.42, 0.43, 0.40],
  WATER: [0.22, 0.42, 0.43], ROAD: [0.48, 0.36, 0.20], COAST: [0.50, 0.52, 0.33],
  DESERT: [0.65, 0.52, 0.29], SWAMP: [0.28, 0.34, 0.20], TUNDRA: [0.56, 0.60, 0.55],
  HILLS: [0.42, 0.45, 0.24], JUNGLE: [0.10, 0.27, 0.13], SAVANNA: [0.56, 0.52, 0.25], TAIGA: [0.18, 0.31, 0.25],
};

let cells = new Uint8Array();
let heights = new Uint8Array();
let riverFlow = new Uint8Array();
let lakeMask = new Uint8Array();
let moisture = new Uint8Array();
let cols = 0, rows = 0, worldWidth = 0, worldHeight = 0, worldSeed = 0;

function clamp(value: number, min: number, max: number) { return Math.max(min, Math.min(max, value)); }
function elevationAt(col: number, row: number) {
  return (heights[clamp(row, 0, rows - 1) * cols + clamp(col, 0, cols - 1)] ?? 0) * HEIGHT_SCALE;
}
function worldX(col: number) { return (col / Math.max(1, cols - 1) - 0.5) * worldWidth; }
function worldZ(row: number) { return (row / Math.max(1, rows - 1) - 0.5) * worldHeight; }

function colorAt(col: number, row: number): [number, number, number] {
  const index = row * cols + col;
  const kind = KINDS[cells[index] ?? 0] ?? "PLAINS";
  const base = COLORS[kind];
  const h = heights[index] ?? 0;
  const wet = (moisture[index] ?? 100) / 255;
  const hash = Math.imul((index + 1) ^ worldSeed, 0x45d9f3b) >>> 0;
  const variation = 0.92 + ((hash & 255) / 255) * 0.14;
  let r = base[0] * variation;
  let g = base[1] * variation;
  let b = base[2] * variation;
  if (kind === "MOUNTAIN" && h >= 83) { r = 0.72; g = 0.73; b = 0.69; }
  else if (kind === "MOUNTAIN" && h > 68) { r *= 1.13; g *= 1.13; b *= 1.13; }
  if (kind === "FOREST" || kind === "JUNGLE" || kind === "SWAMP") g *= 0.90 + wet * 0.16;
  if (kind === "WATER") { r = 0.10; g = 0.31; b = 0.37; }
  return [clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1)];
}

function buildChunk(cx: number, cy: number, step: number) {
  const startCol = cx * CHUNK_CELLS;
  const startRow = cy * CHUNK_CELLS;
  const endCol = Math.min(cols - 1, startCol + CHUNK_CELLS);
  const endRow = Math.min(rows - 1, startRow + CHUNK_CELLS);
  if (startCol >= cols - 1 || startRow >= rows - 1) return null;
  const sampleAxis = (start: number, end: number) => {
    const values: number[] = [];
    for (let value = start; value < end; value += step) values.push(value);
    if (values[values.length - 1] !== end) values.push(end);
    return values;
  };
  const xs = sampleAxis(startCol, endCol), zs = sampleAxis(startRow, endRow);
  const vertexCount = xs.length * zs.length;
  const positions = new Float32Array(vertexCount * 3);
  const normals = new Float32Array(vertexCount * 3);
  const colors = new Float32Array(vertexCount * 3);
  const uvs = new Float32Array(vertexCount * 2);
  let vertex = 0;
  for (let zi = 0; zi < zs.length; zi++) {
    for (let xi = 0; xi < xs.length; xi++) {
      const col = xs[xi], row = zs[zi];
      const positionOffset = vertex * 3;
      positions[positionOffset] = worldX(col);
      positions[positionOffset + 1] = elevationAt(col, row);
      positions[positionOffset + 2] = worldZ(row);
      const dx = (elevationAt(col + 1, row) - elevationAt(col - 1, row)) / Math.max(1, worldWidth / cols * 2);
      const dz = (elevationAt(col, row + 1) - elevationAt(col, row - 1)) / Math.max(1, worldHeight / rows * 2);
      const nx = -dx, ny = 1, nz = -dz;
      const normalLength = Math.hypot(nx, ny, nz) || 1;
      normals[positionOffset] = nx / normalLength;
      normals[positionOffset + 1] = ny / normalLength;
      normals[positionOffset + 2] = nz / normalLength;
      const color = colorAt(col, row);
      colors[positionOffset] = color[0]; colors[positionOffset + 1] = color[1]; colors[positionOffset + 2] = color[2];
      uvs[vertex * 2] = col / cols; uvs[vertex * 2 + 1] = row / rows;
      vertex++;
    }
  }
  const indices = new Uint32Array((xs.length - 1) * (zs.length - 1) * 6);
  let indexOffset = 0;
  for (let row = 0; row < zs.length - 1; row++) {
    for (let col = 0; col < xs.length - 1; col++) {
      const a = row * xs.length + col, b = a + 1, c = a + xs.length, d = c + 1;
      // Up-facing winding for the X/Z map plane.
      indices[indexOffset++] = a; indices[indexOffset++] = c; indices[indexOffset++] = b;
      indices[indexOffset++] = b; indices[indexOffset++] = c; indices[indexOffset++] = d;
    }
  }

  const water: number[] = [];
  const cellW = worldWidth / cols, cellH = worldHeight / rows;
  for (let row = startRow; row < endRow; row += Math.max(1, step)) {
    for (let col = startCol; col < endCol; col += Math.max(1, step)) {
      const sampleRow = Math.min(rows - 1, row + Math.floor(step / 2));
      const sampleCol = Math.min(cols - 1, col + Math.floor(step / 2));
      const cellIndex = sampleRow * cols + sampleCol;
      const lake = lakeMask[cellIndex] === 1;
      const flow = riverFlow[cellIndex] ?? 0;
      if (!lake && flow < 72) continue;
      const h = elevationAt(sampleCol, sampleRow);
      const gx = elevationAt(sampleCol + 1, sampleRow) - elevationAt(sampleCol - 1, sampleRow);
      const gz = elevationAt(sampleCol, sampleRow + 1) - elevationAt(sampleCol, sampleRow - 1);
      // PlaneGeometry's long axis points along local -Z after the X rotation.
      // This angle aligns it with the downhill direction of the drainage field.
      const angle = lake ? 0 : Math.atan2(-gx, gz);
      const width = lake ? cellW * step * 1.02 : cellW * step * (0.30 + flow / 255 * 0.28);
      const length = cellH * step * (lake ? 1.02 : 1.16);
      water.push(worldX(sampleCol), h + (lake ? 7 : 2), worldZ(sampleRow), width, length, angle, lake ? 1 : 0);
    }
  }

  return { cx, cy, step, positions, normals, colors, uvs, indices, water: new Float32Array(water) };
}

scope.onmessage = (event) => {
  const message = event.data;
  if (message.type === "init") {
    const view = new DataView(message.buffer);
    const magic = String.fromCharCode(view.getUint8(0), view.getUint8(1), view.getUint8(2), view.getUint8(3));
    if (magic !== "EWM3") { scope.postMessage({ type: "error", message: `Formato de terreno inesperado: ${magic}` }); return; }
    cols = view.getUint32(4, true); rows = view.getUint32(8, true); worldWidth = view.getUint32(12, true); worldHeight = view.getUint32(16, true); worldSeed = view.getUint32(20, true);
    const cellCount = cols * rows, requiredBytes = 24 + cellCount * 5;
    if (!cols || !rows || message.buffer.byteLength < requiredBytes) { scope.postMessage({ type: "error", message: "El paquete binario de terreno está incompleto." }); return; }
    let offset = 24;
    cells = new Uint8Array(message.buffer, offset, cellCount); offset += cellCount;
    heights = new Uint8Array(message.buffer, offset, cellCount); offset += cellCount;
    riverFlow = new Uint8Array(message.buffer, offset, cellCount); offset += cellCount;
    lakeMask = new Uint8Array(message.buffer, offset, cellCount); offset += cellCount;
    moisture = new Uint8Array(message.buffer, offset, cellCount);
    const heightsCopy = heights.slice(), cellsCopy = cells.slice(), riverCopy = riverFlow.slice(), lakeCopy = lakeMask.slice(), moistureCopy = moisture.slice();
    scope.postMessage({
      type: "ready", cols, rows, width: worldWidth, height: worldHeight, seed: worldSeed, chunkCells: CHUNK_CELLS,
      heights: heightsCopy.buffer, cells: cellsCopy.buffer, riverFlow: riverCopy.buffer, lakeMask: lakeCopy.buffer, moisture: moistureCopy.buffer,
    }, [heightsCopy.buffer, cellsCopy.buffer, riverCopy.buffer, lakeCopy.buffer, moistureCopy.buffer]);
    return;
  }
  if (message.type === "chunk") {
    const result = buildChunk(message.cx, message.cy, message.step);
    if (!result) return;
    const transfer = [result.positions.buffer, result.normals.buffer, result.colors.buffer, result.uvs.buffer, result.indices.buffer, result.water.buffer];
    scope.postMessage({ type: "chunk", requestId: message.requestId, ...result }, transfer);
  }
};
