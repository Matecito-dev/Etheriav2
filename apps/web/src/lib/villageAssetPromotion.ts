import "server-only";

import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { put } from "@vercel/blob";
import { prisma } from "@etheria/database";
import type { VillageLayoutData, VillageLayoutModelSelection } from "@/lib/villageLayout";

const SOURCE_PACK_LICENSES: Record<string, { spdx: string; source: string }> = {
  "felix-medieval-voxel-assets": { spdx: "CC0-1.0", source: "https://felixstrefter.itch.io/medieval-voxel-assets" },
  "felix-dungeon-voxel-assets": { spdx: "CC0-1.0", source: "https://felixstrefter.itch.io/dungeon-voxel-assets" },
  "dhil-medieval-voxel-pack": { spdx: "CC0-1.0", source: "https://itsdhil.itch.io/medieval-voxel-pack-cc0-based" },
  "padadu-voxel-pack-06": { spdx: "CC0-1.0", source: "https://padadu.itch.io/voxel-pack-06-medieval-assets" },
  "kaykit-adventurers": { spdx: "CC0-1.0", source: "https://kaylousberg.com/game-assets/characters-adventurers" },
  "kenney-fantasy-town": { spdx: "CC0-1.0", source: "https://kenney.nl/assets/fantasy-town-kit" },
  "shorepine-kenney": { spdx: "CC0-1.0", source: "https://kenney.nl/assets" },
  "eturner58-game-assets": { spdx: "CC0-1.0", source: "https://kenney.nl/assets" },
  "quaternius-freemodels": { spdx: "CC0-1.0", source: "https://quaternius.com/faq.html" },
  "quaternius-rpg-character-pack": { spdx: "CC0-1.0", source: "https://quaternius.com/packs/rpgcharacters.html" },
};

const RUNTIME_LICENSES: Array<{ prefix: string; spdx: string; source: string }> = [
  { prefix: "kaykit-medieval-hex/", spdx: "CC0-1.0", source: "https://kaylousberg.com/game-assets/medieval-hexagon" },
  { prefix: "kaykit-adventurers/", spdx: "CC0-1.0", source: "https://kaylousberg.com/game-assets/characters-adventurers" },
  { prefix: "quaternius-medieval-modular/", spdx: "CC0-1.0", source: "https://quaternius.com/packs/medievalvillagemegakit.html" },
  { prefix: "quaternius-stylized-nature/", spdx: "CC0-1.0", source: "https://quaternius.com/packs/stylizednaturemegakit.html" },
];

const SOURCE_PACKS = new Set([
  "kaykit-adventurers",
  "kaykit-environments",
  "kenney-fantasy-town",
  "shorepine-kenney",
  "eturner58-game-assets",
  "quaternius-freemodels",
  "quaternius-rpg-character-pack",
]);

type PromotedAsset = {
  id: string;
  url: string;
  resourceBaseUrl: string;
  format: string;
  checksum: string;
  license: string;
  dependencies: string[];
  metadata: Record<string, unknown>;
};

function hash(value: Buffer | string) {
  return createHash("sha256").update(value).digest("hex");
}

type SelectionEntry = { key: string; race?: string; selection: VillageLayoutModelSelection; set: (value: VillageLayoutModelSelection) => void };

function selectionEntries(layout: VillageLayoutData): SelectionEntry[] {
  const entries: SelectionEntry[] = [];
  for (const [tileKey, selection] of Object.entries(layout.modelSelections ?? {})) {
    entries.push({ key: `model:${tileKey}`, selection, set: (value) => { layout.modelSelections![tileKey] = value; } });
  }
  for (const [tileKey, levels] of Object.entries(layout.modelSelectionsByLevel ?? {})) {
    for (const [tier, selection] of Object.entries(levels)) {
      entries.push({ key: `tier:${tileKey}:${tier}`, selection, set: (value) => { layout.modelSelectionsByLevel![tileKey]![tier] = value; } });
    }
  }
  for (const [race, selections] of Object.entries(layout.modelSelectionsByRace ?? {})) {
    for (const [tileKey, selection] of Object.entries(selections)) {
      entries.push({ key: `race:${race}:${tileKey}`, race, selection, set: (value) => { layout.modelSelectionsByRace![race]![tileKey] = value; } });
    }
  }
  for (const [race, buildings] of Object.entries(layout.modelSelectionsByRaceAndLevel ?? {})) {
    for (const [tileKey, levels] of Object.entries(buildings)) {
      for (const [tier, selection] of Object.entries(levels)) {
        entries.push({ key: `race-tier:${race}:${tileKey}:${tier}`, race, selection, set: (value) => { layout.modelSelectionsByRaceAndLevel![race]![tileKey]![tier] = value; } });
      }
    }
  }
  for (const building of layout.editor?.virtualBuildings ?? []) {
    if (building.modelSelection) entries.push({ key: `virtual:${building.id}`, selection: building.modelSelection, set: (value) => { building.modelSelection = value; } });
  }
  return entries;
}

