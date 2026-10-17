import { prisma } from "@etheria/database";

const processOwnerId = `${process.pid}:${crypto.randomUUID()}`;

/** Acquire or renew a short PostgreSQL lease. A missing row means another process owns it. */
export async function acquireWorkerLease(name: string, leaseMs = 15_000): Promise<boolean> {
  const now = new Date();
  const expiresAt = new Date(now.getTime() + Math.max(1_000, leaseMs));
  const rows = await (prisma as any).$queryRaw`
    INSERT INTO "game_worker_leases" ("name", "ownerId", "expiresAt", "updatedAt")
    VALUES (${name}, ${processOwnerId}, ${expiresAt}, ${now})
    ON CONFLICT ("name") DO UPDATE
      SET "ownerId" = EXCLUDED."ownerId", "expiresAt" = EXCLUDED."expiresAt", "updatedAt" = EXCLUDED."updatedAt"
      WHERE "game_worker_leases"."expiresAt" <= ${now}
         OR "game_worker_leases"."ownerId" = ${processOwnerId}
    RETURNING "name"
  ` as Array<{ name: string }>;
  return rows.length > 0;
}

export async function releaseWorkerLease(name: string): Promise<void> {
  await (prisma as any).$executeRaw`
    UPDATE "game_worker_leases"
       SET "expiresAt" = CURRENT_TIMESTAMP, "updatedAt" = CURRENT_TIMESTAMP
     WHERE "name" = ${name} AND "ownerId" = ${processOwnerId}
  `;
}

export async function withWorkerLease<T>(name: string, work: () => Promise<T>, leaseMs = 15_000): Promise<T | null> {
  if (!(await acquireWorkerLease(name, leaseMs))) return null;
  try {
    return await work();
  } finally {
    await releaseWorkerLease(name).catch((error) => console.warn(`[worker-lease] release ${name} failed:`, error));
  }
}
