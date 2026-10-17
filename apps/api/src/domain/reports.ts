import type { GameReportType } from "@etheria/shared";
import { db, COLLECTIONS } from "../infrastructure/matecito.js";
import { mergeRecordByLogicalId } from "../infrastructure/matecitoRecord.js";
import { prisma } from "@etheria/database";
import { enqueueRealtimeEventTx } from "../infrastructure/realtimeOutbox.js";

const genId = () => crypto.randomUUID();

export async function createGameReport(input: {
  type: GameReportType;
  userId: string;
  cityId?: string | null;
  title: string;
  summary: string;
  payload?: Record<string, unknown>;
}) {
  const now = new Date().toISOString();
  const report = {
    id: genId(),
    type: input.type,
    userId: input.userId,
    cityId: input.cityId ?? null,
    title: input.title,
    summary: input.summary,
    payload: input.payload ?? {},
    readAt: null,
    createdAt: now,
  };
  const city = report.cityId ? await prisma.city.findUnique({ where: { id: report.cityId }, select: { worldId: true } }) : null;
  await prisma.$transaction(async (tx) => {
    await tx.gameReport.create({ data: { ...report, createdAt: new Date(now) } as any });
    await enqueueRealtimeEventTx(tx, {
      sourceKey: `game-report-created:${report.id}`,
      type: "BATTLE_REPORT_CREATED",
      worldId: city?.worldId ?? null,
      cityId: report.cityId,
      targetUserIds: [report.userId],
      payload: { reportId: report.id, reportType: report.type, title: report.title, summary: report.summary, createdAt: now },
    });
  });
  return report;
}

export async function listGameReports(userId: string, type?: string | null) {
  let query = db.from(COLLECTIONS.GAME_REPORTS).eq("userId", userId).limit(100);
  if (type) query = query.eq("type", type);
  const res = await query.get() as any;
  return (res.data ?? []).sort((a: any, b: any) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
}

export async function markGameReportRead(userId: string, reportId: string) {
  const reportRes = await db.from(COLLECTIONS.GAME_REPORTS).eq("id", reportId).getFirst() as any;
  const report = reportRes.data;
  if (!report || report.userId !== userId) return false;
  await mergeRecordByLogicalId(COLLECTIONS.GAME_REPORTS, reportId, { readAt: new Date().toISOString() });
  return true;
}
