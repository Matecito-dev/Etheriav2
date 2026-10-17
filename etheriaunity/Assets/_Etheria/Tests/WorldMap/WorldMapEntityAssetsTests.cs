using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.WorldMap
{
    public sealed class WorldMapEntityAssetsTests
    {
        [TestCase("WorldMapEntities/KayKitAdventurers/Knight", "Walking_A")]
        [TestCase("WorldMapEntities/KayKitAdventurers/Barbarian", "Idle")]
            [TestCase("WorldMapEntities/KayKitAdventurers/Barbarian", "Walking_A")]
        public void CharacterResourcesExposeTheirRuntimeLoopClip(string resourcePath, string clipName)
        {
            var model = Resources.Load<GameObject>(resourcePath);
            Assert.That(model, Is.Not.Null, "The model must be available from the runtime Resources path.");

            var animation = model.GetComponentInChildren<Animation>(true);
            Assert.That(animation, Is.Not.Null, "The character must import with the Legacy Animation component.");
            var clip = animation.GetClip(clipName);
            Assert.That(clip, Is.Not.Null, "The expected loop clip must be included in the imported GLB.");
            Assert.That(clip.legacy, Is.True, "The clip must be playable by Unity's Legacy Animation component.");
            Assert.That(clip.length, Is.GreaterThan(0f), "The loop clip must contain a non-zero animation duration.");
        }

        [Test]
        public void BarbarianCampTentIsAvailableToTheRuntimeRenderer()
        {
            var tent = Resources.Load<GameObject>("WorldMapEntities/KayKitMedievalHex/tent");
            Assert.That(tent, Is.Not.Null, "The GLTF and companion files must import as a runtime prefab.");
        }
    }
}
