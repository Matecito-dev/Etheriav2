using System.Collections.Generic;
using Etheria.Runtime.Features.Village;
using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.Village
{
    public sealed class VillageBuildingCatalogTests
    {
        private VillageBuildingCatalog _catalog;
        private readonly List<GameObject> _models = new List<GameObject>();

        [SetUp]
        public void SetUp()
        {
            _catalog = ScriptableObject.CreateInstance<VillageBuildingCatalog>();
            var factions = new[] { "blue", "green", "red", "yellow" };
            var factionModels = new VillageFactionModels[factions.Length];
            foreach (var faction in factions)
            {
                var tiers = new GameObject[5];
                for (var tier = 0; tier < tiers.Length; tier++)
                {
                    tiers[tier] = new GameObject(faction + " tier " + tier);
                    _models.Add(tiers[tier]);
                }
                factionModels[System.Array.IndexOf(factions, faction)] = new VillageFactionModels
                {
                    faction = faction,
                    visualTiers = tiers
                };
            }
            _catalog.ReplaceEntries(new[]
            {
                new VillageBuildingModels { buildingType = "TOWN_HALL", factions = factionModels }
            });
        }

        [TearDown]
        public void TearDown()
        {
            foreach (var model in _models) Object.DestroyImmediate(model);
            _models.Clear();
            if (_catalog != null) Object.DestroyImmediate(_catalog);
        }

        [TestCase("HUMAN", "blue")]
        [TestCase("ELF", "green")]
        [TestCase("DWARF", "red")]
        [TestCase("ORC", "yellow")]
        [TestCase("unknown", "blue")]
        public void RaceSelectsExpectedFactionColor(string race, string expectedFaction)
        {
            Assert.AreEqual(expectedFaction, VillageBuildingCatalog.FactionForRace(race));
            Assert.IsTrue(_catalog.TryResolve("TOWN_HALL", race, 1, out var model));
            StringAssert.StartsWith(expectedFaction, model.name);
        }

        [TestCase(1, 0)]
        [TestCase(5, 0)]
        [TestCase(6, 1)]
        [TestCase(10, 1)]
        [TestCase(11, 2)]
        [TestCase(15, 2)]
        [TestCase(16, 3)]
        [TestCase(20, 3)]
        [TestCase(21, 4)]
        [TestCase(25, 4)]
        public void BuildingLevelSelectsFiveLevelArtBand(int level, int expectedTier)
        {
            Assert.IsTrue(_catalog.TryResolve("TOWN_HALL", "HUMAN", level, out var model));
            Assert.AreSame(_models[expectedTier], model);
        }

        [Test]
        public void UnknownBuildingTypeDoesNotReturnUnrelatedModel()
        {
            Assert.IsFalse(_catalog.TryResolve("UNKNOWN", "ORC", 1, out var model));
            Assert.IsNull(model);
        }
    }
}
