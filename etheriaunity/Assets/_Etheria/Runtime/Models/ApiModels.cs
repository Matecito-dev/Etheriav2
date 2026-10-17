using System;

namespace Etheria.Runtime.Models
{
    [Serializable] public sealed class AuthResponse { public UserDto user; public string cityId; public string worldId; }
    [Serializable] public sealed class MeResponse { public UserDto user; public string cityId; public string worldId; }
    [Serializable] public sealed class UserDto { public string id; public string email; public string name; public string avatar; public PlayerHeraldryDto heraldry; }
    [Serializable] public sealed class PlayerHeraldryDto { public string shape; public string primaryColor; public string secondaryColor; public string symbol; public string pattern; }
    [Serializable] public sealed class PlayerHeraldryRequestDto { public PlayerHeraldryDto heraldry; }
    [Serializable] public sealed class WorldsResponse { public WorldDto[] worlds; public RaceDto[] races; }
    [Serializable] public sealed class WorldDto
    {
        public string id; public string slug; public string name; public string description;
        public string status; public int playerCount; public string currentSeason; public OwnedCityDto[] cities;
    }
    [Serializable] public sealed class OwnedCityDto { public string id; public string worldId; public string name; public string race; }
    [Serializable] public sealed class RaceDto { public string id; public string name; public string description; }
    [Serializable] public sealed class BootstrapResponse { public CityIdentityDto city; public string cityId; public string worldId; public int tutorialStep; public bool created; }
    [Serializable] public sealed class CityIdentityDto { public string id; public string worldId; public string race; public string name; }
    [Serializable] public sealed class PlayInitialResponse
    {
        public CitySnapshotDto city; public UnreadCountsDto unreadCounts; public string serverTime;
        public string serverLocalTime; public string serverTimeZone; public int serverUtcOffsetMinutes;
    }
    [Serializable] public sealed class UnreadCountsDto { public int mail; public int gameReports; public int battleReports; }
    [Serializable] public sealed class MailMessagesResponseDto { public MailMessageDto[] inbox; public MailMessageDto[] sent; public int unreadCount; }
    [Serializable] public sealed class MailMessageDto
    {
        public string id; public string senderUserId; public string senderName; public string recipientUserId; public string recipientName;
        public string recipientCityId; public string recipientCityName; public string subject; public string body; public string readAt; public string createdAt;
    }
    [Serializable] public sealed class MailReadResponseDto { public bool success; public string id; public string readAt; }
    [Serializable] public sealed class MailSendRequestDto { public string recipientCityId; public string subject; public string body; }
    [Serializable] public sealed class GameReportsResponseDto { public GameReportDto[] reports; public int unreadCount; }
    [Serializable] public sealed class GameReportDto { public string id; public string type; public string title; public string summary; public string readAt; public string createdAt; }
    [Serializable] public sealed class BattleReportsResponseDto { public BattleReportDto[] reports; }
    [Serializable] public sealed class BattleReportDto
    {
        public string id; public string battleId; public string cityId; public string attackerCityId; public string defenderCityId;
        public string attackerName; public string defenderName; public string status; public bool read; public bool isBarbarian;
        public bool isBarbarianAttack; public string createdAt; public UnitLossMapDto attackerLosses; public UnitLossMapDto defenderLosses;
        public ResourceSnapshotDto loot;
    }
    [Serializable] public sealed class UnitLossMapDto
    {
        public int WARRIOR; public int ARCHER; public int CAVALRY; public int SIEGE;
        public int SPY; public int PIKEMAN; public int CROSSBOWMAN; public int CATAPULT;
    }
    [Serializable] public sealed class PublicCityListResponseDto { public PublicCityDto[] cities; }
    [Serializable] public sealed class PublicCityDto
    {
        public string id; public string name; public string userId; public string allianceId;
        public float posX; public float posY; public int power;
    }
    [Serializable] public sealed class AttackRequestDto { public string targetCityId; public AttackUnitRequestDto[] units; }
    [Serializable] public sealed class AttackUnitRequestDto { public string type; public int count; }
    [Serializable] public sealed class SendSpyRequestDto { public string spyCityId; public string targetCityId; }
    [Serializable] public sealed class ScoutRequestDto { public string cityId; public string targetType; public string targetId; }
    [Serializable] public sealed class ActiveBattlesResponseDto { public ActiveBattleDto[] battles; }
    [Serializable] public sealed class ActiveBattleDto
    {
        public string id; public string attackerCityId; public string defenderCityId; public string targetCampId;
        public string status; public string startedAt; public string arrivesAt; public string resolvedAt;
        public bool isBarbarian; public bool isReturning;
    }
    [Serializable] public sealed class EspionageMissionsResponseDto { public EspionageMissionDto[] missions; }
    [Serializable] public sealed class EspionageMissionDto
    {
        public string id; public string spyCityId; public string targetCityId; public string status;
        public string startedAt; public string arrivesAt; public string resolvedAt;
    }
    [Serializable] public sealed class MarketOffersResponseDto { public MarketOfferDto[] offers; }
    [Serializable] public sealed class MarketOfferDto
    {
        public string id; public string creatorUserId; public string creatorCityId;
        public string giveResource; public long giveAmount; public string wantResource; public long wantAmount;
        public float feeRate; public string status; public string expiresAt; public string createdAt;
        public string acceptedByUserId; public string acceptedByCityId; public string acceptedAt;
    }
    [Serializable] public sealed class CreateMarketOfferRequestDto
    {
        public string cityId; public string giveResource; public long giveAmount; public string wantResource; public long wantAmount;
    }
    [Serializable] public sealed class AcceptMarketOfferRequestDto { public string cityId; }
    [Serializable] public sealed class TradeResourcesDto { public long gold; public long wood; public long stone; public long food; public long gems; }
    [Serializable] public sealed class SendResourcesRequestDto { public string recipientCityId; public TradeResourcesDto resources; }
    [Serializable] public sealed class WorldMovementsResponseDto { public WorldMovementDto[] movements; }
    [Serializable] public sealed class WorldMovementDto
    {
        public string id; public string type; public string status; public string startedAt; public string arrivesAt; public string returnsAt;
        public MovementEndpointDto from; public MovementEndpointDto to;
    }
    [Serializable] public sealed class MovementEndpointDto { public string id; public string name; }
    [Serializable] public sealed class CitySnapshotDto
    {
        public string id; public string worldId; public string name; public string race;
        // play-initial serializes the authoritative city row, including its strategic position.
        public float posX; public float posY;
        public ResourceSnapshotDto resources; public ProductionSnapshotDto production; public StorageSnapshotDto storage;
        public BuildingSnapshotDto[] buildings; public QueueSnapshotDto[] buildQueues;
        public QueueSnapshotDto[] trainingQueues; public QueueSnapshotDto[] researchQueue;
        public BuildingAvailabilityDto[] buildingAvailability;
        public OwnedUnitSnapshotDto[] units; public UnitCatalogDto unitCatalog;
    }
    [Serializable] public sealed class ResourceSnapshotDto { public long gold; public long wood; public long stone; public long food; public long gems; }
    [Serializable] public sealed class ProductionSnapshotDto { public float goldPerHour; public float woodPerHour; public float stonePerHour; public float foodPerHour; }
    [Serializable] public sealed class StorageSnapshotDto { public long maxGold; public long maxWood; public long maxStone; public long maxFood; }
    [Serializable] public sealed class RenameCityRequestDto { public string name; }
    [Serializable] public sealed class BuildingSnapshotDto { public string id; public string type; public int level; public float positionX; public float positionY; }
    [Serializable] public sealed class BuildingAvailabilityDto
    {
        public string type;
        public string status;
        public string state;
        public string lifecycle;
        public string buildingId;
        public int level;
        public int targetLevel;
        public string reason;
        public BuildingCostDto cost;
        public SuggestedBuildPositionDto suggestedPosition;
    }
    [Serializable] public sealed class BuildingCostDto
    {
        public long gold; public long wood; public long stone; public long food; public long gems;
    }
    [Serializable] public sealed class SuggestedBuildPositionDto { public int x; public int y; }
    [Serializable] public sealed class CreateBuildingRequestDto { public string type; public int positionX; public int positionY; }
    [Serializable] public sealed class OwnedUnitSnapshotDto { public string type; public int count; public int level; }
    [Serializable] public sealed class UnitCatalogDto
    {
        public UnitDefinitionDto WARRIOR;
        public UnitDefinitionDto ARCHER;
        public UnitDefinitionDto CAVALRY;
        public UnitDefinitionDto SIEGE;
        public UnitDefinitionDto SPY;
        public UnitDefinitionDto PIKEMAN;
        public UnitDefinitionDto CROSSBOWMAN;
        public UnitDefinitionDto CATAPULT;

        public UnitDefinitionDto ForType(string type)
        {
            switch (type)
            {
                case "WARRIOR": return WARRIOR;
                case "ARCHER": return ARCHER;
                case "CAVALRY": return CAVALRY;
                case "SIEGE": return SIEGE;
                case "SPY": return SPY;
                case "PIKEMAN": return PIKEMAN;
                case "CROSSBOWMAN": return CROSSBOWMAN;
                case "CATAPULT": return CATAPULT;
                default: return null;
            }
        }
    }
    [Serializable] public sealed class UnitDefinitionDto
    {
        public string type;
        public bool unlocked;
        public string requiredTechId;
        public UnitStatsSnapshotDto stats;
        public UnitCostSnapshotDto costPerUnit;
        public int baseTrainingTimeSeconds;
    }
    [Serializable] public sealed class UnitStatsSnapshotDto
    {
        public int attack; public int defense; public int speed; public int carry; public int hp; public int armorPenetration;
    }
    [Serializable] public sealed class UnitCostSnapshotDto
    {
        public long gold; public long wood; public long stone; public long food; public long gems;
    }
    [Serializable] public sealed class TrainUnitsRequestDto { public string unitType; public int count; }
    [Serializable] public sealed class StartResearchRequestDto { public string techId; }
    [Serializable] public sealed class TechsResponseDto
    {
        public TechnologyOptionDto[] techs;
        public QueueSnapshotDto activeResearch;
        public QueueSnapshotDto[] researchQueue;
    }
    [Serializable] public sealed class TechnologyOptionDto
    {
        public string id;
        public string techId;
        public string name;
        public string description;
        public string category;
        public int currentLevel;
        public int maxLevel;
        public bool canResearch;
        public string researchBlockedReason;
        public ResearchCostDto nextLevelCost;
        public int nextLevelTime;
        public string[] prerequisites;
        public string[] mutuallyExclusive;
    }
    [Serializable] public sealed class ResearchCostDto
    {
        public long gold; public long wood; public long stone; public long food; public long gems;
    }
    [Serializable] public sealed class QueueSnapshotDto
    {
        public string id;
        public string type;
        public string buildingId;
        public string buildingType;
        public int targetLevel;
        public string unitType;
        public int count;
        public string techId;
        public string startedAt;
        public string completesAt;
        public bool isComplete;
    }

