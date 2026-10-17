-- CreateSchema
CREATE SCHEMA IF NOT EXISTS "public";

-- CreateEnum
CREATE TYPE "BuildingType" AS ENUM ('TOWN_HALL', 'GOLD_MINE', 'LUMBER_MILL', 'QUARRY', 'FARM', 'BARRACKS', 'STABLE', 'ALLIANCE_CENTER', 'LIBRARY', 'STORAGE', 'TOWER', 'MARKET');

-- CreateEnum
CREATE TYPE "UnitType" AS ENUM ('WARRIOR', 'ARCHER', 'CAVALRY', 'SIEGE', 'SPY');

-- CreateEnum
CREATE TYPE "BattleStatus" AS ENUM ('MARCHING', 'ONGOING', 'VICTORY', 'DEFEAT', 'RETURNING');

-- CreateEnum
CREATE TYPE "ChatChannel" AS ENUM ('GLOBAL', 'ALLIANCE', 'PRIVATE');

-- CreateEnum
CREATE TYPE "DiplomacyStatus" AS ENUM ('PROPOSED', 'PEACE', 'HOSTILE', 'BROKEN');

-- CreateEnum
CREATE TYPE "AllianceEffectType" AS ENUM ('PEACE_PRODUCTION', 'DISHONOR_ATTACK');

-- CreateEnum
CREATE TYPE "WorldStatus" AS ENUM ('ACTIVE', 'INACTIVE', 'COMING_SOON');

-- CreateEnum
CREATE TYPE "SeasonType" AS ENUM ('SPRING', 'SUMMER', 'AUTUMN', 'WINTER');

-- CreateEnum
CREATE TYPE "SeasonPhaseType" AS ENUM ('START', 'PEAK', 'TRANSITION');

-- CreateEnum
CREATE TYPE "BarbarianArchetypeType" AS ENUM ('RAIDERS', 'HUNTERS', 'MARAUDERS', 'WARHOST', 'NOMADS');

-- CreateEnum
CREATE TYPE "BarbarianCampStatusType" AS ENUM ('ACTIVE', 'DEFEATED', 'DESPAWNING');

-- CreateEnum
CREATE TYPE "BarbarianBattleStatusType" AS ENUM ('MARCHING', 'RETURNING', 'VICTORY', 'DEFEAT');

-- CreateEnum
CREATE TYPE "BarbarianAttackStatusType" AS ENUM ('MARCHING', 'ARRIVED', 'RETURNING', 'VICTORY', 'DEFEAT');

-- CreateEnum
CREATE TYPE "BotProfile" AS ENUM ('ECONOMIST', 'MILITARIST', 'TECH_RUSHER', 'BALANCED', 'CHAOTIC');

-- CreateEnum
CREATE TYPE "BotStatus" AS ENUM ('ACTIVE', 'PAUSED', 'ERROR');

-- CreateEnum
CREATE TYPE "BotActionType" AS ENUM ('UPGRADE_BUILDING', 'TRAIN_UNITS', 'START_RESEARCH', 'ATTACK_CITY', 'ATTACK_BARBARIAN', 'SEND_RESOURCES', 'CREATE_MARKET_OFFER', 'ACCEPT_MARKET_OFFER', 'CONTRIBUTE_ALLIANCE_OBJECTIVE', 'SCOUT_TARGET', 'IDLE');

-- CreateEnum
CREATE TYPE "BotActionStatus" AS ENUM ('SUCCESS', 'EXPECTED_BLOCKED', 'VALIDATION_ERROR', 'UNEXPECTED_ERROR');

-- CreateEnum
CREATE TYPE "NotificationType" AS ENUM ('BUILD_COMPLETE', 'TRAINING_COMPLETE', 'UNDER_ATTACK', 'BATTLE_RESULT', 'RALLY_INVITE', 'RALLY_LAUNCHED', 'CITY_CONQUERED', 'SPY_RESULT', 'DAILY_QUEST_RESET', 'ACHIEVEMENT_UNLOCKED', 'RANKED_OVERTAKEN');

-- CreateEnum
CREATE TYPE "RallyStatus" AS ENUM ('OPEN', 'LAUNCHED', 'CANCELLED');

-- CreateEnum
CREATE TYPE "EspionageStatus" AS ENUM ('TRAVELING', 'SUCCESS', 'CAUGHT', 'EXPIRED');

-- CreateEnum
CREATE TYPE "ModerationActionType" AS ENUM ('BAN', 'UNBAN', 'MUTE', 'UNMUTE', 'KICK_SESSIONS', 'DELETE_CHAT_MESSAGE');

