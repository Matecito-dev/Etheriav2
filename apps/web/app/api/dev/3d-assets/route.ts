import { readFile, readdir, realpath, stat } from "node:fs/promises";
import path from "node:path";
import { NextResponse } from "next/server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

const MODEL_EXTENSIONS = new Set([".glb", ".gltf", ".fbx", ".obj"]);
const SOURCE_PACKS = [
  { id: "felix-medieval-voxel-assets", label: "Felix Strefter · Medieval Voxel Assets" },
  { id: "felix-dungeon-voxel-assets", label: "Felix Strefter · Dungeon Voxel Assets" },
  { id: "dhil-medieval-voxel-pack", label: "Dhil · Medieval Voxel Pack" },
  { id: "padadu-voxel-pack-06", label: "padadu · Voxel Pack 06" },
  { id: "kaykit-adventurers", label: "KayKit Adventurers" },
  { id: "kaykit-environments", label: "KayKit Environments" },
  { id: "kenney-fantasy-town", label: "Kenney Fantasy Town" },
  { id: "shorepine-kenney", label: "Kenney · biblioteca 3D completa" },
  { id: "eturner58-game-assets", label: "Kenney · modelos 3D agregados" },
  { id: "quaternius-freemodels", label: "Quaternius Free Models" },
  { id: "quaternius-rpg-character-pack", label: "Quaternius RPG Characters" },
] as const;

type AssetCategory = "Personajes" | "Edificios" | "Naturaleza" | "Terreno" | "Objetos";
type AssetOrigin = "En juego" | "Pack local";

type CatalogAsset = {
  id: string;
  name: string;
  category: AssetCategory;
  format: string;
  collection: string;
  origin: AssetOrigin;
  url: string;
  materialUrl?: string;
  resourceBaseUrl: string;
  relativePath: string;
};

let catalogCache: Promise<CatalogAsset[]> | undefined;

function encodePathSegments(value: string) {
  return value.split("/").map(encodeURIComponent).join("/");
}

function localFileUrl(fileKey: string) {
  return `/api/dev/3d-assets?file=${encodePathSegments(fileKey)}`;
}

function contentType(extension: string) {
  switch (extension.toLowerCase()) {
    case ".glb": return "model/gltf-binary";
    case ".gltf": return "model/gltf+json";
    case ".obj":
    case ".mtl": return "text/plain; charset=utf-8";
    case ".png": return "image/png";
    case ".jpg":
    case ".jpeg": return "image/jpeg";
    case ".webp": return "image/webp";
    case ".ktx2": return "image/ktx2";
    default: return "application/octet-stream";
  }
}

function classify(relativePath: string, packId: string): AssetCategory {
  const value = `${packId}/${relativePath}`.toLowerCase().replace(/[_-]+/g, " ");
  const filename = path.posix.basename(relativePath).replace(/\.(glb|gltf|fbx|obj)$/i, "").toLowerCase().replace(/[_-]+/g, " ");
  if (/\b(arrow|axe|crossbow|dagger|mug|quiver|shield|smokebomb|spellbook|staff|sword|wand)\b/.test(filename)
    || /only weapons/.test(value)) return "Objetos";
  if (/\/characters?\/|\b(character|humanoid|knight|barbarian|warrior|soldier|adventurer|archer)\b/.test(value)
    || /\b(barbarian|knight|mage|rogue)\b/.test(filename)) return "Personajes";
  if (/building|house|castle|barrack|blacksmith|church|tower|market|mill|tavern|windmill|archery range/.test(value)) return "Edificios";
  if (/nature|forest|tree|bush|grass|plant|rock|flower|shrub/.test(value)) return "Naturaleza";
  if (/terrain|tile|ground|floor|wall|fence|bridge|river|water|coast|road|path/.test(value)) return "Terreno";
  if (packId === "quaternius-rpg-character-pack") return "Personajes";
  return "Objetos";
}

