import { db, COLLECTIONS } from "../infrastructure/matecito.js";
import { prisma } from "@etheria/database";
import { enqueueRealtimeEventTx } from "../infrastructure/realtimeOutbox.js";
import { calculateTravelTimeWithMultiplier } from "./battles.js";
import { getWorldConfig } from "./worldConfig.js";
import { calculateWorldMovementTerrainProfile } from "./worldMovementTerrain.js";
import { canAfford, subtractResources } from "./resources.js";
import type { Resources } from "@etheria/shared";
import { createGameReport } from "./reports.js";
import { advanceQuest } from "./quests.js";

function readNumber(name: string, fallback: number) {
  const value = Number(process.env[name] ?? fallback);
  return Number.isFinite(value) ? value : fallback;
}

export class TradeActionError extends Error {
  constructor(public message: string, public status: number = 400) {
    super(message);
  }
}

export async function sendResourcesAction(input: {
  senderCityId: string;
  recipientCityId: string;
  resources: Resources;
  actor: { type: "human" | "bot"; botId?: string };
}) {
  const { senderCityId, recipientCityId, resources, actor } = input;

  if (senderCityId === recipientCityId) {
    throw new TradeActionError("Cannot send resources to the same city");
  }

  // 1. Load cities
  const [senderRes, recipientRes] = await Promise.all([
    db.from(COLLECTIONS.CITIES).eq("id", senderCityId).getFirst(),
    db.from(COLLECTIONS.CITIES).eq("id", recipientCityId).getFirst(),
  ]);

  const sender = (senderRes as any).data;
  const recipient = (recipientRes as any).data;

  if (!sender) throw new TradeActionError("Sender city not found", 404);
  if (!recipient) throw new TradeActionError("Recipient city not found", 404);
  if ((sender.worldId ?? "default") !== (recipient.worldId ?? "default")) {
    throw new TradeActionError("Caravans must stay within the same world", 400);
  }

  // 2. Check if they have MARKET building
  const senderBuildingsRes = await db.from(COLLECTIONS.BUILDINGS).eq("cityId", senderCityId).eq("type", "MARKET").getFirst();
  if (!(senderBuildingsRes as any).data) {
    throw new TradeActionError("Sender city needs a Market to send resources", 403);
  }

  // Recipient also needs a market to receive
  const recipientBuildingsRes = await db.from(COLLECTIONS.BUILDINGS).eq("cityId", recipientCityId).eq("type", "MARKET").getFirst();
  if (!(recipientBuildingsRes as any).data) {
    throw new TradeActionError("Recipient city needs a Market to receive resources", 403);
  }

  // 3. Validate the resource snapshot; commit its debit and caravan together below.
  const senderCurrentResources = {
    gold: sender.gold,
    wood: sender.wood,
    stone: sender.stone,
    food: sender.food,
    gems: sender.gems,
  };

  if (!canAfford(senderCurrentResources, resources)) {
    throw new TradeActionError("Not enough resources to send", 400);
  }

  const now = new Date();

  // 4. Calculate travel time (fixed speed for merchants)
  const merchantSpeed = readNumber("TRADE_MERCHANT_SPEED", 200);
  const world = await getWorldConfig(sender.worldId ?? "default");
  const terrainProfile = await calculateWorldMovementTerrainProfile(sender.worldId, { x: sender.posX, y: sender.posY }, { x: recipient.posX, y: recipient.posY });
  const travelTimeSeconds = calculateTravelTimeWithMultiplier(
    sender.posX, sender.posY,
    recipient.posX, recipient.posY,
    merchantSpeed,
    terrainProfile.speedMultiplier
  );

  const minTravelTime = readNumber("TRADE_MIN_TRAVEL_TIME_SECONDS", 60);
  const actualTravelTime = Math.max(minTravelTime, travelTimeSeconds);
  const arrivesAt = new Date(now.getTime() + actualTravelTime * 1000);

  // 5. Create Caravan
  const caravanId = crypto.randomUUID();
  const expectedStamp = new Date(sender.lastResourceUpdate ?? sender.createdAt);
  const newStamp = new Date(Math.max(now.getTime(), expectedStamp.getTime() + 1));
  const nextResources = subtractResources(senderCurrentResources, resources);
  await prisma.$transaction(async (tx) => {
      const spent = await tx.city.updateMany({
        where: { id: senderCityId, lastResourceUpdate: expectedStamp },
        data: {
          gold: nextResources.gold,
          wood: nextResources.wood,
          stone: nextResources.stone,
          food: nextResources.food,
          gems: nextResources.gems,
          lastResourceUpdate: newStamp,
        },
      });
      if (!spent.count) throw new TradeActionError("City resources changed; retry the caravan", 409);
      await tx.tradeCaravan.create({
        data: {
          id: caravanId,
          senderCityId,
          recipientCityId,
          resources: resources as any,
          status: "MARCHING",
          startedAt: now,
          arrivesAt,
          terrainSnapshot: terrainProfile as any,
        },
      });
      await enqueueRealtimeEventTx(tx, {
        sourceKey: `movement-created:${caravanId}`,
        type: "MOVEMENT_CREATED",
        worldId: sender.worldId ?? "default",
        cityId: senderCityId,
        targetUserIds: [sender.userId, recipient.userId].filter((id: unknown): id is string => typeof id === "string" && id.length > 0),
        payload: { movementId: caravanId, movementType: "TRADE", from: { id: senderCityId, name: sender.name }, to: { id: recipientCityId, name: recipient.name }, startedAt: now.toISOString(), arrivesAt: arrivesAt.toISOString() },
      });
    });
  await createGameReport({
    type: "TRADE",
    userId: sender.userId,
    cityId: senderCityId,
    title: "Caravan dispatched",
    summary: `A caravan is travelling to ${recipient.name}.`,
    payload: { caravanId, recipientCityId, resources },
  });
  await createGameReport({
    type: "TRADE",
    userId: recipient.userId,
    cityId: recipientCityId,
    title: "Incoming caravan",
    summary: `${sender.name} sent resources to your city.`,
    payload: { caravanId, senderCityId, resources },
  });
  await advanceQuest(senderCityId, "SEND_TRADE", 1);

  console.log(`🚚 Trade caravan ${caravanId} dispatched from ${sender.name} to ${recipient.name}`);

  return {
    success: true,
    caravanId,
    arrivesAt: arrivesAt.toISOString(),
    travelTimeSeconds: actualTravelTime,
  };
}
