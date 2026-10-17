export type RealtimeSubscriptionScope = {
  userId: string;
  cityIds: ReadonlySet<string>;
  worldIds: ReadonlySet<string>;
  allianceIds: ReadonlySet<string>;
};

/** Pure channel authorization shared by the gateway and its security tests. */
export function canSubscribeRealtimeChannel(scope: RealtimeSubscriptionScope, channel: string): boolean {
  if (!channel || channel.length > 180) return false;
  const parts = channel.split(":");
  if (parts[0] === "user" && parts.length === 2) return parts[1] === scope.userId;
  if (parts[0] === "city" && parts.length === 2) return scope.cityIds.has(parts[1]);
  if (parts[0] === "world" && parts.length === 2) return scope.worldIds.has(parts[1]);
  if (parts[0] === "alliance" && parts.length === 2) return scope.allianceIds.has(parts[1]);
  if (parts[0] !== "chat" || parts.length !== 3) return false;

  const [, kind, id] = parts;
  if (kind === "GLOBAL") return scope.worldIds.has(id);
  if (kind === "ALLIANCE") return scope.allianceIds.has(id);
  // Private chat outbox events target the sender/recipient user IDs directly.
  // There is no safe client-selected private room identifier in the current model.
  return false;
}
