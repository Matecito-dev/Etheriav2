using System;

namespace Etheria.Runtime.Features.Profile
{
    [Serializable] public sealed class PublicPlayerProfileDto
    {
        public string id; public string playerId; public string name; public string cityName; public string playerName; public string avatar;
        public PlayerHeraldryFieldsDto heraldry; public string race; public float posX; public float posY; public string createdAt;
        public long power; public string allianceName; public string allianceTag; public int rank; public ProfileWorldStatsDto worldStats;
    }
    [Serializable] public sealed class PlayerHeraldryFieldsDto
    {
        public string shape; public string pattern; public string symbol; public string primaryColor; public string secondaryColor;
    }
    [Serializable] public sealed class ProfileWorldStatsDto
    {
        public int pvpWins; public int pvpLosses; public int defenseWins; public int defenseLosses;
        public int caravansDelivered; public int marketOffersAccepted; public int pveWins; public int pveCampWins;
        public int citiesFounded; public int buildingLevelsGained; public int technologiesCompleted;
    }
    [Serializable] public sealed class PlayerHeraldryResponseDto { public PlayerHeraldryResponseUserDto user; }
    [Serializable] public sealed class PlayerHeraldryResponseUserDto
    {
        public string id; public string email; public string name; public string avatar; public PlayerHeraldryFieldsDto heraldry;
    }
}
