import { Prisma, prisma } from "@etheria/database";
import { STARTER_BUILDING_LAYOUT } from "@etheria/shared";
import { NextResponse } from "next/server";
import { randomUUID } from "node:crypto";
import fallbackLayout from "@/data/village-layout.json";
import { requireAdmin, requireAdminGet } from "@/lib/adminAuth";
import { normalizeVillageLayout, type VillageLayoutData } from "@/lib/villageLayout";
import { promoteVillageLayoutAssets, removePromotedBlobs } from "@/lib/villageAssetPromotion";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const GLOBAL_LAYOUT_ID = "global";
const MAX_LAYOUT_BYTES = 1024 * 1024;

class RevisionConflict extends Error {
  constructor(readonly current: VillageLayoutData) { super("layout_revision_conflict"); }
}

function jsonLayout(data: Prisma.JsonValue, revision: number): VillageLayoutData {
  return normalizeVillageLayout({ ...(data as unknown as Partial<VillageLayoutData>), revision });
}

async function findOrInitializeLayout() {
  const current = await prisma.villageLayout.findUnique({ where: { id: GLOBAL_LAYOUT_ID } });
  if (current) return current;

  const layout = normalizeVillageLayout(fallbackLayout as Partial<VillageLayoutData>);
  try {
    return await prisma.$transaction(async (tx: Prisma.TransactionClient) => {
      const created = await tx.villageLayout.create({
        data: { id: GLOBAL_LAYOUT_ID, revision: 0, schemaVersion: layout.version, data: layout as unknown as Prisma.InputJsonValue },
      });
      await tx.villageLayoutRevision.create({
        data: { id: "village-global-rev-0", layoutId: GLOBAL_LAYOUT_ID, revision: 0, schemaVersion: layout.version, data: layout as unknown as Prisma.InputJsonValue, note: "Importación inicial del diseño existente" },
      });
      return created;
    });
  } catch (error) {
    const raced = await prisma.villageLayout.findUnique({ where: { id: GLOBAL_LAYOUT_ID } });
    if (raced) return raced;
    throw error;
  }
}

