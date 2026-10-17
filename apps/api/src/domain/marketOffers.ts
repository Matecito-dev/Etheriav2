import type { CreateMarketOfferRequest } from "@etheria/shared";
import { db, COLLECTIONS } from "../infrastructure/matecito.js";
import { mergeRecordByLogicalId, mergeRecordBySelector } from "../infrastructure/matecitoRecord.js";
import { createGameReport } from "./reports.js";
import { advanceQuest } from "./quests.js";
import { getActiveEventEffect } from "../routes/events.js";
import { prisma } from "@etheria/database";
import { ensurePlayerWorldProfile, recordPlayerWorldEventsTx, sumResourceAmounts } from "./playerWorldProfiles.js";

const genId = () => crypto.randomUUID();
const MARKET_FEE_RATE = Number(process.env.MARKET_OFFER_FEE_RATE ?? 0.05);
const MARKET_OFFER_TTL_HOURS = Number(process.env.MARKET_OFFER_TTL_HOURS ?? 24);

function resourcesOf(city: any) {
  return {
    gold: Number(city.gold ?? 0),
    wood: Number(city.wood ?? 0),
    stone: Number(city.stone ?? 0),
    food: Number(city.food ?? 0),
    gems: Number(city.gems ?? 0),
  };
}

async function hasMarket(cityId: string) {
  const res = await db.from(COLLECTIONS.BUILDINGS).eq("cityId", cityId).eq("type", "MARKET").getFirst() as any;
  return !!res.data;
}