    [Serializable] public sealed class WorldTerrainManifestDto
    {
        public string format;
        public int formatVersion;
        public string worldId;
        public string terrainVersion;
        public string generator;
        public string generatorVersion;
        public string preset;
        public uint seed;
        public int cols;
        public int rows;
        public int width;
        public int height;
        public int chunkCells;
        public int chunkCols;
        public int chunkRows;
        public int[] supportedLodSteps;
        public int edgeSamples;
        public string[] layers;
        public string cacheKey;
    }

    /// <summary>Visual 16-bit elevation layer; it never replaces strategic EWM3/EWC1 data.</summary>
    [Serializable] public sealed class WorldVisualTerrainManifestDto
    {
        public string format;
        public int formatVersion;
        public string worldId;
        public int revision;
        public string version;
        public string contentHash;
        public string baseTerrainVersion;
        public int cols;
        public int rows;
        public int width;
        public int height;
        public uint seed;
        public int chunkCells;
        public int chunkCols;
        public int chunkRows;
        public int[] supportedLodSteps;
    }

    /// <summary>Public, viewport-limited entities returned by /city/world-map/viewport.</summary>
    [Serializable] public sealed class WorldMapViewportDto
    {
        public string worldId;
        public string entityRevision;
        public WorldMapMapDto map;
        public WorldMapCityDto[] cities;
        public WorldMapCampDto[] barbarianCamps;
        public WorldMapClusterDto[] clusters;
        public WorldMapMovementDto[] movements;
        public string zoomLevel;
        public string serverTime;
    }

