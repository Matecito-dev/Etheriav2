import { createHash } from 'node:crypto';
import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { dirname, join, resolve, sep } from 'node:path';
import { gunzipSync, gzipSync } from 'node:zlib';
import { prisma, type Prisma } from '@etheria/database';
import { ensureWorldTerrain } from './worldTerrainRuntime.js';
import { WORLD_MAP_CHUNK_CELLS } from './worldMapSpatial.js';

const FORMAT = 'EWH1';
const FORMAT_VERSION = 1;
const HEIGHTMAP_COLUMNS = 2049;
const HEIGHTMAP_ROWS = 2049;
const HEIGHTMAP_BYTES = HEIGHTMAP_COLUMNS * HEIGHTMAP_ROWS * 2;
const HEADER_BYTES = 64;
const BACKUP_LIMIT = 10;
const DECOMPRESSED_CACHE_LIMIT = 3;
const decompressedCache = new Map<string, Buffer>();

type VisualTerrainRecord = {
  worldId: string;
  revision: number;
  version: string;
  baseTerrainVersion: string;
  contentHash: string;
  storageKey: string;
  cols: number;
  rows: number;
  width: number;
  height: number;
  seed: string;
  generatorVersion: string;
  parameters: unknown;
};

export class WorldVisualTerrainError extends Error {
  constructor(message: string, public statusCode: number, public code: string) {
    super(message);
    this.name = 'WorldVisualTerrainError';
  }
}

function storageRoot() {
  return resolve(process.env.ETHERIA_WORLD_VISUAL_TERRAIN_DIR || join(process.cwd(), 'data', 'world-visual-terrain'));
}

function storagePath(storageKey: string) {
  const root = storageRoot();
  const result = resolve(root, storageKey);
  if (!result.startsWith(root + sep)) throw new WorldVisualTerrainError('La referencia de almacenamiento visual no es válida.', 500, 'VISUAL_TERRAIN_STORAGE_KEY_INVALID');
  return result;
}

function worldStorageFolder(worldId: string) {
  return createHash('sha256').update(worldId).digest('hex').slice(0, 24);
}

function toManifest(record: VisualTerrainRecord, strategicCols: number, strategicRows: number) {
  return {
    format: FORMAT,
    formatVersion: FORMAT_VERSION,
    worldId: record.worldId,
    revision: record.revision,
    version: record.version,
    contentHash: record.contentHash,
    baseTerrainVersion: record.baseTerrainVersion,
    cols: record.cols,
    rows: record.rows,
    width: record.width,
    height: record.height,
    seed: Number(record.seed) >>> 0,
    chunkCells: WORLD_MAP_CHUNK_CELLS,
    chunkCols: Math.ceil((strategicCols - 1) / WORLD_MAP_CHUNK_CELLS),
    chunkRows: Math.ceil((strategicRows - 1) / WORLD_MAP_CHUNK_CELLS),
    supportedLodSteps: [1, 2, 4],
  };
}

async function getCurrentCompatibleRecord(worldId: string) {
  const record = await prisma.worldVisualTerrain.findUnique({ where: { worldId } });
  if (!record) return null;
  const base = await ensureWorldTerrain(worldId);
  if (record.baseTerrainVersion !== base.version || record.width !== base.width || record.height !== base.height) return null;
  return record as VisualTerrainRecord;
}

export async function loadWorldVisualTerrainManifest(worldId: string) {
  const record = await getCurrentCompatibleRecord(worldId);
  if (!record) return null;
  const base = await ensureWorldTerrain(worldId);
  return toManifest(record, base.cols, base.rows);
}

function getDecompressed(record: VisualTerrainRecord) {
  const cached = decompressedCache.get(record.version);
  if (cached) {
    decompressedCache.delete(record.version);
    decompressedCache.set(record.version, cached);
    return cached;
  }
  return readFile(storagePath(record.storageKey)).then((compressed) => {
    const raw = gunzipSync(compressed, { maxOutputLength: HEIGHTMAP_BYTES + 1 });
    if (raw.byteLength !== HEIGHTMAP_BYTES) throw new WorldVisualTerrainError('El archivo visual publicado tiene una longitud inesperada.', 500, 'VISUAL_TERRAIN_STORAGE_CORRUPT');
    decompressedCache.set(record.version, raw);
    while (decompressedCache.size > DECOMPRESSED_CACHE_LIMIT) decompressedCache.delete(decompressedCache.keys().next().value!);
    return raw;
  });
}