function displayName(filename: string) {
  return filename
    .replace(/\.(glb|gltf|fbx|obj)$/i, "")
    .replace(/([a-z])([A-Z])/g, "$1 $2")
    .replace(/[_.-]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

async function collectModels(directory: string, root: string, namespace: "runtime" | "source", packId: string, collection: string): Promise<CatalogAsset[]> {
  const entries = await readdir(directory, { withFileTypes: true }).catch(() => []);
  const names = new Set(entries.filter((entry) => entry.isFile()).map((entry) => entry.name.toLowerCase()));
  const items: CatalogAsset[] = [];

  for (const entry of entries) {
    const fullPath = path.join(directory, entry.name);
    if (entry.isDirectory()) {
      items.push(...await collectModels(fullPath, root, namespace, packId, collection));
      continue;
    }
    if (!entry.isFile()) continue;
    const extension = path.extname(entry.name).toLowerCase();
    if (!MODEL_EXTENSIONS.has(extension)) continue;

    const relativePath = path.relative(root, fullPath).split(path.sep).join("/");
    const resourceDirectory = path.posix.dirname(relativePath);
    const modelUrl = namespace === "runtime"
      ? `/assets/village/${encodePathSegments(relativePath)}`
      : fileUrlForSource(packId, relativePath);
    const resourceBaseUrl = namespace === "runtime"
      ? `/assets/village/${resourceDirectory === "." ? "" : `${encodePathSegments(resourceDirectory)}/`}`
      : localFileUrl(`${namespace}/${packId}/${resourceDirectory === "." ? "" : `${resourceDirectory}/`}`);
    const materialFilename = `${path.basename(entry.name, extension)}.mtl`.toLowerCase();
    const materialEntry = extension === ".obj" && names.has(materialFilename)
      ? entries.find((candidate) => candidate.isFile() && candidate.name.toLowerCase() === materialFilename)
      : undefined;
    const materialPath = materialEntry ? path.relative(root, path.join(directory, materialEntry.name)).split(path.sep).join("/") : null;

    items.push({
      id: `${namespace}:${packId}/${relativePath}`,
      name: displayName(entry.name),
      category: classify(relativePath, packId),
      format: extension.slice(1).toUpperCase(),
      collection,
      origin: namespace === "runtime" ? "En juego" : "Pack local",
      url: modelUrl,
      resourceBaseUrl,
      materialUrl: materialPath
        ? fileUrlForSource(packId, materialPath)
        : undefined,
      relativePath,
    });
  }

  return items;
}

function fileUrlForSource(packId: string, relativePath: string) {
  return localFileUrl(`source/${packId}/${relativePath}`);
}

async function serveLocalFile(fileKey: string) {
  const [namespace, packId, ...relativeSegments] = fileKey.split("/").filter(Boolean);
  let root: string;
  let segments = relativeSegments;

  if (namespace === "source" && packId && SOURCE_PACKS.some((pack) => pack.id === packId)) {
    root = path.resolve(process.cwd(), "..", "..", "asset-library", "source-packs", packId);
  } else if (namespace === "runtime") {
    root = path.join(process.cwd(), "public", "assets", "village");
    segments = [packId, ...relativeSegments].filter((segment): segment is string => Boolean(segment));
  } else {
    return new Response(null, { status: 404 });
  }

  const requestedPath = path.resolve(root, ...segments);
  const extension = path.extname(requestedPath).toLowerCase();
  const allowedExtensions = new Set([...MODEL_EXTENSIONS, ".mtl", ".bin", ".png", ".jpg", ".jpeg", ".webp", ".tga", ".dds", ".ktx2", ".basis"]);
  if (!allowedExtensions.has(extension)) return new Response(null, { status: 404 });

  try {
    const [rootRealPath, fileRealPath] = await Promise.all([realpath(root), realpath(requestedPath)]);
    const relative = path.relative(rootRealPath, fileRealPath);
    if (!relative || relative.startsWith("..") || path.isAbsolute(relative)) return new Response(null, { status: 404 });
    const details = await stat(fileRealPath);
    if (!details.isFile()) return new Response(null, { status: 404 });
    const contents = await readFile(fileRealPath);
    return new Response(contents, {
      headers: {
        "Content-Type": contentType(extension),
        "Content-Length": String(contents.byteLength),
        "Cache-Control": "public, max-age=3600",
        "X-Content-Type-Options": "nosniff",
      },
    });
  } catch {
    return new Response(null, { status: 404 });
  }
}

async function buildCatalog() {
  const runtimeRoot = path.join(process.cwd(), "public", "assets", "village");
  const sourceRoot = path.resolve(process.cwd(), "..", "..", "asset-library", "source-packs");
  const runtimeAssets = await collectModels(runtimeRoot, runtimeRoot, "runtime", "etheria-village", "Assets del juego");
  const sourceAssets = (await Promise.all(SOURCE_PACKS.map(async (pack) =>
    collectModels(path.join(sourceRoot, pack.id), path.join(sourceRoot, pack.id), "source", pack.id, pack.label),
  ))).flat();

  const categoryOrder: Record<AssetCategory, number> = {
    Personajes: 0,
    Edificios: 1,
    Naturaleza: 2,
    Terreno: 3,
    Objetos: 4,
  };
  return [...runtimeAssets, ...sourceAssets].sort((a, b) => {
    if (a.origin !== b.origin) return a.origin === "En juego" ? -1 : 1;
    return categoryOrder[a.category] - categoryOrder[b.category]
      || a.collection.localeCompare(b.collection)
      || a.name.localeCompare(b.name)
      || a.format.localeCompare(b.format);
  });
}

export async function GET(request: Request) {
  if (process.env.NODE_ENV === "production") return new Response(null, { status: 404 });
  const fileKey = new URL(request.url).searchParams.get("file");
  if (fileKey) return serveLocalFile(fileKey);
  catalogCache ??= buildCatalog();
  try {
    const assets = await catalogCache;
    return NextResponse.json({ assets }, { headers: { "Cache-Control": "no-store, max-age=0" } });
  } catch (error) {
    catalogCache = undefined;
    console.error("[3D asset catalog] Could not scan local models.", error);
    return NextResponse.json({ error: "No se pudo leer la biblioteca local de modelos." }, { status: 500 });
  }
}
