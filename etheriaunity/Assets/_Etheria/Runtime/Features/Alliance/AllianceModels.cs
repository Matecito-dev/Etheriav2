using System;

namespace Etheria.Runtime.Features.Alliance
{
    [Serializable] public sealed class AllianceDashboardDto
    {
        public AllianceGateDto gate;
        public AllianceMembershipDto membership;
        public AllianceDto[] alliances;
        public AllianceMemberDto[] members;
        public AllianceDiplomacyDto[] diplomacy;
        public AllianceEventDto[] events;
        public AllianceEffectDto[] effects;
        public AllianceObjectiveDto[] objectives;
    }

    [Serializable] public sealed class AllianceGateDto { public bool allowed; public string reason; }
    [Serializable] public sealed class AllianceMembershipDto
    {
        public string id; public string allianceId; public string userId; public string worldId; public string role; public AllianceDto alliance;
    }
    [Serializable] public sealed class AllianceDto
    {
        public string id; public string name; public string tag; public string ownerUserId; public string publicIntro; public string forumText;
        public int honorScore; public int treatiesSigned; public int treatiesBroken; public string createdAt; public string updatedAt;
        public AllianceHeraldryDto heraldry;
    }
    [Serializable] public sealed class AllianceHeraldryDto
    {
        public string shape; public string primaryColor; public string secondaryColor; public string symbol; public string pattern;
    }
    [Serializable] public sealed class AllianceMemberDto { public string id; public string allianceId; public string userId; public string worldId; public string role; public string createdAt; }
    [Serializable] public sealed class AllianceDiplomacyDto
    {
        public string id; public string allianceAId; public string allianceBId; public string status; public string proposedByAllianceId;
        public string expiresAt; public string createdAt; public string acceptedAt; public string brokenAt; public string brokenByAllianceId;
    }
    [Serializable] public sealed class AllianceEventDto
    {
        public string id; public string allianceId; public string otherAllianceId; public string type; public string message; public bool @public; public string createdAt;
    }
    [Serializable] public sealed class AllianceEffectDto
    {
        public string id; public string allianceId; public string type; public float value; public string reason; public string expiresAt;
    }
    [Serializable] public sealed class AllianceObjectiveDto
    {
        public string id; public string allianceId; public string title; public string summary; public AllianceResourcesDto target; public AllianceResourcesDto progress;
        public string status; public string createdAt; public string expiresAt; public string completedAt;
    }
    [Serializable] public sealed class AllianceResourcesDto { public long gold; public long wood; public long stone; public long food; public long gems; }
    [Serializable] public sealed class AllianceCreateRequestDto { public string name; public string tag; }
    [Serializable] public sealed class AlliancePresentationRequestDto { public string publicIntro; public string forumText; }
    [Serializable] public sealed class AllianceHeraldryRequestDto { public AllianceHeraldryDto heraldry; }
    [Serializable] public sealed class AllianceRoleRequestDto { public string role; }
    [Serializable] public sealed class AlliancePeaceRequestDto { public string targetAllianceId; public int durationHours; }
    [Serializable] public sealed class AllianceContributionRequestDto { public string cityId; public AllianceResourcesDto resources; }
}
