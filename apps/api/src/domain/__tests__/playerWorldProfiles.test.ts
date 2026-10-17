import { beforeEach, describe, expect, it, vi } from "vitest";

const mockStore = vi.hoisted(() => ({
  profiles: new Map<string, any>(),
  events: new Map<string, any>(),
  lock: Promise.resolve(),
}));

vi.mock("@etheria/database", () => ({
  prisma: {
    city: {
      findFirst: vi.fn(async () => null),
    },
    playerWorldProfile: {
      findUnique: vi.fn(async ({ where }: any) => mockStore.profiles.get(`${where.userId_worldId.userId}:${where.userId_worldId.worldId}`) ?? null),
      upsert: vi.fn(async ({ where, create }: any) => {
        const key = `${where.userId_worldId.userId}:${where.userId_worldId.worldId}`;
        if (!mockStore.profiles.has(key)) {
          mockStore.profiles.set(key, {
            ...create,
            pvpWins: 0,
            updatedAt: new Date(),
          });
        }
        return mockStore.profiles.get(key);
      }),
    },
    $transaction: vi.fn(async (callback: (tx: any) => Promise<any>) => {
      let release!: () => void;
      const previous = mockStore.lock;
      mockStore.lock = new Promise<void>((resolve) => { release = resolve; });
      await previous;

      const profiles = new Map([...mockStore.profiles].map(([key, value]) => [key, { ...value }]));
      const events = new Map(mockStore.events);
      const tx = {
        playerWorldEvent: {
          create: vi.fn(async ({ data }: any) => {
            if (events.has(data.sourceKey)) throw Object.assign(new Error("duplicate event"), { code: "P2002" });
            events.set(data.sourceKey, data);
            return data;
          }),
        },
        playerWorldProfile: {
          update: vi.fn(async ({ where, data }: any) => {
            const key = `${where.userId_worldId.userId}:${where.userId_worldId.worldId}`;
            const profile = profiles.get(key);
            for (const [field, value] of Object.entries(data)) {
              if (field === "updatedAt") profile.updatedAt = value;
              else profile[field] += (value as any).increment;
            }
            return profile;
          }),
        },
      };

      try {
        const result = await callback(tx);
        mockStore.profiles = profiles;
        mockStore.events = events;
        return result;
      } finally {
        release();
      }
    }),
  },
}));

import { calculateProtectedLootAmounts, recordPlayerWorldEvents } from "../playerWorldProfiles.js";

describe("player world profiles", () => {
  beforeEach(() => {
    mockStore.profiles.clear();
    mockStore.events.clear();
    mockStore.lock = Promise.resolve();
  });

  it("records a source event and its counter once under concurrent worker retries", async () => {
    const event = {
      sourceKey: "battle-1:player-1",
      userId: "player-1",
      worldId: "world-1",
      type: "PVP_BATTLE",
      deltas: { pvpWins: 1 },
    };

    const results = await Promise.all([
      recordPlayerWorldEvents([event]),
      recordPlayerWorldEvents([event]),
    ]);

    expect(results.map((result) => result.recorded).sort()).toEqual([0, 1]);
    expect(mockStore.events.size).toBe(1);
    expect(mockStore.profiles.get("player-1:world-1").pvpWins).toBe(1);
  });

  it("rolls back every event in a batch when one source key was already committed", async () => {
    const existing = {
      sourceKey: "battle-1:player-1",
      userId: "player-1",
      worldId: "world-1",
      type: "PVP_BATTLE",
      deltas: { pvpWins: 1 },
    };
    await recordPlayerWorldEvents([existing]);

    const result = await recordPlayerWorldEvents([
      { ...existing, sourceKey: "battle-2:player-1", deltas: { pvpWins: 2 } },
      existing,
    ]);

    expect(result.duplicate).toBe(true);
    expect(mockStore.events.has("battle-2:player-1")).toBe(false);
    expect(mockStore.profiles.get("player-1:world-1").pvpWins).toBe(1);
  });

  it("keeps each resource above 20% warehouse capacity and never loots gems", () => {
    const loot = calculateProtectedLootAmounts(
      { gold: 1_000, wood: 500, stone: 200, food: 300, gems: 999 },
      {
        gold: 1_000, wood: 100, stone: 30, food: 500,
        maxGold: 1_000, maxWood: 1_000, maxStone: 100, maxFood: 1_000,
      },
      10,
    );

    expect(loot).toEqual({ gold: 800, wood: 0, stone: 10, food: 300, gems: 0 });
  });
});
