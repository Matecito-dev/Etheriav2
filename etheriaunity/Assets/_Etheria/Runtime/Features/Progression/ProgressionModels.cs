using System;

namespace Etheria.Runtime.Features.Progression
{
    [Serializable] public sealed class QuestsResponseDto { public ProgressQuestDto[] quests; }
    [Serializable] public sealed class DailyQuestsResponseDto { public ProgressQuestDto[] quests; public string nextReset; }
    [Serializable] public sealed class ProgressQuestDto
    {
        public string id; public string questId; public string type; public string titleKey; public string summaryKey;
        public int target; public int progress; public string status; public string date; public string claimedAt;
        public ProgressRewardDto reward;
    }
    [Serializable] public sealed class ProgressRewardDto
    {
        public long gold; public long wood; public long stone; public long food; public long gems;
    }

    [Serializable] public sealed class CurrentEventResponseDto
    {
        public ProgressEventDto current; public ProgressEventDto today; public ProgressEventDto next; public ProgressEventScheduleDto[] schedule;
    }
    [Serializable] public sealed class ProgressEventDto
    {
        public string id; public string name; public string summary; public string icon; public string color;
        public int dayOfWeek; public string startsAt; public string endsAt; public ProgressEventEffectDto effect;
    }
    [Serializable] public sealed class ProgressEventScheduleDto
    {
        public string id; public string name; public string summary; public string icon; public string color; public int dayOfWeek;
    }
    [Serializable] public sealed class ProgressEventEffectDto { public string type; public float value; }

    [Serializable] public sealed class RankingsResponseDto
    {
        public string worldId; public string category; public string primaryMetric; public ProgressRankingDto[] rankings;
        public int page; public int limit; public int total; public bool hasMore; public int nextPage;
    }
    [Serializable] public sealed class ProgressRankingDto
    {
        public int rank; public string userId; public string playerName; public string cityName; public int cityCount;
        public bool isBot; public string cityId; public long power; public string primaryMetric;
        public long primaryValue; public bool isMe; public ProgressRankingStatsDto stats; public ProgressAllianceSummaryDto alliance;
    }
    [Serializable] public sealed class ProgressRankingStatsDto
    {
        public int pvpWins; public int pvpLosses; public int pvpUnitsKilled; public int pvpUnitsLost;
        public int defenseWins; public int defenseLosses; public int defenseUnitsKilled; public int defenseUnitsLost;
        public int caravansDelivered; public int marketOffersAccepted; public long resourcesSent; public long resourcesReceived;
        public int pveWins; public int pveLosses; public int pveCampWins; public int pveBotWins; public int pveUnitsKilled; public int pveUnitsLost;
        public int citiesFounded; public int buildingLevelsGained; public int technologiesCompleted;
    }
    [Serializable] public sealed class ProgressAllianceSummaryDto { public string id; public string name; public string tag; }

    [Serializable] public sealed class AchievementsResponseDto { public ProgressAchievementDto[] achievements; }
    [Serializable] public sealed class ProgressAchievementDto
    {
        public string key; public string title; public string summary; public string icon; public int points; public bool unlocked; public string unlockedAt;
    }
}