function safeRelativePath(value: string) {
  const normalized = value.replace(/\\/g, "/").replace(/^\/+/, "");
  if (!normalized || normalized.split("/").some((part) => part === ".." || part === ".") || normalized.includes("\0")) {
    throw new Error("La ruta del modelo no es válida.");
  }
  return normalized;
}

async function collectGltfFiles(modelPath: string, sourceRoot: string, relativeModelPath: string) {
  const files = new Map<string, Buffer>();
  const model = await readFile(modelPath);
  files.set(relativeModelPath, model);
  if (path.extname(modelPath).toLowerCase() !== ".gltf") return files;

  let document: { buffers?: Array<{ uri?: string }>; images?: Array<{ uri?: string }> };
  try { document = JSON.parse(model.toString("utf8")) as typeof document; }
  catch { throw new Error(`El GLTF ${path.basename(modelPath)} no contiene JSON válido.`); }
  for (const uri of [...(document.buffers ?? []), ...(document.images ?? [])].map((item) => item.uri).filter((value): value is string => Boolean(value))) {
    if (/^data:/i.test(uri)) continue;
    if (/^(https?:|blob:|\/\/)/i.test(uri)) throw new Error(`El GLTF contiene una dependencia remota que no se puede publicar: ${uri}`);
    let decoded: string;
    try { decoded = decodeURIComponent(uri); } catch { throw new Error(`Dependencia GLTF inválida: ${uri}`); }
    const joined = path.posix.normalize(path.posix.join(path.posix.dirname(relativeModelPath), decoded.replace(/\\/g, "/")));
    if (joined === ".." || joined.startsWith("../") || path.posix.isAbsolute(joined)) throw new Error("El modelo intenta cargar un archivo fuera del pack autorizado.");
    const dependencyRelative = safeRelativePath(joined);
    const dependencyPath = path.resolve(sourceRoot, ...dependencyRelative.split("/"));
    const relativeToRoot = path.relative(path.resolve(sourceRoot), dependencyPath);
    if (relativeToRoot.startsWith("..") || path.isAbsolute(relativeToRoot)) throw new Error("El modelo intenta cargar un archivo fuera del pack autorizado.");
    const details = await stat(dependencyPath).catch(() => null);
    if (!details?.isFile() || details.size > 64 * 1024 * 1024) throw new Error(`Falta una dependencia o supera 64 MB: ${dependencyRelative}`);
    files.set(dependencyRelative, await readFile(dependencyPath));
  }
  return files;
}