function validateBeforeNormalize(input: unknown) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return ["El diseño debe ser un objeto JSON."];
  const value = input as Partial<VillageLayoutData>;
  const issues: string[] = [];
  if (!Array.isArray(value.roads)) issues.push("La lista de caminos no es válida.");
  else {
    const ids = new Set<string>();
    for (const road of value.roads) {
      if (!road || typeof road.id !== "string" || ids.has(road.id)) issues.push("Cada camino debe tener un identificador único.");
      if (typeof road?.id === "string") ids.add(road.id);
      if (road && !["main", "secondary", "trail"].includes(road.kind)) issues.push(`El tipo del camino ${road?.id ?? "sin nombre"} no es válido.`);
      if (road && !["dirt", "stone", "cobble"].includes(road.material)) issues.push(`El material del camino ${road?.id ?? "sin nombre"} no es válido.`);
      if (road?.source !== undefined && road.source !== "manual" && road.source !== "generated") issues.push(`El origen del camino ${road?.id ?? "sin nombre"} no es válido.`);
      if (!Array.isArray(road?.points) || road.points.length < 2) issues.push(`El camino ${road?.id ?? "sin nombre"} necesita al menos dos puntos.`);
      if (!Number.isFinite(road?.width) || road.width < 0.35 || road.width > 3) issues.push(`El ancho del camino ${road?.id ?? "sin nombre"} no es válido.`);
      for (const point of road?.points ?? []) {
        if (!Number.isFinite(point?.x) || !Number.isFinite(point?.z) || point.x < 0 || point.x > 1 || point.z < 0 || point.z > 1) {
          issues.push(`El camino ${road.id} tiene puntos fuera del terreno.`);
          break;
        }
      }
    }
  }
  for (const [tileKey, anchor] of Object.entries(value.anchors ?? {})) {
    if (!/^\-?\d+:\-?\d+$/.test(tileKey) || !Number.isFinite(anchor?.x) || !Number.isFinite(anchor?.y) || anchor.x < 0 || anchor.x > 1 || anchor.y < 0 || anchor.y > 1) {
      issues.push(`La posición del edificio ${tileKey} está fuera del terreno.`);
    }
    if (anchor?.scale !== undefined && (!Number.isFinite(anchor.scale) || anchor.scale < 0.35 || anchor.scale > 3)) issues.push(`La escala del edificio ${tileKey} debe estar entre 0,35 y 3.`);
    if (anchor?.rotation !== undefined && !Number.isFinite(anchor.rotation)) issues.push(`La rotación del edificio ${tileKey} no es válida.`);
  }
  for (const building of STARTER_BUILDING_LAYOUT) {
    const tileKey = `${building.x}:${building.y}`;
    if (!value.anchors?.[tileKey]) issues.push(`Falta la posición compartida del edificio ${building.type}.`);
  }
  const decorationIds = new Set<string>();
  for (const item of value.decorations ?? []) {
    if (!item || typeof item.id !== "string" || decorationIds.has(item.id)) issues.push("Cada objeto decorativo debe tener un identificador único.");
    if (typeof item?.id === "string") decorationIds.add(item.id);
    if (item && !["barrel", "crate", "cart", "well", "house", "garden", "tree", "bush"].includes(item.asset)) issues.push(`El asset de la decoración ${item?.id ?? "sin nombre"} no es válido.`);
    if (!Number.isFinite(item?.x) || !Number.isFinite(item?.z) || item.x < 0 || item.x > 1 || item.z < 0 || item.z > 1) {
      issues.push(`La decoración ${item?.id ?? "sin nombre"} está fuera del terreno.`);
    }
    if (!Number.isFinite(item?.scale) || item.scale < 0.25 || item.scale > 2.5 || !Number.isFinite(item?.rotation)) issues.push(`La transformación de ${item?.id ?? "sin nombre"} no es válida.`);
  }
  const sceneIds = new Set<string>();
  for (const item of value.sceneObjects ?? []) {
    if (!item || typeof item.id !== "string" || sceneIds.has(item.id)) issues.push("Cada objeto de escena debe tener un identificador único.");
    if (typeof item?.id === "string") sceneIds.add(item.id);
    if (item && !["decoration", "lamp", "npc_spawn", "ambient_effect"].includes(item.kind)) issues.push(`El tipo del objeto ${item?.id ?? "sin nombre"} no es válido.`);
    if (item && item.source !== "manual" && item.source !== "generated") issues.push(`El origen del objeto ${item?.id ?? "sin nombre"} no es válido.`);
    if (item?.kind === "decoration" && (!item.asset || !["barrel", "crate", "cart", "well", "house", "garden", "tree", "bush"].includes(item.asset))) issues.push(`El asset del objeto ${item.id} no es válido.`);
    if (item?.kind === "npc_spawn" && item.npcType !== "guard") issues.push(`El punto NPC ${item?.id ?? "sin nombre"} debe seleccionar un guardia compatible.`);
    if (item?.kind === "ambient_effect" && (!item.effectType || !["smoke", "fireflies", "embers", "leaves", "mist"].includes(item.effectType))) issues.push(`El efecto ambiental ${item?.id ?? "sin nombre"} no es compatible.`);
    if (item?.kind === "ambient_effect" && (typeof item.intensity !== "number" || !Number.isFinite(item.intensity) || item.intensity < 0.25 || item.intensity > 2)) issues.push(`La intensidad del efecto ${item?.id ?? "sin nombre"} debe estar entre 0,25 y 2.`);
    if (!Number.isFinite(item?.x) || !Number.isFinite(item?.z) || item.x < 0 || item.x > 1 || item.z < 0 || item.z > 1) issues.push(`El objeto ${item?.id ?? "sin nombre"} está fuera del terreno.`);
    if (!Number.isFinite(item?.scale) || item.scale < 0.1 || item.scale > 3 || !Number.isFinite(item?.rotation)) issues.push(`La transformación de ${item?.id ?? "sin nombre"} no es válida.`);
  }
  const npcSpawnCount = (value.sceneObjects ?? []).filter((item) => item.kind === "npc_spawn").length;
  if (npcSpawnCount > 12) issues.push("La aldea admite hasta 12 puntos de guardia.");
  if (value.wall && (!Number.isFinite(value.wall.clearanceX) || value.wall.clearanceX < 0.75 || value.wall.clearanceX > 6 || !Number.isFinite(value.wall.clearanceZ) || value.wall.clearanceZ < 0.75 || value.wall.clearanceZ > 6)) issues.push("La separación de la muralla debe estar entre 0,75 y 6 metros.");
  if (value.wall?.width !== undefined && (!Number.isFinite(value.wall.width) || value.wall.width < 8 || value.wall.width > 42.64 - value.wall.clearanceX * 2)) issues.push("El ancho de la muralla debe respetar los márgenes del terreno.");
  if (value.wall?.depth !== undefined && (!Number.isFinite(value.wall.depth) || value.wall.depth < 6 || value.wall.depth > 26.9 - value.wall.clearanceZ * 2)) issues.push("La profundidad de la muralla debe respetar los márgenes del terreno.");
  if (value.wall && !["north", "south", "east", "west"].includes(value.wall.gateSide)) issues.push("La orientación de la entrada de la muralla no es válida.");
  if (value.plaza && (!Number.isFinite(value.plaza.size) || value.plaza.size < 0.65 || value.plaza.size > 1.6)) issues.push("El tamaño de la plaza debe estar entre 0,65 y 1,6 metros.");

  const validateSelection = (selection: unknown, location: string) => {
    if (!selection || typeof selection !== "object") { issues.push(`Falta el modelo seleccionado en ${location}.`); return; }
    const candidate = selection as { assetId?: unknown; url?: unknown; resourceBaseUrl?: unknown; format?: unknown; origin?: unknown };
    if (typeof candidate.assetId !== "string" || !candidate.assetId || typeof candidate.url !== "string" || typeof candidate.resourceBaseUrl !== "string"
      || (candidate.format !== "GLB" && candidate.format !== "GLTF") || (candidate.origin !== "En juego" && candidate.origin !== "Pack local")) {
      issues.push(`La referencia del modelo en ${location} está incompleta.`);
      return;
    }
    const isBlobUrl = (url: string) => {
      try { const parsed = new URL(url); return parsed.protocol === "https:" && /^[a-z0-9-]+\.public\.blob\.vercel-storage\.com$/i.test(parsed.hostname); }
      catch { return false; }
    };
    if (candidate.origin === "En juego") {
      const runtime = candidate.url.startsWith("/assets/village/") && candidate.resourceBaseUrl.startsWith("/assets/village/");
      const blob = isBlobUrl(candidate.url) && isBlobUrl(candidate.resourceBaseUrl) && candidate.assetId.startsWith("village-");
      if (!runtime && !blob) issues.push(`El modelo de ${location} debe usar un asset de runtime o una URL publicada en Vercel Blob.`);
    } else {
      const source = /^source:[a-z0-9-]+\/.+$/.test(candidate.assetId)
        && candidate.url.startsWith("/api/dev/3d-assets?file=")
        && candidate.resourceBaseUrl.startsWith("/api/dev/3d-assets?file=");
      if (!source) issues.push(`El asset local de ${location} no corresponde a un pack del catálogo de desarrollo.`);
    }
  };
  for (const [key, selection] of Object.entries(value.modelSelections ?? {})) validateSelection(selection, `edificio ${key}`);
  for (const [key, levels] of Object.entries(value.modelSelectionsByLevel ?? {})) for (const [tier, selection] of Object.entries(levels ?? {})) validateSelection(selection, `edificio ${key}, etapa ${tier}`);
  for (const [race, selections] of Object.entries(value.modelSelectionsByRace ?? {})) for (const [key, selection] of Object.entries(selections ?? {})) validateSelection(selection, `${race}, edificio ${key}`);
  for (const [race, buildings] of Object.entries(value.modelSelectionsByRaceAndLevel ?? {})) for (const [key, levels] of Object.entries(buildings ?? {})) for (const [tier, selection] of Object.entries(levels ?? {})) validateSelection(selection, `${race}, edificio ${key}, etapa ${tier}`);
  for (const building of value.editor?.virtualBuildings ?? []) if (building.modelSelection) validateSelection(building.modelSelection, `vista ${building.id}`);

  if (Array.isArray(value.roads) && value.roads.some((road) => road?.source === "generated") && !value.roads.some((road) => road?.id === "generated-road-shared-city-gate__shared-TOWN_HALL")) {
    issues.push("La red automática debe conectar la entrada con el ayuntamiento.");
  }
  if (issues.length > 30) return [...issues.slice(0, 30), "Hay más errores que no se muestran."];
  return issues;
}

