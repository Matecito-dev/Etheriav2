import { prisma, Prisma } from "@etheria/database";
import { NextResponse } from "next/server";
import { requireAdmin, requireAdminGet } from "@/lib/adminAuth";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
const DECORATION_ASSETS = new Set(["barrel", "crate", "cart", "well", "house", "garden", "tree", "bush"]);

function normalizePrefabObjects(input: unknown) {
  if (!Array.isArray(input) || input.length < 1 || input.length > 100) return null;
  const ids = new Set<string>();
  const objects = [];
  for (const raw of input) {
    if (!raw || typeof raw !== "object") return null;
    const item = raw as Record<string, unknown>;
    const id = typeof item.id === "string" ? item.id.trim().slice(0, 120) : "";
    const x = Number(item.x); const z = Number(item.z); const scale = Number(item.scale); const rotation = Number(item.rotation);
    if (!id || ids.has(id) || typeof item.asset !== "string" || !DECORATION_ASSETS.has(item.asset)
      || !Number.isFinite(x) || Math.abs(x) > 1 || !Number.isFinite(z) || Math.abs(z) > 1
      || !Number.isFinite(scale) || scale < 0.25 || scale > 2.5 || !Number.isFinite(rotation)) return null;
    ids.add(id);
    objects.push({ id, asset: item.asset, x, z, scale, rotation });
  }
  return objects;
}

export async function GET(req: Request) {
  const denied = requireAdminGet(req);
  if (denied) return denied;
  if (!process.env.DATABASE_URL) return NextResponse.json({ prefabs: [] });
  try {
    const prefabs = await prisma.villagePrefab.findMany({ orderBy: { updatedAt: "desc" } });
    return NextResponse.json({ prefabs }, { headers: { "Cache-Control": "no-store, max-age=0" } });
  } catch (error) {
    console.error("[Village prefabs] Read failed.", error);
    return NextResponse.json({ error: "prefabs_unavailable" }, { status: 503 });
  }
}

export async function POST(req: Request) {
  const denied = requireAdmin(req);
  if (denied) return denied;
  if (!process.env.DATABASE_URL) return NextResponse.json({ error: "database_not_configured" }, { status: 503 });
  let body: { name?: unknown; objects?: unknown };
  try { body = await req.json() as typeof body; }
  catch { return NextResponse.json({ error: "invalid_json" }, { status: 400 }); }
  const name = typeof body.name === "string" ? body.name.trim().slice(0, 80) : "";
  if (name.length < 2) return NextResponse.json({ error: "invalid_name", message: "El nombre necesita al menos dos caracteres." }, { status: 422 });
  const objects = normalizePrefabObjects(body.objects);
  if (!objects) {
    return NextResponse.json({ error: "invalid_objects", message: "El prefab debe contener entre 1 y 100 elementos." }, { status: 422 });
  }
  const objectJson = JSON.stringify(objects);
  if (Buffer.byteLength(objectJson) > 256 * 1024) return NextResponse.json({ error: "prefab_too_large" }, { status: 413 });
  try {
    const prefab = await prisma.villagePrefab.upsert({
      where: { name },
      create: { name, objects: objects as Prisma.InputJsonValue },
      update: { objects: objects as Prisma.InputJsonValue },
    });
    return NextResponse.json(prefab, { status: 201 });
  } catch (error) {
    console.error("[Village prefabs] Save failed.", error);
    return NextResponse.json({ error: "prefab_save_failed" }, { status: 503 });
  }
}

export async function DELETE(req: Request) {
  const denied = requireAdmin(req);
  if (denied) return denied;
  if (!process.env.DATABASE_URL) return NextResponse.json({ error: "database_not_configured" }, { status: 503 });
  const id = new URL(req.url).searchParams.get("id");
  if (!id) return NextResponse.json({ error: "missing_id" }, { status: 400 });
  await prisma.villagePrefab.delete({ where: { id } }).catch(() => null);
  return NextResponse.json({ ok: true });
}