    [Serializable] public sealed class WorldMapMapDto
    {
        public float width;
        public float height;
        public int terrainCols;
        public int terrainRows;
        public string terrainVersion;
    }

    [Serializable] public sealed class WorldMapCityDto
    {
        public string id;
        public string name;
        public string userId;
        public string worldId;
        public float posX;
        public float posY;
        public long power;
        public string race;
        public string allianceId;
        public string allianceName;
        public string allianceTag;
    }

    [Serializable] public sealed class WorldMapCampDto
    {
        public string id;
        public string name;
        public int level;
        public string archetype;
        public float posX;
        public float posY;
        public string zoneId;
        public string status;
        public string worldId;
    }

    [Serializable] public sealed class BarbarianCampDetailResponseDto
    {
        public BarbarianCampDetailDto camp;
        public BarbarianCampArmyDto army;
        public BarbarianCampRewardDto estimatedReward;
    }
    [Serializable] public sealed class BarbarianCampDetailDto
    {
        public string id; public string name; public int level; public string archetype;
        public float posX; public float posY; public string zoneId; public string status;
    }
    [Serializable] public sealed class BarbarianCampArmyDto
    {
        public BarbarianCampUnitCountsDto units; public int power;
    }
    [Serializable] public sealed class BarbarianCampUnitCountsDto
    {
        public int WARRIOR; public int ARCHER; public int CAVALRY; public int SIEGE;
        public int SPY; public int PIKEMAN; public int CROSSBOWMAN; public int CATAPULT;
    }
    [Serializable] public sealed class BarbarianCampRewardDto
    {
        public long gold; public long wood; public long stone; public long food;
    }
    [Serializable] public sealed class BarbarianAttackRequestDto { public string cityId; public AttackUnitRequestDto[] units; }
    [Serializable] public sealed class ActiveRalliesResponseDto { public RallySnapshotDto[] rallies; }
    [Serializable] public sealed class RallySnapshotDto
    {
        public string id; public string createdByCityId; public string targetCityId; public string targetCampId;
        public string launchAt; public string status; public string createdAt; public RallyParticipantSnapshotDto[] participants;
    }
    [Serializable] public sealed class RallyParticipantSnapshotDto
    {
        public string id; public string rallyId; public string userId; public string cityId; public AttackUnitRequestDto[] units; public string joinedAt;
    }
    [Serializable] public sealed class CreateCityRallyRequestDto { public string cityId; public string targetCityId; public int minutesUntilLaunch; }
    [Serializable] public sealed class CreateCampRallyRequestDto { public string cityId; public string targetCampId; public int minutesUntilLaunch; }
    [Serializable] public sealed class JoinRallyRequestDto
    {
        public string cityId; public AttackUnitRequestDto[] units;
    }