export async function listMarketOffers(worldId?: string) {
  if (!worldId) return [];
  const res = await db.from(COLLECTIONS.MARKET_OFFERS).eq("status", "OPEN").limit(100).get() as any;
  const now = Date.now();
  const offers = (res.data ?? [])
    .filter((offer: any) => new Date(offer.expiresAt).getTime() > now)
    .sort((a: any, b: any) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
  const cityIds: string[] = [...new Set<string>((offers as any[]).map((offer: any) => String(offer.creatorCityId)))];
  const cities = cityIds.length ? await prisma.city.findMany({ where: { id: { in: cityIds } }, select: { id: true, worldId: true } }) : [];
  const worldByCityId = new Map(cities.map((city: any) => [city.id, city.worldId]));
  return offers.filter((offer: any) => worldByCityId.get(offer.creatorCityId) === worldId);
}

export async function createMarketOffer(userId: string, input: CreateMarketOfferRequest) {
  if (input.giveResource === input.wantResource) return { error: "Offer must trade different resources", status: 400 } as const;
  const cityRes = await db.from(COLLECTIONS.CITIES).eq("id", input.cityId).getFirst() as any;
  const city = cityRes.data;
  if (!city || city.userId !== userId) return { error: "City not found", status: 404 } as const;
  await ensurePlayerWorldProfile(userId, city.worldId ?? "default");
  if (!(await hasMarket(input.cityId))) return { error: "Market required", status: 403 } as const;
  const current = resourcesOf(city);
  const marketEventEffect = getActiveEventEffect();
  const feeMult = marketEventEffect?.type === 'MARKET_FEE_MULTIPLIER' ? marketEventEffect.value : 1;
  const fee = Math.ceil(input.giveAmount * MARKET_FEE_RATE * feeMult);
  const required = input.giveAmount + fee;
  if ((current as any)[input.giveResource] < required) return { error: "Not enough resources", status: 400 } as const;

  const now = new Date();
  const next = { ...current, [input.giveResource]: (current as any)[input.giveResource] - required };
  await mergeRecordBySelector(COLLECTIONS.CITIES, city, { ...next, lastResourceUpdate: now.toISOString() });

  const offer = {
    id: genId(),
    creatorUserId: userId,
    creatorCityId: input.cityId,
    giveResource: input.giveResource,
    giveAmount: input.giveAmount,
    wantResource: input.wantResource,
    wantAmount: input.wantAmount,
    feeRate: MARKET_FEE_RATE,
    status: "OPEN",
    acceptedByUserId: null,
    acceptedByCityId: null,
    expiresAt: new Date(now.getTime() + MARKET_OFFER_TTL_HOURS * 3600_000).toISOString(),
    createdAt: now.toISOString(),
    acceptedAt: null,
  };
  await db.from(COLLECTIONS.MARKET_OFFERS).insert(offer);
  await createGameReport({ type: "MARKET", userId, cityId: input.cityId, title: "Market offer created", summary: "Your public offer is now listed.", payload: offer });
  return { offer, resources: next };
}

export async function acceptMarketOffer(userId: string, offerId: string, cityId: string) {
  const offerRes = await db.from(COLLECTIONS.MARKET_OFFERS).eq("id", offerId).getFirst() as any;
  const offer = offerRes.data;
  if (!offer || offer.status !== "OPEN") return { error: "Offer not available", status: 404 } as const;
  if (new Date(offer.expiresAt).getTime() <= Date.now()) {
    await mergeRecordByLogicalId(COLLECTIONS.MARKET_OFFERS, offer.id, { status: "EXPIRED" });
    return { error: "Offer expired", status: 410 } as const;
  }
  if (offer.creatorCityId === cityId) return { error: "Cannot accept your own offer", status: 400 } as const;

  const [buyerRes, sellerRes] = await Promise.all([
    db.from(COLLECTIONS.CITIES).eq("id", cityId).getFirst() as any,
    db.from(COLLECTIONS.CITIES).eq("id", offer.creatorCityId).getFirst() as any,
  ]);
  const buyer = buyerRes.data;
  const seller = sellerRes.data;
  if (!buyer || buyer.userId !== userId) return { error: "City not found", status: 404 } as const;
  if (!seller) return { error: "Creator city not found", status: 404 } as const;
  if ((buyer.worldId ?? "default") !== (seller.worldId ?? "default")) {
    return { error: "Market trades must stay within the same world", status: 400 } as const;
  }
  if (!(await hasMarket(cityId))) return { error: "Market required", status: 403 } as const;
  const worldId = buyer.worldId ?? "default";
  if (seller.userId !== userId) {
    await Promise.all([
      ensurePlayerWorldProfile(userId, worldId),
      ensurePlayerWorldProfile(seller.userId, worldId),
    ]);
  }
  const now = new Date();
  let nextBuyer: any;
  try {
    await (prisma as any).$transaction(async (tx: any) => {
      const freshOffer = await tx.marketOffer.findUnique({ where: { id: offerId } });
      const [freshBuyer, freshSeller] = await Promise.all([
        tx.city.findUnique({ where: { id: cityId } }),
        tx.city.findUnique({ where: { id: offer.creatorCityId } }),
      ]);
      if (!freshOffer || freshOffer.status !== "OPEN" || freshOffer.expiresAt <= now) throw new Error("Offer not available");
      if (!freshBuyer || freshBuyer.userId !== userId || !freshSeller) throw new Error("City not found");
      if (freshBuyer.worldId !== freshSeller.worldId) throw new Error("Market trades must stay within the same world");
      const currentBuyer = resourcesOf(freshBuyer);
      const fee = Math.ceil(Number(freshOffer.wantAmount) * Number(freshOffer.feeRate ?? MARKET_FEE_RATE));
      const required = Number(freshOffer.wantAmount) + fee;
      if ((currentBuyer as any)[freshOffer.wantResource] < required) throw new Error("Not enough resources");
      const buyerAfter = {
        ...currentBuyer,
        [freshOffer.wantResource]: (currentBuyer as any)[freshOffer.wantResource] - required,
        [freshOffer.giveResource]: (currentBuyer as any)[freshOffer.giveResource] + Number(freshOffer.giveAmount),
      };
      const sellerCurrent = resourcesOf(freshSeller);
      const sellerAfter = {
        ...sellerCurrent,
        [freshOffer.wantResource]: (sellerCurrent as any)[freshOffer.wantResource] + Number(freshOffer.wantAmount),
      };
      const accepted = await tx.marketOffer.updateMany({
        where: { id: offerId, status: "OPEN", expiresAt: { gt: now } },
        data: { status: "ACCEPTED", acceptedByUserId: userId, acceptedByCityId: cityId, acceptedAt: now },
      });
      if (!accepted.count) throw new Error("Offer not available");
      await tx.city.update({ where: { id: cityId }, data: { ...buyerAfter, lastResourceUpdate: now } });
      await tx.city.update({ where: { id: offer.creatorCityId }, data: { ...sellerAfter, lastResourceUpdate: now } });
      nextBuyer = buyerAfter;

      if (seller.userId !== userId) {
        const sentByBuyer = Number(freshOffer.wantAmount);
        const receivedByBuyer = Number(freshOffer.giveAmount);
        const sentBySeller = Number(freshOffer.giveAmount);
        const receivedBySeller = Number(freshOffer.wantAmount);
        await recordPlayerWorldEventsTx(tx, [
          {
            sourceKey: `market-offer:${offerId}:${userId}`,
            userId,
            worldId,
            type: "MARKET_OFFER_ACCEPTED",
            deltas: { marketOffersAccepted: 1, resourcesSent: sumResourceAmounts({ gold: sentByBuyer }), resourcesReceived: sumResourceAmounts({ gold: receivedByBuyer }) },
          },
          {
            sourceKey: `market-offer:${offerId}:${seller.userId}`,
            userId: seller.userId,
            worldId,
            type: "MARKET_OFFER_FULFILLED",
            deltas: { marketOffersAccepted: 1, resourcesSent: sumResourceAmounts({ gold: sentBySeller }), resourcesReceived: sumResourceAmounts({ gold: receivedBySeller }) },
          },
        ], now);
      }
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Market offer failed";
    const status = message.includes("world") ? 400 : message.includes("resources") ? 400 : 409;
    return { error: message, status } as const;
  }
  const nowIso = now.toISOString();
  await createGameReport({ type: "MARKET", userId, cityId, title: "Market offer accepted", summary: "The exchange was completed.", payload: { offerId } });
  await createGameReport({ type: "MARKET", userId: offer.creatorUserId, cityId: offer.creatorCityId, title: "Market offer fulfilled", summary: "Another player accepted your offer.", payload: { offerId } });
  await advanceQuest(cityId, "SEND_TRADE", 1);
  return { success: true, resources: nextBuyer };
}
