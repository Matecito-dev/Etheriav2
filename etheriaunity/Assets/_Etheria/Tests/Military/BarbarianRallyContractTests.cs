using Etheria.Runtime.Models;
using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.Military
{
    public sealed class BarbarianRallyContractTests
    {
        [Test]
        public void CampDetailReadsDefensesAndEstimatedReward()
        {
            const string json = "{\"camp\":{\"id\":\"camp-1\",\"name\":\"Paso del Norte\",\"level\":4,\"archetype\":\"RAIDERS\",\"posX\":120,\"posY\":-85,\"status\":\"ACTIVE\"},\"army\":{\"units\":{\"WARRIOR\":18,\"ARCHER\":6,\"CAVALRY\":2,\"SIEGE\":0,\"SPY\":0},\"power\":920},\"estimatedReward\":{\"gold\":600,\"wood\":240,\"stone\":80,\"food\":400}}";
            var detail = JsonUtility.FromJson<BarbarianCampDetailResponseDto>(json);

            Assert.IsNotNull(detail);
            Assert.AreEqual("camp-1", detail.camp.id);
            Assert.AreEqual(4, detail.camp.level);
            Assert.AreEqual(18, detail.army.units.WARRIOR);
            Assert.AreEqual(920, detail.army.power);
            Assert.AreEqual(600, detail.estimatedReward.gold);
        }

        [Test]
        public void BarbarianAttackSerializesOnlyTheOwnedCityAndSupportedTroops()
        {
            var body = JsonUtility.ToJson(new BarbarianAttackRequestDto
            {
                cityId = "city-1",
                units = new[]
                {
                    new AttackUnitRequestDto { type = "WARRIOR", count = 12 },
                    new AttackUnitRequestDto { type = "SPY", count = 1 },
                },
            });

            StringAssert.Contains("\"cityId\":\"city-1\"", body);
            StringAssert.Contains("\"type\":\"WARRIOR\",\"count\":12", body);
            StringAssert.Contains("\"type\":\"SPY\",\"count\":1", body);
            StringAssert.DoesNotContain("targetCityId", body);
        }

        [Test]
        public void CityAndCampRallyRequestsDoNotSerializeTheOtherOptionalTargetAsNull()
        {
            var cityBody = JsonUtility.ToJson(new CreateCityRallyRequestDto
            {
                cityId = "city-1", targetCityId = "city-2", minutesUntilLaunch = 30,
            });
            var campBody = JsonUtility.ToJson(new CreateCampRallyRequestDto
            {
                cityId = "city-1", targetCampId = "camp-1", minutesUntilLaunch = 45,
            });

            StringAssert.Contains("\"targetCityId\":\"city-2\"", cityBody);
            StringAssert.DoesNotContain("targetCampId", cityBody);
            StringAssert.Contains("\"targetCampId\":\"camp-1\"", campBody);
            StringAssert.DoesNotContain("targetCityId", campBody);
        }

        [Test]
        public void ActiveRallyReadsParticipantCityAndSelectedUnits()
        {
            const string json = "{\"rallies\":[{\"id\":\"rally-1\",\"createdByCityId\":\"city-1\",\"targetCampId\":\"camp-1\",\"launchAt\":\"2026-10-13T15:30:00.000Z\",\"status\":\"OPEN\",\"participants\":[{\"id\":\"participant-1\",\"cityId\":\"city-2\",\"units\":[{\"type\":\"ARCHER\",\"count\":8}]}]}]}";
            var response = JsonUtility.FromJson<ActiveRalliesResponseDto>(json);

            Assert.IsNotNull(response);
            Assert.AreEqual(1, response.rallies.Length);
            Assert.AreEqual("camp-1", response.rallies[0].targetCampId);
            Assert.AreEqual("city-2", response.rallies[0].participants[0].cityId);
            Assert.AreEqual("ARCHER", response.rallies[0].participants[0].units[0].type);
            Assert.AreEqual(8, response.rallies[0].participants[0].units[0].count);
        }
    }
}
