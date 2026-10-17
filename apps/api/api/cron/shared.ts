export type CronRequest = { headers: Record<string, string | string[] | undefined> };
export type CronResponse = { status: (code: number) => { json: (body: unknown) => void } };

export function isCronAuthorized(req: CronRequest) {
  const secret = process.env.CRON_SECRET?.trim();
  if (!secret) return false;
  const authorization = req.headers.authorization ?? req.headers.Authorization;
  return typeof authorization === "string" && authorization === `Bearer ${secret}`;
}