-- CreateTable
CREATE TABLE "users" (
    "id" TEXT NOT NULL,
    "email" TEXT,
    "name" TEXT,
    "avatar" TEXT,
    "isBot" BOOLEAN NOT NULL DEFAULT false,
    "botProfile" TEXT,
    "passwordHash" TEXT,
    "passwordSalt" TEXT,
    "tutorialStep" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    "bannedAt" TIMESTAMP(3),
    "bannedUntil" TIMESTAMP(3),
    "banReason" TEXT,
    "mutedAt" TIMESTAMP(3),
    "mutedUntil" TIMESTAMP(3),
    "muteReason" TEXT,

    CONSTRAINT "users_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "sessions" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "tokenHash" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "lastSeenAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "expiresAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "sessions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "bot_players" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "worldId" TEXT NOT NULL DEFAULT 'default',
    "profile" "BotProfile" NOT NULL,
    "status" "BotStatus" NOT NULL DEFAULT 'ACTIVE',
    "state" JSONB,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "lastTickAt" TIMESTAMP(3),
    "nextTickAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "bot_players_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "bot_action_logs" (
    "id" TEXT NOT NULL,
    "botId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "actionType" "BotActionType" NOT NULL,
    "status" "BotActionStatus" NOT NULL,
    "reason" TEXT,
    "errorKind" TEXT,
    "errorMessage" TEXT,
    "payload" JSONB,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "bot_action_logs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "bot_metrics_snapshots" (
    "id" TEXT NOT NULL,
    "windowStartedAt" TIMESTAMP(3) NOT NULL,
    "windowEndedAt" TIMESTAMP(3) NOT NULL,
    "attemptedByType" JSONB NOT NULL,
    "successfulActions" INTEGER NOT NULL DEFAULT 0,
    "expectedBlocks" INTEGER NOT NULL DEFAULT 0,
    "validationErrors" INTEGER NOT NULL DEFAULT 0,
    "unexpectedErrors" INTEGER NOT NULL DEFAULT 0,
    "blockedByQueue" INTEGER NOT NULL DEFAULT 0,
    "blockedByResources" INTEGER NOT NULL DEFAULT 0,
    "battlesCreated" INTEGER NOT NULL DEFAULT 0,
    "battlesResolved" INTEGER NOT NULL DEFAULT 0,
    "researchStarted" INTEGER NOT NULL DEFAULT 0,
    "researchCompleted" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "bot_metrics_snapshots_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "cities" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "posX" INTEGER NOT NULL DEFAULT 0,
    "posY" INTEGER NOT NULL DEFAULT 0,
    "islandId" TEXT,
    "slotId" TEXT,
    "worldId" TEXT NOT NULL DEFAULT 'default',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    "gold" INTEGER NOT NULL DEFAULT 500,
    "wood" INTEGER NOT NULL DEFAULT 500,
    "stone" INTEGER NOT NULL DEFAULT 200,
    "food" INTEGER NOT NULL DEFAULT 200,
    "gems" INTEGER NOT NULL DEFAULT 0,
    "goldPerHour" INTEGER NOT NULL DEFAULT 0,
    "woodPerHour" INTEGER NOT NULL DEFAULT 0,
    "stonePerHour" INTEGER NOT NULL DEFAULT 0,
    "foodPerHour" INTEGER NOT NULL DEFAULT 0,
    "maxGold" INTEGER NOT NULL DEFAULT 1000,
    "maxWood" INTEGER NOT NULL DEFAULT 1000,
    "maxStone" INTEGER NOT NULL DEFAULT 500,
    "maxFood" INTEGER NOT NULL DEFAULT 500,
    "lastResourceUpdate" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "techBonuses" JSONB,
    "winterState" JSONB,
    "lastWinterEvaluatedAt" TIMESTAMP(3),
    "power" INTEGER NOT NULL DEFAULT 0,
    "lastAttackAt" TIMESTAMP(3),
    "shieldExpiresAt" TIMESTAMP(3),
    "race" TEXT,

    CONSTRAINT "cities_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "buildings" (
    "id" TEXT NOT NULL,
    "type" "BuildingType" NOT NULL,
    "level" INTEGER NOT NULL DEFAULT 1,
    "positionX" INTEGER NOT NULL,
    "positionY" INTEGER NOT NULL,
    "cityId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "upgradedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "buildings_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "units" (
    "id" TEXT NOT NULL,
    "type" "UnitType" NOT NULL,
    "count" INTEGER NOT NULL DEFAULT 0,
    "cityId" TEXT NOT NULL,

    CONSTRAINT "units_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "build_queues" (
    "id" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "buildingId" TEXT NOT NULL,
    "buildingType" "BuildingType" NOT NULL,
    "targetLevel" INTEGER NOT NULL,
    "startedAt" TIMESTAMP(3) NOT NULL,
    "completesAt" TIMESTAMP(3) NOT NULL,
    "isComplete" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "build_queues_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "training_queues" (
    "id" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "unitType" "UnitType" NOT NULL,
    "count" INTEGER NOT NULL,
    "startedAt" TIMESTAMP(3) NOT NULL,
    "completesAt" TIMESTAMP(3) NOT NULL,
    "isComplete" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "training_queues_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "research_queues" (
    "id" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "techId" TEXT NOT NULL,
    "targetLevel" INTEGER NOT NULL,
    "startedAt" TIMESTAMP(3) NOT NULL,
    "completesAt" TIMESTAMP(3) NOT NULL,
    "isComplete" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "research_queues_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "city_techs" (
    "id" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "techId" TEXT NOT NULL,
    "level" INTEGER NOT NULL,
    "unlockedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "city_techs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "battles" (
    "id" TEXT NOT NULL,
    "attackerCityId" TEXT NOT NULL,
    "defenderCityId" TEXT NOT NULL,
    "status" "BattleStatus" NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "resolvedAt" TIMESTAMP(3),
    "returnsAt" TIMESTAMP(3),
    "units" JSONB NOT NULL,
    "loot" JSONB,
    "result" JSONB,

    CONSTRAINT "battles_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "battle_reports" (
    "id" TEXT NOT NULL,
    "battleId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "attackerCityId" TEXT NOT NULL,
    "defenderCityId" TEXT NOT NULL,
    "attackerName" TEXT,
    "defenderName" TEXT,
    "status" TEXT NOT NULL,
    "attackerLosses" JSONB NOT NULL,
    "defenderLosses" JSONB NOT NULL,
    "loot" JSONB,
    "read" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "battle_reports_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliances" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "tag" TEXT NOT NULL,
    "ownerUserId" TEXT NOT NULL,
    "publicIntro" TEXT NOT NULL DEFAULT '',
    "forumText" TEXT NOT NULL DEFAULT '',
    "honorScore" INTEGER NOT NULL DEFAULT 100,
    "treatiesSigned" INTEGER NOT NULL DEFAULT 0,
    "treatiesBroken" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "alliances_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_members" (
    "id" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "role" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "alliance_members_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_diplomacy" (
    "id" TEXT NOT NULL,
    "allianceAId" TEXT NOT NULL,
    "allianceBId" TEXT NOT NULL,
    "status" "DiplomacyStatus" NOT NULL,
    "proposedByAllianceId" TEXT,
    "acceptedAt" TIMESTAMP(3),
    "expiresAt" TIMESTAMP(3),
    "brokenByAllianceId" TEXT,
    "brokenAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "alliance_diplomacy_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_diplomacy_events" (
    "id" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "otherAllianceId" TEXT,
    "type" TEXT NOT NULL,
    "message" TEXT NOT NULL,
    "public" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "alliance_diplomacy_events_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_effects" (
    "id" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "type" "AllianceEffectType" NOT NULL,
    "value" DOUBLE PRECISION NOT NULL,
    "reason" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "alliance_effects_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "chat_messages" (
    "id" TEXT NOT NULL,
    "channel" "ChatChannel" NOT NULL,
    "senderUserId" TEXT NOT NULL,
    "senderName" TEXT NOT NULL,
    "message" TEXT NOT NULL,
    "allianceId" TEXT,
    "worldId" TEXT,
    "recipientUserId" TEXT,
    "recipientName" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "chat_messages_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "mail_messages" (
    "id" TEXT NOT NULL,
    "senderUserId" TEXT NOT NULL,
    "senderName" TEXT NOT NULL,
    "recipientUserId" TEXT NOT NULL,
    "recipientName" TEXT NOT NULL,
    "recipientCityId" TEXT,
    "recipientCityName" TEXT,
    "subject" TEXT NOT NULL,
    "body" TEXT NOT NULL,
    "readAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "mail_messages_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "worlds" (
    "id" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "description" TEXT,
    "status" "WorldStatus" NOT NULL DEFAULT 'ACTIVE',
    "config" JSONB NOT NULL,
    "playerCount" INTEGER NOT NULL DEFAULT 0,
    "sortOrder" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "worlds_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "world_season_state" (
    "id" TEXT NOT NULL,
    "worldId" TEXT NOT NULL DEFAULT 'default',
    "currentSeason" "SeasonType" NOT NULL,
    "nextSeason" "SeasonType" NOT NULL,
    "phase" "SeasonPhaseType" NOT NULL,
    "intensity" DOUBLE PRECISION NOT NULL DEFAULT 0,
    "startedAt" TIMESTAMP(3) NOT NULL,
    "peakAt" TIMESTAMP(3) NOT NULL,
    "transitionAt" TIMESTAMP(3) NOT NULL,
    "endsAt" TIMESTAMP(3) NOT NULL,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "world_season_state_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_camps" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "level" INTEGER NOT NULL DEFAULT 1,
    "archetype" "BarbarianArchetypeType" NOT NULL,
    "posX" INTEGER NOT NULL,
    "posY" INTEGER NOT NULL,
    "zoneId" TEXT NOT NULL,
    "status" "BarbarianCampStatusType" NOT NULL DEFAULT 'ACTIVE',
    "spawnedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "expiresAt" TIMESTAMP(3),
    "lastActionAt" TIMESTAMP(3),
    "nextAttackAt" TIMESTAMP(3),
    "ownerEventId" TEXT,

    CONSTRAINT "barbarian_camps_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_moves" (
    "id" TEXT NOT NULL,
    "campId" TEXT NOT NULL,
    "fromX" INTEGER NOT NULL,
    "fromY" INTEGER NOT NULL,
    "toX" INTEGER NOT NULL,
    "toY" INTEGER NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "barbarian_moves_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_duels" (
    "id" TEXT NOT NULL,
    "attackerCampId" TEXT NOT NULL,
    "defenderCampId" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "resolvedAt" TIMESTAMP(3),
    "result" JSONB,

    CONSTRAINT "barbarian_duels_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_camp_trades" (
    "id" TEXT NOT NULL,
    "fromCampId" TEXT NOT NULL,
    "toCampId" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "returnsAt" TIMESTAMP(3),

    CONSTRAINT "barbarian_camp_trades_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_armies" (
    "id" TEXT NOT NULL,
    "campId" TEXT NOT NULL,
    "units" JSONB NOT NULL,
    "power" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "barbarian_armies_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_battles" (
    "id" TEXT NOT NULL,
    "attackerCityId" TEXT NOT NULL,
    "targetCampId" TEXT NOT NULL,
    "units" JSONB NOT NULL,
    "status" "BarbarianBattleStatusType" NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "resolvedAt" TIMESTAMP(3),
    "returnsAt" TIMESTAMP(3),
    "result" JSONB,
    "loot" JSONB,

    CONSTRAINT "barbarian_battles_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_attacks" (
    "id" TEXT NOT NULL,
    "campId" TEXT NOT NULL,
    "targetCityId" TEXT NOT NULL,
    "units" JSONB NOT NULL,
    "status" "BarbarianAttackStatusType" NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "resolvedAt" TIMESTAMP(3),
    "returnsAt" TIMESTAMP(3),
    "result" JSONB,
    "loot" JSONB,

    CONSTRAINT "barbarian_attacks_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "barbarian_attack_alerts" (
    "id" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "campId" TEXT NOT NULL,
    "campName" TEXT NOT NULL,
    "archetype" "BarbarianArchetypeType" NOT NULL,
    "estimatedPower" INTEGER NOT NULL,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "warnedAt" TIMESTAMP(3) NOT NULL,
    "read" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "barbarian_attack_alerts_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "trade_caravans" (
    "id" TEXT NOT NULL,
    "senderCityId" TEXT NOT NULL,
    "recipientCityId" TEXT NOT NULL,
    "resources" JSONB NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'MARCHING',
    "startedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "arrivesAt" TIMESTAMP(3) NOT NULL,
    "completedAt" TIMESTAMP(3),

    CONSTRAINT "trade_caravans_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "game_reports" (
    "id" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT,
    "title" TEXT NOT NULL,
    "summary" TEXT NOT NULL,
    "payload" JSONB NOT NULL,
    "readAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "game_reports_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "player_quests" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "questId" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "titleKey" TEXT NOT NULL,
    "summaryKey" TEXT NOT NULL,
    "target" INTEGER NOT NULL,
    "progress" INTEGER NOT NULL DEFAULT 0,
    "reward" JSONB NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'ACTIVE',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    "claimedAt" TIMESTAMP(3),

    CONSTRAINT "player_quests_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "notifications" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "type" "NotificationType" NOT NULL,
    "title" TEXT NOT NULL,
    "body" TEXT NOT NULL,
    "payload" JSONB,
    "read" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "notifications_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "daily_quests" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "questId" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "summary" TEXT NOT NULL,
    "target" INTEGER NOT NULL,
    "progress" INTEGER NOT NULL DEFAULT 0,
    "reward" JSONB NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'ACTIVE',
    "date" TEXT NOT NULL,
    "claimedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "daily_quests_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rally_attacks" (
    "id" TEXT NOT NULL,
    "createdByCityId" TEXT NOT NULL,
    "targetCityId" TEXT NOT NULL,
    "targetCampId" TEXT,
    "launchAt" TIMESTAMP(3) NOT NULL,
    "status" "RallyStatus" NOT NULL DEFAULT 'OPEN',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "rally_attacks_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rally_participants" (
    "id" TEXT NOT NULL,
    "rallyId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "units" JSONB NOT NULL,
    "joinedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "rally_participants_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "city_conquest_progress" (
    "id" TEXT NOT NULL,
    "attackerCityId" TEXT NOT NULL,
    "defenderCityId" TEXT NOT NULL,
    "wins" INTEGER NOT NULL DEFAULT 0,
    "winsRequired" INTEGER NOT NULL DEFAULT 3,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "city_conquest_progress_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "espionage_missions" (
    "id" TEXT NOT NULL,
    "spyCityId" TEXT NOT NULL,
    "targetCityId" TEXT NOT NULL,
    "status" "EspionageStatus" NOT NULL DEFAULT 'TRAVELING',
    "result" JSONB,
    "expiresAt" TIMESTAMP(3),
    "startedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "resolvedAt" TIMESTAMP(3),
    "arrivesAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "espionage_missions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "achievements" (
    "id" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "titleKey" TEXT NOT NULL,
    "summaryKey" TEXT NOT NULL,
    "iconKey" TEXT NOT NULL,
    "points" INTEGER NOT NULL DEFAULT 10,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "achievements_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "player_achievements" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "achievementId" TEXT NOT NULL,
    "achievementKey" TEXT NOT NULL,
    "unlockedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "player_achievements_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "activity_feed" (
    "id" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "actorName" TEXT NOT NULL,
    "actorId" TEXT NOT NULL,
    "payload" JSONB NOT NULL,
    "public" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "activity_feed_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "wonder" (
    "id" TEXT NOT NULL DEFAULT 'world_wonder',
    "holderAllianceId" TEXT,
    "holderCityId" TEXT,
    "controlStartedAt" TIMESTAMP(3),
    "daysControlled" INTEGER NOT NULL DEFAULT 0,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "wonder_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "market_offers" (
    "id" TEXT NOT NULL,
    "creatorUserId" TEXT NOT NULL,
    "creatorCityId" TEXT NOT NULL,
    "giveResource" TEXT NOT NULL,
    "giveAmount" INTEGER NOT NULL,
    "wantResource" TEXT NOT NULL,
    "wantAmount" INTEGER NOT NULL,
    "feeRate" DOUBLE PRECISION NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'OPEN',
    "acceptedByUserId" TEXT,
    "acceptedByCityId" TEXT,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "acceptedAt" TIMESTAMP(3),

    CONSTRAINT "market_offers_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_objectives" (
    "id" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "summary" TEXT NOT NULL,
    "target" JSONB NOT NULL,
    "progress" JSONB NOT NULL,
    "rewardEffect" JSONB NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'ACTIVE',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "completedAt" TIMESTAMP(3),

    CONSTRAINT "alliance_objectives_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "alliance_objective_contributions" (
    "id" TEXT NOT NULL,
    "objectiveId" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "cityId" TEXT NOT NULL,
    "resources" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "alliance_objective_contributions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "moderation_actions" (
    "id" TEXT NOT NULL,
    "userId" TEXT,
    "action" "ModerationActionType" NOT NULL,
    "reason" TEXT,
    "expiresAt" TIMESTAMP(3),
    "metadata" JSONB,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "moderation_actions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "user_blocks" (
    "id" TEXT NOT NULL,
    "blockerUserId" TEXT NOT NULL,
    "blockedUserId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "user_blocks_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "users_email_key" ON "users"("email");

-- CreateIndex
CREATE UNIQUE INDEX "sessions_tokenHash_key" ON "sessions"("tokenHash");

-- CreateIndex
CREATE INDEX "sessions_userId_idx" ON "sessions"("userId");

-- CreateIndex
CREATE INDEX "sessions_tokenHash_idx" ON "sessions"("tokenHash");

-- CreateIndex
CREATE INDEX "sessions_expiresAt_idx" ON "sessions"("expiresAt");

-- CreateIndex
CREATE UNIQUE INDEX "bot_players_userId_key" ON "bot_players"("userId");

-- CreateIndex
CREATE UNIQUE INDEX "bot_players_cityId_key" ON "bot_players"("cityId");

-- CreateIndex
CREATE INDEX "bot_players_status_nextTickAt_idx" ON "bot_players"("status", "nextTickAt");

-- CreateIndex
CREATE INDEX "bot_players_profile_idx" ON "bot_players"("profile");

-- CreateIndex
CREATE INDEX "bot_players_worldId_idx" ON "bot_players"("worldId");

-- CreateIndex
CREATE INDEX "bot_action_logs_botId_createdAt_idx" ON "bot_action_logs"("botId", "createdAt");

-- CreateIndex
CREATE INDEX "bot_action_logs_actionType_status_createdAt_idx" ON "bot_action_logs"("actionType", "status", "createdAt");

-- CreateIndex
CREATE INDEX "bot_action_logs_cityId_createdAt_idx" ON "bot_action_logs"("cityId", "createdAt");

-- CreateIndex
CREATE INDEX "bot_metrics_snapshots_windowStartedAt_windowEndedAt_idx" ON "bot_metrics_snapshots"("windowStartedAt", "windowEndedAt");

-- CreateIndex
CREATE INDEX "cities_userId_idx" ON "cities"("userId");

-- CreateIndex
CREATE INDEX "cities_posX_posY_idx" ON "cities"("posX", "posY");

-- CreateIndex
CREATE INDEX "cities_lastResourceUpdate_idx" ON "cities"("lastResourceUpdate");

-- CreateIndex
CREATE INDEX "cities_createdAt_idx" ON "cities"("createdAt");

-- CreateIndex
CREATE INDEX "cities_worldId_idx" ON "cities"("worldId");

-- CreateIndex
CREATE INDEX "cities_race_idx" ON "cities"("race");

-- CreateIndex
CREATE INDEX "buildings_cityId_idx" ON "buildings"("cityId");

-- CreateIndex
CREATE UNIQUE INDEX "buildings_cityId_type_key" ON "buildings"("cityId", "type");

-- CreateIndex
CREATE INDEX "units_cityId_idx" ON "units"("cityId");

-- CreateIndex
CREATE UNIQUE INDEX "units_cityId_type_key" ON "units"("cityId", "type");

-- CreateIndex
CREATE INDEX "build_queues_cityId_idx" ON "build_queues"("cityId");

-- CreateIndex
CREATE INDEX "build_queues_cityId_buildingType_isComplete_idx" ON "build_queues"("cityId", "buildingType", "isComplete");

-- CreateIndex
CREATE INDEX "build_queues_isComplete_completesAt_idx" ON "build_queues"("isComplete", "completesAt");

-- CreateIndex
CREATE INDEX "training_queues_cityId_idx" ON "training_queues"("cityId");

-- CreateIndex
CREATE INDEX "training_queues_isComplete_completesAt_idx" ON "training_queues"("isComplete", "completesAt");

-- CreateIndex
CREATE INDEX "research_queues_cityId_idx" ON "research_queues"("cityId");

-- CreateIndex
CREATE INDEX "research_queues_isComplete_completesAt_idx" ON "research_queues"("isComplete", "completesAt");

-- CreateIndex
CREATE INDEX "city_techs_cityId_idx" ON "city_techs"("cityId");

-- CreateIndex
CREATE UNIQUE INDEX "city_techs_cityId_techId_key" ON "city_techs"("cityId", "techId");

-- CreateIndex
CREATE INDEX "battles_attackerCityId_idx" ON "battles"("attackerCityId");

-- CreateIndex
CREATE INDEX "battles_defenderCityId_idx" ON "battles"("defenderCityId");

-- CreateIndex
CREATE INDEX "battles_status_arrivesAt_idx" ON "battles"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "battles_status_returnsAt_idx" ON "battles"("status", "returnsAt");

-- CreateIndex
CREATE INDEX "battles_defenderCityId_startedAt_idx" ON "battles"("defenderCityId", "startedAt");

-- CreateIndex
CREATE INDEX "battles_attackerCityId_resolvedAt_idx" ON "battles"("attackerCityId", "resolvedAt");

-- CreateIndex
CREATE INDEX "battle_reports_cityId_idx" ON "battle_reports"("cityId");

-- CreateIndex
CREATE INDEX "battle_reports_battleId_idx" ON "battle_reports"("battleId");

-- CreateIndex
CREATE UNIQUE INDEX "alliances_tag_key" ON "alliances"("tag");

-- CreateIndex
CREATE INDEX "alliance_members_allianceId_idx" ON "alliance_members"("allianceId");

-- CreateIndex
CREATE UNIQUE INDEX "alliance_members_userId_key" ON "alliance_members"("userId");

-- CreateIndex
CREATE INDEX "alliance_diplomacy_status_idx" ON "alliance_diplomacy"("status");

-- CreateIndex
CREATE UNIQUE INDEX "alliance_diplomacy_allianceAId_allianceBId_key" ON "alliance_diplomacy"("allianceAId", "allianceBId");

-- CreateIndex
CREATE INDEX "alliance_diplomacy_events_allianceId_createdAt_idx" ON "alliance_diplomacy_events"("allianceId", "createdAt");

-- CreateIndex
CREATE INDEX "alliance_effects_allianceId_type_expiresAt_idx" ON "alliance_effects"("allianceId", "type", "expiresAt");

-- CreateIndex
CREATE INDEX "chat_messages_channel_createdAt_idx" ON "chat_messages"("channel", "createdAt");

-- CreateIndex
CREATE INDEX "chat_messages_allianceId_createdAt_idx" ON "chat_messages"("allianceId", "createdAt");

-- CreateIndex
CREATE INDEX "chat_messages_worldId_channel_createdAt_idx" ON "chat_messages"("worldId", "channel", "createdAt");

-- CreateIndex
CREATE INDEX "chat_messages_recipientUserId_createdAt_idx" ON "chat_messages"("recipientUserId", "createdAt");

-- CreateIndex
CREATE INDEX "mail_messages_recipientUserId_readAt_createdAt_idx" ON "mail_messages"("recipientUserId", "readAt", "createdAt");

-- CreateIndex
CREATE INDEX "mail_messages_senderUserId_createdAt_idx" ON "mail_messages"("senderUserId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "worlds_slug_key" ON "worlds"("slug");

-- CreateIndex
CREATE UNIQUE INDEX "world_season_state_worldId_key" ON "world_season_state"("worldId");

-- CreateIndex
CREATE INDEX "barbarian_camps_status_idx" ON "barbarian_camps"("status");

-- CreateIndex
CREATE INDEX "barbarian_camps_status_lastActionAt_idx" ON "barbarian_camps"("status", "lastActionAt");

-- CreateIndex
CREATE INDEX "barbarian_camps_zoneId_idx" ON "barbarian_camps"("zoneId");

-- CreateIndex
CREATE INDEX "barbarian_camps_posX_posY_idx" ON "barbarian_camps"("posX", "posY");

-- CreateIndex
CREATE INDEX "barbarian_moves_campId_idx" ON "barbarian_moves"("campId");

-- CreateIndex
CREATE INDEX "barbarian_moves_status_arrivesAt_idx" ON "barbarian_moves"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "barbarian_duels_attackerCampId_idx" ON "barbarian_duels"("attackerCampId");

-- CreateIndex
CREATE INDEX "barbarian_duels_defenderCampId_idx" ON "barbarian_duels"("defenderCampId");

-- CreateIndex
CREATE INDEX "barbarian_duels_status_arrivesAt_idx" ON "barbarian_duels"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "barbarian_camp_trades_fromCampId_idx" ON "barbarian_camp_trades"("fromCampId");

-- CreateIndex
CREATE INDEX "barbarian_camp_trades_toCampId_idx" ON "barbarian_camp_trades"("toCampId");

-- CreateIndex
CREATE INDEX "barbarian_camp_trades_status_arrivesAt_idx" ON "barbarian_camp_trades"("status", "arrivesAt");

-- CreateIndex
CREATE UNIQUE INDEX "barbarian_armies_campId_key" ON "barbarian_armies"("campId");

-- CreateIndex
CREATE INDEX "barbarian_armies_campId_idx" ON "barbarian_armies"("campId");

-- CreateIndex
CREATE INDEX "barbarian_battles_attackerCityId_idx" ON "barbarian_battles"("attackerCityId");

-- CreateIndex
CREATE INDEX "barbarian_battles_targetCampId_idx" ON "barbarian_battles"("targetCampId");

-- CreateIndex
CREATE INDEX "barbarian_battles_status_arrivesAt_idx" ON "barbarian_battles"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "barbarian_attacks_campId_idx" ON "barbarian_attacks"("campId");

-- CreateIndex
CREATE INDEX "barbarian_attacks_targetCityId_idx" ON "barbarian_attacks"("targetCityId");

-- CreateIndex
CREATE INDEX "barbarian_attacks_status_arrivesAt_idx" ON "barbarian_attacks"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "barbarian_attack_alerts_cityId_read_arrivesAt_idx" ON "barbarian_attack_alerts"("cityId", "read", "arrivesAt");

-- CreateIndex
CREATE INDEX "barbarian_attack_alerts_campId_idx" ON "barbarian_attack_alerts"("campId");

-- CreateIndex
CREATE INDEX "trade_caravans_senderCityId_idx" ON "trade_caravans"("senderCityId");

-- CreateIndex
CREATE INDEX "trade_caravans_recipientCityId_idx" ON "trade_caravans"("recipientCityId");

-- CreateIndex
CREATE INDEX "trade_caravans_status_arrivesAt_idx" ON "trade_caravans"("status", "arrivesAt");

-- CreateIndex
CREATE INDEX "game_reports_userId_readAt_createdAt_idx" ON "game_reports"("userId", "readAt", "createdAt");

-- CreateIndex
CREATE INDEX "game_reports_cityId_createdAt_idx" ON "game_reports"("cityId", "createdAt");

-- CreateIndex
CREATE INDEX "game_reports_type_createdAt_idx" ON "game_reports"("type", "createdAt");

-- CreateIndex
CREATE INDEX "player_quests_userId_status_idx" ON "player_quests"("userId", "status");

-- CreateIndex
CREATE UNIQUE INDEX "player_quests_cityId_questId_key" ON "player_quests"("cityId", "questId");

-- CreateIndex
CREATE INDEX "notifications_userId_read_createdAt_idx" ON "notifications"("userId", "read", "createdAt");

-- CreateIndex
CREATE INDEX "daily_quests_userId_date_status_idx" ON "daily_quests"("userId", "date", "status");

-- CreateIndex
CREATE UNIQUE INDEX "daily_quests_cityId_questId_date_key" ON "daily_quests"("cityId", "questId", "date");

-- CreateIndex
CREATE INDEX "rally_attacks_status_launchAt_idx" ON "rally_attacks"("status", "launchAt");

-- CreateIndex
CREATE INDEX "rally_attacks_createdByCityId_idx" ON "rally_attacks"("createdByCityId");

-- CreateIndex
CREATE INDEX "rally_participants_rallyId_idx" ON "rally_participants"("rallyId");

-- CreateIndex
CREATE UNIQUE INDEX "rally_participants_rallyId_cityId_key" ON "rally_participants"("rallyId", "cityId");

-- CreateIndex
CREATE INDEX "city_conquest_progress_defenderCityId_idx" ON "city_conquest_progress"("defenderCityId");

-- CreateIndex
CREATE UNIQUE INDEX "city_conquest_progress_attackerCityId_defenderCityId_key" ON "city_conquest_progress"("attackerCityId", "defenderCityId");

-- CreateIndex
CREATE INDEX "espionage_missions_spyCityId_idx" ON "espionage_missions"("spyCityId");

-- CreateIndex
CREATE INDEX "espionage_missions_targetCityId_idx" ON "espionage_missions"("targetCityId");

-- CreateIndex
CREATE INDEX "espionage_missions_status_arrivesAt_idx" ON "espionage_missions"("status", "arrivesAt");

-- CreateIndex
CREATE UNIQUE INDEX "achievements_key_key" ON "achievements"("key");

-- CreateIndex
CREATE INDEX "player_achievements_userId_idx" ON "player_achievements"("userId");

-- CreateIndex
CREATE UNIQUE INDEX "player_achievements_userId_achievementId_key" ON "player_achievements"("userId", "achievementId");

-- CreateIndex
CREATE INDEX "activity_feed_public_createdAt_idx" ON "activity_feed"("public", "createdAt");

-- CreateIndex
CREATE INDEX "activity_feed_actorId_createdAt_idx" ON "activity_feed"("actorId", "createdAt");

-- CreateIndex
CREATE INDEX "market_offers_status_expiresAt_idx" ON "market_offers"("status", "expiresAt");

-- CreateIndex
CREATE INDEX "market_offers_creatorCityId_idx" ON "market_offers"("creatorCityId");

-- CreateIndex
CREATE INDEX "alliance_objectives_allianceId_status_idx" ON "alliance_objectives"("allianceId", "status");

-- CreateIndex
CREATE INDEX "alliance_objective_contributions_objectiveId_userId_idx" ON "alliance_objective_contributions"("objectiveId", "userId");

-- CreateIndex
CREATE INDEX "moderation_actions_userId_createdAt_idx" ON "moderation_actions"("userId", "createdAt");

-- CreateIndex
CREATE INDEX "moderation_actions_action_createdAt_idx" ON "moderation_actions"("action", "createdAt");

-- CreateIndex
CREATE INDEX "moderation_actions_createdAt_idx" ON "moderation_actions"("createdAt");

-- CreateIndex
CREATE INDEX "user_blocks_blockedUserId_idx" ON "user_blocks"("blockedUserId");

-- CreateIndex
CREATE UNIQUE INDEX "user_blocks_blockerUserId_blockedUserId_key" ON "user_blocks"("blockerUserId", "blockedUserId");

-- AddForeignKey
ALTER TABLE "sessions" ADD CONSTRAINT "sessions_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "bot_players" ADD CONSTRAINT "bot_players_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "bot_players" ADD CONSTRAINT "bot_players_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "bot_action_logs" ADD CONSTRAINT "bot_action_logs_botId_fkey" FOREIGN KEY ("botId") REFERENCES "bot_players"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "cities" ADD CONSTRAINT "cities_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "cities" ADD CONSTRAINT "cities_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "buildings" ADD CONSTRAINT "buildings_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "units" ADD CONSTRAINT "units_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "build_queues" ADD CONSTRAINT "build_queues_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "training_queues" ADD CONSTRAINT "training_queues_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "research_queues" ADD CONSTRAINT "research_queues_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "city_techs" ADD CONSTRAINT "city_techs_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "alliance_members" ADD CONSTRAINT "alliance_members_allianceId_fkey" FOREIGN KEY ("allianceId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "alliance_diplomacy" ADD CONSTRAINT "alliance_diplomacy_allianceAId_fkey" FOREIGN KEY ("allianceAId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "alliance_diplomacy" ADD CONSTRAINT "alliance_diplomacy_allianceBId_fkey" FOREIGN KEY ("allianceBId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "alliance_effects" ADD CONSTRAINT "alliance_effects_allianceId_fkey" FOREIGN KEY ("allianceId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "chat_messages" ADD CONSTRAINT "chat_messages_allianceId_fkey" FOREIGN KEY ("allianceId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "mail_messages" ADD CONSTRAINT "mail_messages_senderUserId_fkey" FOREIGN KEY ("senderUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "mail_messages" ADD CONSTRAINT "mail_messages_recipientUserId_fkey" FOREIGN KEY ("recipientUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "world_season_state" ADD CONSTRAINT "world_season_state_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_moves" ADD CONSTRAINT "barbarian_moves_campId_fkey" FOREIGN KEY ("campId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_duels" ADD CONSTRAINT "barbarian_duels_attackerCampId_fkey" FOREIGN KEY ("attackerCampId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_duels" ADD CONSTRAINT "barbarian_duels_defenderCampId_fkey" FOREIGN KEY ("defenderCampId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_camp_trades" ADD CONSTRAINT "barbarian_camp_trades_fromCampId_fkey" FOREIGN KEY ("fromCampId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_camp_trades" ADD CONSTRAINT "barbarian_camp_trades_toCampId_fkey" FOREIGN KEY ("toCampId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_armies" ADD CONSTRAINT "barbarian_armies_campId_fkey" FOREIGN KEY ("campId") REFERENCES "barbarian_camps"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_battles" ADD CONSTRAINT "barbarian_battles_targetCampId_fkey" FOREIGN KEY ("targetCampId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_attacks" ADD CONSTRAINT "barbarian_attacks_campId_fkey" FOREIGN KEY ("campId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "barbarian_attack_alerts" ADD CONSTRAINT "barbarian_attack_alerts_campId_fkey" FOREIGN KEY ("campId") REFERENCES "barbarian_camps"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "player_quests" ADD CONSTRAINT "player_quests_cityId_fkey" FOREIGN KEY ("cityId") REFERENCES "cities"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rally_participants" ADD CONSTRAINT "rally_participants_rallyId_fkey" FOREIGN KEY ("rallyId") REFERENCES "rally_attacks"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "player_achievements" ADD CONSTRAINT "player_achievements_achievementId_fkey" FOREIGN KEY ("achievementId") REFERENCES "achievements"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "alliance_objective_contributions" ADD CONSTRAINT "alliance_objective_contributions_objectiveId_fkey" FOREIGN KEY ("objectiveId") REFERENCES "alliance_objectives"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "moderation_actions" ADD CONSTRAINT "moderation_actions_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_blocks" ADD CONSTRAINT "user_blocks_blockerUserId_fkey" FOREIGN KEY ("blockerUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_blocks" ADD CONSTRAINT "user_blocks_blockedUserId_fkey" FOREIGN KEY ("blockedUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