function buildSampleCoordinates(coreStart: number, coreEnd: number, lastIndex: number, lod: number) {
  const halo = lod * 2;
  const first = Math.max(0, coreStart - halo);
  const last = Math.min(lastIndex, coreEnd + halo);
  const points = new Set<number>([coreStart, coreEnd, first, last]);
  // Anchor decimation to the global heightmap grid so 1/2/4 LOD coordinates
  // stay nested across neighboring chunks instead of shifting at each seam.
  for (let value = Math.ceil(first / lod) * lod; value <= last; value += lod) points.add(value);
  return [...points].sort((a, b) => a - b);
}

function encodeChunk(record: VisualTerrainRecord, raw: Buffer, chunkX: number, chunkY: number, lod: number,
  strategicCols: number, strategicRows: number) {
  const startCellX = chunkX * WORLD_MAP_CHUNK_CELLS;
  const startCellY = chunkY * WORLD_MAP_CHUNK_CELLS;
  const endCellX = Math.min(strategicCols - 1, startCellX + WORLD_MAP_CHUNK_CELLS);
  const endCellY = Math.min(strategicRows - 1, startCellY + WORLD_MAP_CHUNK_CELLS);
  const coreStartX = Math.round(startCellX / (strategicCols - 1) * (record.cols - 1));
  const coreStartY = Math.round(startCellY / (strategicRows - 1) * (record.rows - 1));
  const coreEndX = Math.round(endCellX / (strategicCols - 1) * (record.cols - 1));
  const coreEndY = Math.round(endCellY / (strategicRows - 1) * (record.rows - 1));
  const xs = buildSampleCoordinates(coreStartX, coreEndX, record.cols - 1, lod);
  const ys = buildSampleCoordinates(coreStartY, coreEndY, record.rows - 1, lod);
  const header = Buffer.alloc(HEADER_BYTES);
  header.write(FORMAT, 0, 4, 'ascii');
  header.writeUInt16LE(FORMAT_VERSION, 4);
  header.writeUInt8(lod, 6);
  header.writeUInt32LE(chunkX, 8);
  header.writeUInt32LE(chunkY, 12);
  header.writeUInt32LE(record.cols, 16);
  header.writeUInt32LE(record.rows, 20);
  header.writeUInt32LE(record.width, 24);
  header.writeUInt32LE(record.height, 28);
  header.writeUInt32LE(coreStartX, 32);
  header.writeUInt32LE(coreStartY, 36);
  header.writeUInt32LE(coreEndX, 40);
  header.writeUInt32LE(coreEndY, 44);
  header.writeUInt16LE(xs.length, 48);
  header.writeUInt16LE(ys.length, 50);
  header.writeUInt32LE(Number(record.seed) >>> 0, 52);
  header.writeUInt32LE(HEADER_BYTES + (xs.length + ys.length) * 2, 56);
  const coordinates = Buffer.alloc((xs.length + ys.length) * 2);
  let cursor = 0;
  for (const x of xs) { coordinates.writeUInt16LE(x, cursor); cursor += 2; }
  for (const y of ys) { coordinates.writeUInt16LE(y, cursor); cursor += 2; }
  const heights = Buffer.alloc(xs.length * ys.length * 2);
  cursor = 0;
  for (const y of ys)
    for (const x of xs) {
      const sourceOffset = (y * record.cols + x) * 2;
      heights.writeUInt16LE(raw.readUInt16LE(sourceOffset), cursor);
      cursor += 2;
    }
  return gzipSync(Buffer.concat([header, coordinates, heights]), { level: 4 });
}

export async function loadWorldVisualTerrainChunk(worldId: string, chunkX: number, chunkY: number, lod: number, version: string) {
  const record = await getCurrentCompatibleRecord(worldId);
  if (!record) throw new WorldVisualTerrainError('No hay un heightmap visual activo para este mundo.', 404, 'VISUAL_TERRAIN_NOT_FOUND');
  if (version && version !== record.version) throw new WorldVisualTerrainError('El heightmap visual cambió; volvé a solicitar el manifiesto.', 409, 'VISUAL_TERRAIN_VERSION_STALE');
  if (![1, 2, 4].includes(lod)) throw new WorldVisualTerrainError('El LOD visual debe ser 1, 2 o 4.', 400, 'INVALID_VISUAL_TERRAIN_LOD');
  const base = await ensureWorldTerrain(worldId);
  const chunkCols = Math.ceil((base.cols - 1) / WORLD_MAP_CHUNK_CELLS);
  const chunkRows = Math.ceil((base.rows - 1) / WORLD_MAP_CHUNK_CELLS);
  if (!Number.isInteger(chunkX) || !Number.isInteger(chunkY) || chunkX < 0 || chunkY < 0 || chunkX >= chunkCols || chunkY >= chunkRows)
    throw new WorldVisualTerrainError('El chunk visual está fuera del mundo.', 404, 'VISUAL_TERRAIN_CHUNK_OUT_OF_BOUNDS');
  const cacheKey = `${record.version}:${chunkX}:${chunkY}:${lod}`;
  const cached = chunkCache.get(cacheKey);
  if (cached) return cached;
  const raw = await getDecompressed(record);
  const compressed = encodeChunk(record, raw, chunkX, chunkY, lod, base.cols, base.rows);
  chunkCache.set(cacheKey, compressed);
  while (chunkCache.size > 768) chunkCache.delete(chunkCache.keys().next().value!);
  return compressed;
}