async function uploadSourceModel(selection: VillageLayoutModelSelection, blobUploads: string[]): Promise<{ selection: VillageLayoutModelSelection; asset: PromotedAsset }> {
  const match = /^source:([^/]+)\/(.+)$/i.exec(selection.assetId);
  if (!match || !SOURCE_PACKS.has(match[1])) throw new Error(`No se reconoce el origen del asset ${selection.name}.`);
  const [, packId, rawRelativePath] = match;
  const license = SOURCE_PACK_LICENSES[packId];
  if (!license) throw new Error(`No se publica ${selection.name}: el pack ${packId} todavía no tiene una licencia verificada para Etheria.`);
  const relativeModelPath = safeRelativePath(rawRelativePath);
  if (packId === "eturner58-game-assets" && !relativeModelPath.toLowerCase().startsWith("kenney/3d assets/")) {
    throw new Error(`No se publica ${selection.name}: este catálogo agregado solo permite promover los modelos 3D CC0 de Kenney.`);
  }
  const sourceRoot = path.resolve(process.cwd(), "..", "..", "asset-library", "source-packs", packId);
  const modelPath = path.resolve(sourceRoot, ...relativeModelPath.split("/"));
  const relativeToRoot = path.relative(sourceRoot, modelPath);
  if (relativeToRoot.startsWith("..") || path.isAbsolute(relativeToRoot)) throw new Error("El modelo solicitado sale del pack autorizado.");
  const sourceFiles = await collectGltfFiles(modelPath, sourceRoot, relativeModelPath);
  const totalBytes = [...sourceFiles.values()].reduce((total, file) => total + file.byteLength, 0);
  if (totalBytes > 128 * 1024 * 1024) throw new Error(`${selection.name} y sus dependencias superan el límite de publicación de 128 MB.`);

  const contentHash = hash([...sourceFiles.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([name, contents]) => `${name}\0${hash(contents)}`).join("\n"));
  const assetId = `village-${contentHash.slice(0, 40)}`;
  const tempRoot = await mkdtemp(path.join(os.tmpdir(), "etheria-village-"));
  try {
    for (const [relativePath, contents] of sourceFiles) {
      const destination = path.join(tempRoot, "source", ...relativePath.split("/"));
      await mkdir(path.dirname(destination), { recursive: true });
      await writeFile(destination, contents);
    }
    const optimizedPath = path.join(tempRoot, "model.glb");
    const cliPath = path.join(process.cwd(), "node_modules", "@gltf-transform", "cli", "bin", "cli.js");
    execFileSync(process.execPath, [
      cliPath, "optimize", path.join(tempRoot, "source", ...relativeModelPath.split("/")), optimizedPath,
      "--compress", "false", "--flatten", "false", "--instance", "false", "--join", "false",
      "--palette", "false", "--simplify", "false", "--texture-compress", "webp", "--resample", "false",
    ], { cwd: process.cwd(), stdio: "pipe", timeout: 45_000, maxBuffer: 4 * 1024 * 1024 });
    execFileSync(process.execPath, [cliPath, "validate", optimizedPath], { cwd: process.cwd(), stdio: "pipe", timeout: 20_000, maxBuffer: 2 * 1024 * 1024 });
    const optimized = await readFile(optimizedPath);
    const optimizedHash = hash(optimized);
    const storagePrefix = `etheria-village/${assetId}`;
    const uploaded = await put(`${storagePrefix}/model.glb`, optimized, { access: "public", addRandomSuffix: true, allowOverwrite: false, contentType: "model/gltf-binary" });
    blobUploads.push(uploaded.url);
    const licenseText = `Etheria asset license record\nAsset: ${selection.name}\nSPDX: ${license.spdx}\nSource: ${license.source}\n\nThe source pack publishes these assets under ${license.spdx}. The model was converted to GLB and its textures may have been recompressed to WebP.\n`;
    const licenseObject = await put(`${storagePrefix}/LICENSE.txt`, licenseText, { access: "public", addRandomSuffix: true, allowOverwrite: false, contentType: "text/plain; charset=utf-8" });
    blobUploads.push(licenseObject.url);
    const asset: PromotedAsset = {
      id: assetId,
      url: uploaded.url,
      resourceBaseUrl: `${uploaded.url.slice(0, uploaded.url.lastIndexOf("/"))}/`,
      format: "GLB",
      checksum: optimizedHash,
      license: license.spdx,
      dependencies: [...sourceFiles.keys()].filter((file) => file !== relativeModelPath),
      metadata: { name: selection.name, sourcePack: packId, sourcePath: relativeModelPath, sourceUrl: license.source, licenseUrl: licenseObject.url, sourceChecksum: contentHash, dependencyChecksums: Object.fromEntries([...sourceFiles].filter(([file]) => file !== relativeModelPath).map(([file, contents]) => [file, hash(contents)])), optimizedBytes: optimized.byteLength },
    };
    return { asset, selection: { ...selection, assetId, url: uploaded.url, resourceBaseUrl: asset.resourceBaseUrl, format: "GLB", origin: "En juego" } };
  } finally {
    await rm(tempRoot, { recursive: true, force: true });
  }
}

function runtimeLicense(relativePath: string) {
  return RUNTIME_LICENSES.find((entry) => relativePath.startsWith(entry.prefix));
}

