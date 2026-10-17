import { prisma } from "@etheria/database";
import { NextResponse } from "next/server";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  if (!process.env.DATABASE_URL) return NextResponse.json({ assets: [] }, { headers: { "Cache-Control": "public, max-age=60" } });
  const assetId = new URL(request.url).searchParams.get("id");
  try {
    if (assetId) {
      const asset = await prisma.villageAsset.findUnique({ where: { id: assetId } });
      if (!asset) return NextResponse.json({ error: "asset_not_found" }, { status: 404 });
      return NextResponse.json(asset, { headers: { "Cache-Control": "public, max-age=300, stale-while-revalidate=3600" } });
    }
    const assets = await prisma.villageAsset.findMany({ orderBy: { createdAt: "asc" } });
    return NextResponse.json({ assets }, { headers: { "Cache-Control": "public, max-age=60, stale-while-revalidate=300" } });
  } catch (error) {
    console.error("[Village assets] Manifest read failed.", error);
    return NextResponse.json({ error: "asset_manifest_unavailable" }, { status: 503 });
  }
}