    [Serializable] public sealed class WorldMapClusterDto
    {
        public string id;
        public float posX;
        public float posY;
        public int cityCount;
        public int campCount;
        public long totalPower;
    }

    [Serializable] public sealed class WorldMapMovementDto
    {
        public string id;
        public bool isOwn;
        public string type;
        public string status;
        public WorldMapMovementEndpointDto from;
        public WorldMapMovementEndpointDto to;
        public string startedAt;
        public string arrivesAt;
        public string resolvedAt;
        public string returnsAt;
        public WorldMapPointDto[] path;
    }

    [Serializable] public sealed class WorldMapMovementEndpointDto
    {
        public float x;
        public float y;
        public string name;
    }

    /// <summary>Public static map layers returned for the visible rectangle by /world/layers/viewport.</summary>
    [Serializable] public sealed class WorldMapLayersViewportDto
    {
        public string worldId;
        public string terrainVersion;
        public WorldMapRegionMapWindowDto regionMap;
        public WorldMapRoadDto[] roads;
        public WorldMapRegionDto[] regions;
        public WorldMapPoiDto[] pois;
        public WorldMapDecorationDto[] decorations;
        public string trafficRevision;
        public float trafficCellSize = 300f;
        public WorldMapTrafficSegmentDto[] trafficSegments;
        public WorldMapLayerTruncatedDto truncated;
    }

    [Serializable] public sealed class WorldMapTrafficSegmentDto
    {
        public float x;
        public float y;
        public float tradeIntensity;
        public float militaryIntensity;
    }

    [Serializable] public sealed class WorldMapRegionMapWindowDto
    {
        public int cols;
        public int rows;
        public int globalCols;
        public int globalRows;
        public int originCol;
        public int originRow;
        public string ids;
    }

    [Serializable] public sealed class WorldMapRoadDto
    {
        public string id;
        public string kind;
        public WorldMapPointDto[] points;
        // Active authored designs can still contain the legacy `path` property.
        public WorldMapPointDto[] path;
    }

    [Serializable] public sealed class WorldMapRegionDto
    {
        public string id;
        public string name;
        public float centroidX;
        public float centroidY;
    }

    [Serializable] public sealed class WorldMapPoiDto
    {
        public string id;
        public string type;
        public string name;
        public float x;
        public float y;
    }

    [Serializable] public sealed class WorldMapDecorationDto
    {
        public string id;
        public string kind;
        public int variant;
        public float x;
        public float y;
    }

    [Serializable] public sealed class WorldMapLayerTruncatedDto
    {
        public bool roads;
        public bool pois;
        public bool decorations;
    }

    [Serializable] public struct WorldMapPointDto
    {
        public float x;
        public float y;
    }

    [Serializable] public sealed class LoginRequest { public string email; public string password; public bool remember; }
    [Serializable] public sealed class RegisterRequest { public string email; public string password; public string name; public string cityName; public bool remember; }
    [Serializable] public sealed class BootstrapRequest { public string worldId; public string cityId; public string race; public string cityName; }
}