async function registerRuntimeAsset(selection: VillageLayoutModelSelection): Promise<{ selection: VillageLayoutModelSelection; asset: PromotedAsset }> {
  const match = /^runtime:etheria-village\/(.+)$/i.exec(selection.assetId);
  const urlMatch = /^\/assets\/village\/(.+)$/i.exec(selection.url);
  const relativePath = safeRelativePath(match?.[1] ?? urlMatch?.[1] ?? "");
  const license = runtimeLicense(relativePath);
  if (!license) throw new Error(`El asset ${selection.name} no tiene una licencia verificada en el manifiesto de runtime.`);
  const filePath = path.resolve(process.cwd(), "public", "assets", "village", ...relativePath.split("/"));
  const root = path.resolve(process.cwd(), "public", "assets", "village");
  const relativeToRoot = path.relative(root, filePath);
  if (relativeToRoot.startsWith("..") || path.isAbsolute(relativeToRoot)) throw new Error("El modelo solicitado sale de la carpeta de assets de runtime.");
  const files = await collectGltfFiles(filePath, root, relativePath).catch(() => null);
  if (!files) throw new Error(`No se encontró el modelo de runtime ${selection.name} o falta alguna dependencia.`);
  const file = files.get(relativePath)!;
  const checksum = hash(file);
  const assetId = `village-${checksum.slice(0, 40)}`;
  const asset: PromotedAsset = {
    id: assetId,
    url: `/assets/village/${relativePath}`,
    resourceBaseUrl: selection.resourceBaseUrl,
    format: selection.format,
    checksum,
    license: license.spdx,
    dependencies: [...files.keys()].filter((fileName) => fileName !== relativePath),
    metadata: { name: selection.name, sourcePath: relativePath, sourceUrl: license.source, dependencyChecksums: Object.fromEntries([...files].filter(([fileName]) => fileName !== relativePath).map(([fileName, contents]) => [fileName, hash(contents)])) },
  };
  return { asset, selection: { ...selection, assetId, url: asset.url, origin: "En juego" } };
}

export async function promoteVillageLayoutAssets(layout: VillageLayoutData) {
  const blobUploads: string[] = [];
  const assets = new Map<string, PromotedAsset>();
  try {
    for (const entry of selectionEntries(layout)) {
      if (entry.selection.origin === "Pack local") {
        const promoted = await uploadSourceModel(entry.selection, blobUploads);
        entry.set(promoted.selection);
        recordPromotedAsset(assets, promoted.asset, entry);
        continue;
      }
      if (entry.selection.url.startsWith("/assets/village/")) {
        const promoted = await registerRuntimeAsset(entry.selection);
        entry.set(promoted.selection);
        recordPromotedAsset(assets, promoted.asset, entry);
      } else if (entry.selection.assetId.startsWith("village-") && /^https:\/\//.test(entry.selection.url)) {
        const registered = await prisma.villageAsset.findUnique({ where: { id: entry.selection.assetId } });
        if (!registered || registered.url !== entry.selection.url || !registered.license || registered.format !== entry.selection.format) {
          throw new Error(`El asset ${entry.selection.name} no existe en el manifiesto publicado de PostgreSQL.`);
        }
        const asset: PromotedAsset = {
          id: registered.id, url: registered.url, resourceBaseUrl: registered.resourceBaseUrl, format: registered.format,
          checksum: registered.checksum, license: registered.license, dependencies: registered.dependencies as string[],
          metadata: registered.metadata as Record<string, unknown>,
        };
        recordPromotedAsset(assets, asset, entry);
      } else {
        throw new Error(`La selección ${entry.selection.name} no apunta a un asset publicado ni a un archivo del juego.`);
      }
    }
    return { layout, assets: [...assets.values()], blobUploads };
  } catch (error) {
    const { del } = await import("@vercel/blob");
    await del(blobUploads).catch(() => undefined);
    throw error;
  }
}

function recordPromotedAsset(assets: Map<string, PromotedAsset>, asset: PromotedAsset, entry: SelectionEntry) {
  const previous = assets.get(asset.id);
  const previousMetadata = previous?.metadata ?? asset.metadata;
  const previousVariants = Array.isArray(previousMetadata.raceVariants) ? previousMetadata.raceVariants as string[] : [];
  const nextVariants = entry.race ? [...new Set([...previousVariants, entry.race])] : previousVariants;
  assets.set(asset.id, {
    ...asset,
    metadata: { ...asset.metadata, raceVariants: nextVariants, usedBy: [...new Set([...(Array.isArray(previousMetadata.usedBy) ? previousMetadata.usedBy as string[] : []), entry.key])] },
  });
}

export async function removePromotedBlobs(urls: string[]) {
  if (!urls.length) return;
  const { del } = await import("@vercel/blob");
  try {
    const assets = await prisma.villageAsset.findMany({ select: { url: true, metadata: true } });
    const inUse = new Set<string>();
    for (const asset of assets) {
      inUse.add(asset.url);
      const licenseUrl = (asset.metadata as Record<string, unknown> | null)?.licenseUrl;
      if (typeof licenseUrl === "string") inUse.add(licenseUrl);
    }
    const unused = urls.filter((url) => !inUse.has(url));
    if (unused.length) await del(unused);
  } catch (error) {
    console.error("[Village assets] Could not clean up staged blobs.", error);
  }
}
