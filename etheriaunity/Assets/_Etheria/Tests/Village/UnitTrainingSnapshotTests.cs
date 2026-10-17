using Etheria.Runtime.Models;
using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.Village
{
    public sealed class UnitTrainingSnapshotTests
    {
        [Test]
        public void PlayInitialReadsServerCatalogAndOwnedUnits()
        {
            const string json = "{\"city\":{\"units\":[{\"type\":\"WARRIOR\",\"count\":7,\"level\":1}],\"unitCatalog\":{\"WARRIOR\":{\"type\":\"WARRIOR\",\"unlocked\":true,\"requiredTechId\":null,\"stats\":{\"attack\":18,\"defense\":15,\"speed\":160,\"carry\":20,\"hp\":120,\"armorPenetration\":0},\"costPerUnit\":{\"gold\":20,\"wood\":30,\"stone\":0,\"food\":10,\"gems\":0},\"baseTrainingTimeSeconds\":30}}}}";
            var snapshot = JsonUtility.FromJson<PlayInitialResponse>(json);

            Assert.IsNotNull(snapshot);
            Assert.IsNotNull(snapshot.city);
            Assert.AreEqual(7, snapshot.city.units[0].count);
            var warrior = snapshot.city.unitCatalog.ForType("WARRIOR");
            Assert.IsNotNull(warrior);
            Assert.IsTrue(warrior.unlocked);
            Assert.AreEqual(20, warrior.costPerUnit.gold);
            Assert.AreEqual(18, warrior.stats.attack);
            Assert.AreEqual(30, warrior.baseTrainingTimeSeconds);
        }

        [Test]
        public void TrainingRequestMatchesExistingApiContract()
        {
            var body = JsonUtility.ToJson(new TrainUnitsRequestDto { unitType = "ARCHER", count = 12 });
            StringAssert.Contains("\"unitType\":\"ARCHER\"", body);
            StringAssert.Contains("\"count\":12", body);
        }
    }
}