const chunkCache = new Map<string, Buffer>();

export type ApplyWorldVisualTerrainInput = {
  worldId: string;
  baseRevision: number;
  baseTerrainVersion: string;
  seed: number;
  generatorVersion: string;
  parameters: unknown;
  contentHash: string;
  rawHeights: Buffer;
};

export async function applyWorldVisualTerrain(input: ApplyWorldVisualTerrainInput) {
  if (!input.worldId || input.worldId === 'local') throw new WorldVisualTerrainError('Se requiere un mundo persistente.', 400, 'INVALID_WORLD');
  if (!Number.isInteger(input.baseRevision) || input.baseRevision < 0) throw new WorldVisualTerrainError('La revisión base no es válida.', 400, 'INVALID_VISUAL_TERRAIN_BASE_REVISION');
  if (!Number.isInteger(input.seed) || input.seed < 0 || input.seed > 0xffffffff) throw new WorldVisualTerrainError('La semilla debe ser un entero sin signo de 32 bits.', 400, 'INVALID_VISUAL_TERRAIN_SEED');
  if (input.rawHeights.byteLength !== HEIGHTMAP_BYTES) throw new WorldVisualTerrainError(`El heightmap debe tener ${HEIGHTMAP_BYTES} bytes (2049 × 2049 × uint16).`, 400, 'INVALID_VISUAL_TERRAIN_SIZE');
  const actualHash = createHash('sha256').update(input.rawHeights).digest('hex');
  if (actualHash !== input.contentHash.toLowerCase()) throw new WorldVisualTerrainError('El SHA-256 no coincide con el archivo enviado.', 400, 'VISUAL_TERRAIN_HASH_MISMATCH');
  const serializedParameters = JSON.stringify(input.parameters ?? {});
  if (serializedParameters.length > 32_768) throw new WorldVisualTerrainError('Los parámetros del generador exceden el límite permitido.', 400, 'VISUAL_TERRAIN_PARAMETERS_TOO_LARGE');

  const world = await prisma.world.findUnique({ where: { id: input.worldId }, select: { id: true } });
  if (!world) throw new WorldVisualTerrainError('El mundo no existe.', 404, 'WORLD_NOT_FOUND');
  const base = await ensureWorldTerrain(input.worldId);
  if (base.cols < 2 || base.rows < 2 || base.width < 1 || base.height < 1)
    throw new WorldVisualTerrainError('La grilla estratégica activa no es válida.', 409, 'INVALID_BASE_TERRAIN');
  if (base.version !== input.baseTerrainVersion) throw new WorldVisualTerrainError('El terreno estratégico cambió desde que se creó este borrador.', 409, 'BASE_TERRAIN_STALE');
  if ((base.seed >>> 0) !== (input.seed >>> 0)) throw new WorldVisualTerrainError('La semilla no coincide con el mundo base.', 409, 'VISUAL_TERRAIN_SEED_MISMATCH');

  const previous = await prisma.worldVisualTerrain.findUnique({ where: { worldId: input.worldId } });
  const currentRevision = previous?.revision ?? 0;
  if (currentRevision !== input.baseRevision) throw new WorldVisualTerrainError('El heightmap visual activo cambió; recargá la revisión antes de aplicar.', 409, 'VISUAL_TERRAIN_REVISION_CONFLICT');
  const revision = currentRevision + 1;
  const contentHash = actualHash;
  const version = `${revision}-${contentHash.slice(0, 20)}`;
  const folder = worldStorageFolder(input.worldId);
  const storageKey = `${folder}/${version}.raw16.gz`;
  const targetPath = storagePath(storageKey);
  await mkdir(dirname(targetPath), { recursive: true });
  const wasPresent = await readFile(targetPath).then(() => true, () => false);
  if (!wasPresent) {
    const temporaryPath = `${targetPath}.${process.pid}.${Date.now()}.tmp`;
    await writeFile(temporaryPath, gzipSync(input.rawHeights, { level: 5 }));
    await rename(temporaryPath, targetPath);
  }

  const parameters = JSON.parse(serializedParameters);
  const recordData = {
    revision, version, baseTerrainVersion: base.version, contentHash, storageKey,
    cols: HEIGHTMAP_COLUMNS, rows: HEIGHTMAP_ROWS, width: base.width, height: base.height,
    seed: String(input.seed >>> 0), generatorVersion: input.generatorVersion.slice(0, 80) || 'etheria-heightmap-v1', parameters,
  };

  try {
    await prisma.$transaction(async (tx) => {
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${input.worldId}))`;
      const latest = await tx.worldVisualTerrain.findUnique({ where: { worldId: input.worldId } });
      if ((latest?.revision ?? 0) !== input.baseRevision)
        throw new WorldVisualTerrainError('El heightmap visual fue aplicado por otra sesión.', 409, 'VISUAL_TERRAIN_REVISION_CONFLICT');
      if (latest && latest.baseTerrainVersion !== base.version)
        throw new WorldVisualTerrainError('El terrain base cambió antes de guardar.', 409, 'BASE_TERRAIN_STALE');
      if (latest) {
        await tx.worldVisualTerrainBackup.create({ data: {
          worldId: latest.worldId, revision: latest.revision, version: latest.version,
          baseTerrainVersion: latest.baseTerrainVersion, contentHash: latest.contentHash, storageKey: latest.storageKey,
          cols: latest.cols, rows: latest.rows, width: latest.width, height: latest.height,
          seed: latest.seed, generatorVersion: latest.generatorVersion, parameters: latest.parameters as Prisma.InputJsonValue,
        } });
      }
      await tx.worldVisualTerrain.upsert({
        where: { worldId: input.worldId },
        create: { worldId: input.worldId, ...recordData },
        update: recordData,
      });
    });
  } catch (error) {
    if (!wasPresent) {
      // A concurrent identical publication can win the transaction while this
      // request is rejected. Never remove a file now referenced by the active
      // row or by a recovery backup.
      try {
        const [active, backups] = await Promise.all([
          prisma.worldVisualTerrain.findFirst({ where: { storageKey } , select: { worldId: true } }),
          prisma.worldVisualTerrainBackup.count({ where: { storageKey } }),
        ]);
        if (!active && backups === 0) await rm(targetPath, { force: true });
      } catch { /* A possible orphan is safer than deleting a committed asset. */ }
    }
    throw error;
  }

  decompressedCache.delete(version);
  for (const key of chunkCache.keys()) if (key.startsWith(version + ':')) chunkCache.delete(key);
  await pruneVisualTerrainBackups(input.worldId).catch((error) => console.warn('[world-visual-terrain] backup rotation deferred', error));
  return { worldId: input.worldId, revision, version, contentHash, baseTerrainVersion: base.version, cols: HEIGHTMAP_COLUMNS, rows: HEIGHTMAP_ROWS };
}

async function pruneVisualTerrainBackups(worldId: string) {
  const backups = await prisma.worldVisualTerrainBackup.findMany({
    where: { worldId }, orderBy: { revision: 'desc' }, select: { id: true, storageKey: true },
  });
  const expired = backups.slice(BACKUP_LIMIT);
  if (!expired.length) return;
  await prisma.worldVisualTerrainBackup.deleteMany({ where: { id: { in: expired.map((item) => item.id) } } });
  const current = await prisma.worldVisualTerrain.findUnique({ where: { worldId }, select: { storageKey: true } });
  const retainedKeys = new Set([...backups.slice(0, BACKUP_LIMIT).map((item) => item.storageKey), ...(current ? [current.storageKey] : [])]);
  for (const item of expired) if (!retainedKeys.has(item.storageKey)) await rm(storagePath(item.storageKey), { force: true });
}

export async function listWorldVisualTerrainBackups(worldId: string) {
  if (!worldId || worldId === 'local') throw new WorldVisualTerrainError('Se requiere un mundo persistente.', 400, 'INVALID_WORLD');
  return prisma.worldVisualTerrainBackup.findMany({
    where: { worldId }, orderBy: { revision: 'desc' },
    select: { revision: true, version: true, baseTerrainVersion: true, contentHash: true, cols: true, rows: true, width: true, height: true, seed: true, generatorVersion: true, createdAt: true },
  });
}

export async function restoreWorldVisualTerrainBackup(input: { worldId: string; backupRevision: number; baseRevision: number }) {
  if (!input.worldId || input.worldId === 'local' || !Number.isInteger(input.backupRevision) || input.backupRevision < 1 ||
      !Number.isInteger(input.baseRevision) || input.baseRevision < 0)
    throw new WorldVisualTerrainError('El mundo o las revisiones no son válidas.', 400, 'INVALID_VISUAL_TERRAIN_RESTORE_REQUEST');

  const base = await ensureWorldTerrain(input.worldId);
  const restored = await prisma.$transaction(async (tx) => {
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${input.worldId}))`;
    const [active, backup] = await Promise.all([
      tx.worldVisualTerrain.findUnique({ where: { worldId: input.worldId } }),
      tx.worldVisualTerrainBackup.findUnique({ where: { worldId_revision: { worldId: input.worldId, revision: input.backupRevision } } }),
    ]);
    if ((active?.revision ?? 0) !== input.baseRevision)
      throw new WorldVisualTerrainError('El heightmap visual cambió; recargá la revisión antes de restaurar.', 409, 'VISUAL_TERRAIN_REVISION_CONFLICT');
    if (!backup) throw new WorldVisualTerrainError('No existe esa copia técnica de recuperación.', 404, 'VISUAL_TERRAIN_BACKUP_NOT_FOUND');
    if (backup.baseTerrainVersion !== base.version || backup.width !== base.width || backup.height !== base.height || (Number(backup.seed) >>> 0) !== (base.seed >>> 0))
      throw new WorldVisualTerrainError('La copia no corresponde al terreno estratégico activo.', 409, 'BASE_TERRAIN_STALE');
    let raw: Buffer;
    try { raw = gunzipSync(await readFile(storagePath(backup.storageKey)), { maxOutputLength: HEIGHTMAP_BYTES + 1 }); }
    catch { throw new WorldVisualTerrainError('No se pudo leer o descomprimir la copia de recuperación.', 500, 'VISUAL_TERRAIN_BACKUP_CORRUPT'); }
    if (raw.byteLength !== HEIGHTMAP_BYTES || createHash('sha256').update(raw).digest('hex') !== backup.contentHash)
      throw new WorldVisualTerrainError('La copia de recuperación no pasó su comprobación SHA-256.', 500, 'VISUAL_TERRAIN_BACKUP_CORRUPT');

    const revision = input.baseRevision + 1;
    const version = `${revision}-${backup.contentHash.slice(0, 20)}`;
    if (active) await tx.worldVisualTerrainBackup.create({ data: {
      worldId: active.worldId, revision: active.revision, version: active.version,
      baseTerrainVersion: active.baseTerrainVersion, contentHash: active.contentHash, storageKey: active.storageKey,
      cols: active.cols, rows: active.rows, width: active.width, height: active.height,
      seed: active.seed, generatorVersion: active.generatorVersion, parameters: active.parameters as Prisma.InputJsonValue,
    } });
    await tx.worldVisualTerrain.upsert({
      where: { worldId: input.worldId },
      create: {
        worldId: input.worldId, revision, version, baseTerrainVersion: backup.baseTerrainVersion,
        contentHash: backup.contentHash, storageKey: backup.storageKey, cols: backup.cols, rows: backup.rows,
        width: backup.width, height: backup.height, seed: backup.seed, generatorVersion: backup.generatorVersion,
        parameters: backup.parameters as Prisma.InputJsonValue,
      },
      update: {
        revision, version, baseTerrainVersion: backup.baseTerrainVersion, contentHash: backup.contentHash,
        storageKey: backup.storageKey, cols: backup.cols, rows: backup.rows, width: backup.width,
        height: backup.height, seed: backup.seed, generatorVersion: backup.generatorVersion,
        parameters: backup.parameters as Prisma.InputJsonValue,
      },
    });
    return { worldId: input.worldId, revision, version, contentHash: backup.contentHash, restoredFromRevision: backup.revision, baseTerrainVersion: base.version };
  });

  decompressedCache.clear();
  chunkCache.clear();
  await pruneVisualTerrainBackups(input.worldId).catch((error) => console.warn('[world-visual-terrain] backup rotation deferred after restore', error));
  return restored;
}