function revisionFromRequest(req: Request, body: Partial<VillageLayoutData>) {
  const match = req.headers.get("if-match")?.replace(/^W\//, "").replace(/^"|"$/g, "");
  const raw = match ?? (Number.isInteger(body.revision) ? String(body.revision) : null);
  if (raw === null || !/^\d+$/.test(raw)) return null;
  return Number(raw);
}

function containsLocalModelSelection(layout: Partial<VillageLayoutData>) {
  const selections: unknown[] = [
    ...Object.values(layout.modelSelections ?? {}),
    ...Object.values(layout.modelSelectionsByLevel ?? {}).flatMap((levels) => Object.values(levels ?? {})),
    ...Object.values(layout.modelSelectionsByRace ?? {}).flatMap((race) => Object.values(race ?? {})),
    ...Object.values(layout.modelSelectionsByRaceAndLevel ?? {}).flatMap((buildings) => Object.values(buildings ?? {}).flatMap((levels) => Object.values(levels ?? {}))),
    ...(layout.editor?.virtualBuildings ?? []).map((building) => building.modelSelection),
  ];
  return selections.some((selection) => selection && typeof selection === "object" && "origin" in selection && selection.origin === "Pack local");
}

async function writePublishedLayout(input: unknown, expectedRevision: number, note: string) {
  const normalized = normalizeVillageLayout(input as Partial<VillageLayoutData>);
  const staged = await promoteVillageLayoutAssets(normalized);
  try {
    const nextLayout = { ...staged.layout, revision: expectedRevision + 1 };
    const result = await prisma.$transaction(async (tx: Prisma.TransactionClient) => {
      const current = await tx.villageLayout.findUnique({ where: { id: GLOBAL_LAYOUT_ID } });
      if (!current) throw new Error("village_layout_not_initialized");
      if (current.revision !== expectedRevision) throw new RevisionConflict(jsonLayout(current.data, current.revision));

      for (const asset of staged.assets) {
        await tx.villageAsset.upsert({
          where: { id: asset.id },
          create: {
            id: asset.id, url: asset.url, resourceBaseUrl: asset.resourceBaseUrl, format: asset.format,
            checksum: asset.checksum, license: asset.license,
            dependencies: asset.dependencies as Prisma.InputJsonValue,
            metadata: asset.metadata as Prisma.InputJsonValue,
          },
          update: {
            url: asset.url, resourceBaseUrl: asset.resourceBaseUrl, format: asset.format,
            checksum: asset.checksum, license: asset.license,
            dependencies: asset.dependencies as Prisma.InputJsonValue,
            metadata: asset.metadata as Prisma.InputJsonValue,
          },
        });
      }

      const updated = await tx.villageLayout.updateMany({
        where: { id: GLOBAL_LAYOUT_ID, revision: expectedRevision },
        data: { revision: nextLayout.revision, schemaVersion: nextLayout.version, data: nextLayout as unknown as Prisma.InputJsonValue, updatedAt: new Date() },
      });
      if (updated.count !== 1) {
        const latest = await tx.villageLayout.findUnique({ where: { id: GLOBAL_LAYOUT_ID } });
        if (latest) throw new RevisionConflict(jsonLayout(latest.data, latest.revision));
        throw new Error("village_layout_not_initialized");
      }
      await tx.villageLayoutRevision.create({
        data: {
          id: randomUUID(), layoutId: GLOBAL_LAYOUT_ID, revision: nextLayout.revision,
          schemaVersion: nextLayout.version, data: nextLayout as unknown as Prisma.InputJsonValue,
          note: note.slice(0, 240),
        },
      });
      return nextLayout;
    });
    return result;
  } catch (error) {
    await removePromotedBlobs(staged.blobUploads);
    throw error;
  }
}

export async function GET(req: Request) {
  const url = new URL(req.url);
  if (url.searchParams.get("history") === "1") {
    const denied = requireAdminGet(req);
    if (denied) return denied;
    if (!process.env.DATABASE_URL) return NextResponse.json({ versions: [] });
    try {
      const versions = await prisma.villageLayoutRevision.findMany({
        where: { layoutId: GLOBAL_LAYOUT_ID }, orderBy: { revision: "desc" }, take: 50,
        select: { id: true, revision: true, createdAt: true, data: true },
      });
      return NextResponse.json({ versions: versions.map((version: { id: string; revision: number; createdAt: Date; data: Prisma.JsonValue }) => ({
        id: version.id, revision: version.revision, createdAt: version.createdAt.toISOString(),
        size: Buffer.byteLength(JSON.stringify(version.data)),
      })) }, { headers: { "Cache-Control": "no-store, max-age=0" } });
    } catch (error) {
      console.error("[Village layout] History read failed.", error);
      return NextResponse.json({ error: "database_unavailable" }, { status: 503 });
    }
  }

  if (!process.env.DATABASE_URL && process.env.NODE_ENV !== "production") {
    return NextResponse.json(normalizeVillageLayout(fallbackLayout as Partial<VillageLayoutData>), {
      headers: { "Cache-Control": "no-store, max-age=0", "X-Village-Storage": "static-fallback" },
    });
  }
  try {
    const layout = await findOrInitializeLayout();
    return NextResponse.json(jsonLayout(layout.data, layout.revision), { headers: { "Cache-Control": "no-store, max-age=0", ETag: `"${layout.revision}"` } });
  } catch (error) {
    console.error("[Village layout] Database read failed.", error);
    return NextResponse.json({ error: "database_unavailable", message: "No se pudo leer el diseño compartido de PostgreSQL. Revisá DATABASE_URL y aplicá la migración de aldea." }, { status: 503 });
  }
}

export async function POST(req: Request) {
  const denied = requireAdmin(req);
  if (denied) return denied;
  if (!process.env.DATABASE_URL) return NextResponse.json({ error: "database_not_configured", message: "Configurá DATABASE_URL para publicar el diseño compartido en PostgreSQL." }, { status: 503 });

  const url = new URL(req.url);
  let body: Partial<VillageLayoutData>;
  if (url.searchParams.has("restore")) {
    const restoreId = url.searchParams.get("restore")!;
    const revision = await prisma.villageLayoutRevision.findFirst({ where: { id: restoreId, layoutId: GLOBAL_LAYOUT_ID } }).catch(() => null);
    if (!revision) return NextResponse.json({ error: "version_not_found" }, { status: 404 });
    body = revision.data as unknown as Partial<VillageLayoutData>;
  } else {
    const raw = await req.text();
    if (Buffer.byteLength(raw) > MAX_LAYOUT_BYTES) return NextResponse.json({ error: "layout_too_large" }, { status: 413 });
    try { body = JSON.parse(raw) as Partial<VillageLayoutData>; }
    catch { return NextResponse.json({ error: "invalid_json" }, { status: 400 }); }
  }

  const issues = validateBeforeNormalize(body);
  if (issues.length) return NextResponse.json({ error: "invalid_layout", issues }, { status: 422 });
  const expectedRevision = revisionFromRequest(req, body);
  if (expectedRevision === null) return NextResponse.json({ error: "expected_revision_required", message: "Volvé a cargar el diseño compartido antes de publicarlo." }, { status: 428 });
  if (containsLocalModelSelection(body) && !process.env.BLOB_READ_WRITE_TOKEN) {
    return NextResponse.json({ error: "blob_storage_not_configured", message: "Configurá BLOB_READ_WRITE_TOKEN para publicar modelos del catálogo local." }, { status: 503 });
  }

  try {
    const saved = await writePublishedLayout(body, expectedRevision, url.searchParams.has("restore") ? `Restauración de versión ${url.searchParams.get("restore")}` : "Publicación desde /dev/3d-assets");
    return NextResponse.json(saved, { headers: { ETag: `"${saved.revision}"` } });
  } catch (error) {
    if (error instanceof RevisionConflict) return NextResponse.json({
      error: "layout_revision_conflict", message: "Otro administrador publicó una revisión nueva. Tu borrador se conservó.",
      currentRevision: error.current.revision, currentLayout: error.current,
    }, { status: 409 });
    if (error instanceof Error && error.message === "village_layout_not_initialized") return NextResponse.json({ error: "layout_not_initialized" }, { status: 503 });
    const message = error instanceof Error ? error.message : "No se pudo publicar el diseño.";
    console.error("[Village layout] Publish failed.", error);
    return NextResponse.json({ error: "publish_failed", message }, { status: 422 });
  }
}
