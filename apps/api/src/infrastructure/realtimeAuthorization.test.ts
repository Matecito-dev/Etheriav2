import { describe, expect, it } from "vitest";
import { canSubscribeRealtimeChannel } from "./realtimeAuthorization.js";

const scope = {
  userId: "user-a",
  cityIds: new Set(["city-a"]),
  worldIds: new Set(["world-a"]),
  allianceIds: new Set(["alliance-a"]),
};

describe("realtime subscription authorization", () => {
  it("allows only owned user, city, world, and alliance scopes", () => {
    expect(canSubscribeRealtimeChannel(scope, "user:user-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "city:city-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "world:world-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "alliance:alliance-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "user:user-b")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "city:city-b")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "world:world-b")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "alliance:alliance-b")).toBe(false);
  });

  it("allows same-world and member alliance chat only", () => {
    expect(canSubscribeRealtimeChannel(scope, "chat:GLOBAL:world-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "chat:GLOBAL:world-b")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "chat:ALLIANCE:alliance-a")).toBe(true);
    expect(canSubscribeRealtimeChannel(scope, "chat:ALLIANCE:alliance-b")).toBe(false);
  });

  it("denies private chat and unexplored region subscriptions", () => {
    // Private messages are delivered through recipient-targeted user events,
    // never through a room guessed from a world or user ID.
    expect(canSubscribeRealtimeChannel(scope, "chat:PRIVATE:world-a")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "chat:PRIVATE:user-a")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "region:world-a:1,2")).toBe(false);
  });

  it("rejects malformed or oversized channels", () => {
    expect(canSubscribeRealtimeChannel(scope, "")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, "chat:GLOBAL")).toBe(false);
    expect(canSubscribeRealtimeChannel(scope, `world:${"a".repeat(180)}`)).toBe(false);
  });
});
