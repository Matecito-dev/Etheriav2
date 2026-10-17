using System;
using UnityEngine;

namespace Etheria.Runtime.Audio
{
    /// <summary>
    /// Editable catalog of the local audio assets used by Etheria. Keep clip assignments in this
    /// asset so designers can replace sounds without changing runtime code.
    /// </summary>
    [CreateAssetMenu(menuName = "Etheria/Audio Library", fileName = "EtheriaAudioLibrary")]
    public sealed class EtheriaAudioLibrary : ScriptableObject
    {
        [Header("Music")]
        [SerializeField] private AudioClip[] musicTracks = Array.Empty<AudioClip>();

        [Header("Ambience")]
        [SerializeField] private AudioClip villageWaterLoop;
        [SerializeField] private AudioClip rainLoop;
        [SerializeField] private AudioClip windLoop;
        [SerializeField] private AudioClip thunderAccent;

        [Header("Interface and actions")]
        [SerializeField] private AudioClip interfaceClick;
        [SerializeField] private AudioClip genericEffect;
        [SerializeField] private AudioClip constructionStarted;
        [SerializeField] private AudioClip battleStarted;
        [SerializeField] private AudioClip constructionSiteLoop;

        [Header("Village accents")]
        [SerializeField] private AudioClip[] woodenBuildingCues = Array.Empty<AudioClip>();
        [SerializeField] private AudioClip[] stoneBuildingCues = Array.Empty<AudioClip>();
        [SerializeField] private AudioClip[] metalBuildingCues = Array.Empty<AudioClip>();
        [SerializeField] private AudioClip[] bellBuildingCues = Array.Empty<AudioClip>();

        [Header("Construction accents")]
        [SerializeField] private AudioClip[] generalConstructionCues = Array.Empty<AudioClip>();
        [SerializeField] private AudioClip[] woodenConstructionCues = Array.Empty<AudioClip>();
        [SerializeField] private AudioClip[] stoneConstructionCues = Array.Empty<AudioClip>();

        public AudioClip[] MusicTracks => musicTracks ?? Array.Empty<AudioClip>();
        public AudioClip VillageWaterLoop => villageWaterLoop;
        public AudioClip RainLoop => rainLoop;
        public AudioClip WindLoop => windLoop;
        public AudioClip ThunderAccent => thunderAccent;
        public AudioClip InterfaceClick => interfaceClick;
        public AudioClip GenericEffect => genericEffect;
        public AudioClip ConstructionStarted => constructionStarted;
        public AudioClip BattleStarted => battleStarted;
        public AudioClip ConstructionSiteLoop => constructionSiteLoop;

        public void LoadFromResources()
        {
            musicTracks = Resources.LoadAll<AudioClip>("EtheriaAudio/music");
            Array.Sort(musicTracks, CompareMusicTracks);

            var effects = Resources.LoadAll<AudioClip>("EtheriaAudio/sfx");
            interfaceClick = Find(effects, "ui-click");
            genericEffect = Find(effects, "effects-sprite");
            constructionStarted = Find(effects, "construction");
            battleStarted = Find(effects, "battle-clash");

            villageWaterLoop = Find(Resources.LoadAll<AudioClip>("EtheriaAudio/ambience"), "village-water-flowing");
            var ambienceClips = Resources.LoadAll<AudioClip>("EtheriaAudio/ambience");
            rainLoop = Find(ambienceClips, "rain-loop");
            windLoop = Find(ambienceClips, "gentle-wind");
            thunderAccent = Find(ambienceClips, "thunder-clap");

            var buildingClips = Resources.LoadAll<AudioClip>("EtheriaAudio/village/buildings");
            bellBuildingCues = Filter(buildingClips, "bell_");
            stoneBuildingCues = Filter(buildingClips, "stone_");
            metalBuildingCues = Filter(buildingClips, "metal_hit_");
            woodenBuildingCues = Filter(buildingClips, "wood_hit_");

            var constructionClips = Resources.LoadAll<AudioClip>("EtheriaAudio/village/construction");
            constructionSiteLoop = Find(constructionClips, "construction-site");
            generalConstructionCues = Filter(constructionClips, "hammer_");
            woodenConstructionCues = Filter(constructionClips, "wood_hammer_");
            stoneConstructionCues = Filter(constructionClips, "stone_");
        }

        public AudioClip PickBuildingCue(string buildingType)
        {
            var key = (buildingType ?? string.Empty).ToUpperInvariant();
            if (key.Contains("TOWN_HALL") || key.Contains("ALLIANCE") || key.Contains("LIBRARY") || key.Contains("MARKET"))
                return Pick(bellBuildingCues);
            if (key.Contains("MINE") || key.Contains("QUARRY"))
                return Pick(stoneBuildingCues);
            if (key.Contains("BARRACKS") || key.Contains("TOWER"))
                return Pick(metalBuildingCues);
            if (key.Contains("LUMBER") || key.Contains("FARM") || key.Contains("STABLE") || key.Contains("STORAGE"))
                return Pick(woodenBuildingCues);
            return null;
        }

        public AudioClip PickConstructionCue(string buildingType)
        {
            var key = (buildingType ?? string.Empty).ToUpperInvariant();
            if (key.Contains("MINE") || key.Contains("QUARRY") || key.Contains("STONE"))
                return Pick(stoneConstructionCues);
            if (key.Contains("LUMBER") || key.Contains("WOOD") || key.Contains("FARM") || key.Contains("STABLE"))
                return Pick(woodenConstructionCues);
            return Pick(generalConstructionCues);
        }

        private static AudioClip Pick(AudioClip[] clips)
        {
            if (clips == null || clips.Length == 0) return null;
            var available = 0;
            for (var i = 0; i < clips.Length; i++)
                if (clips[i] != null) available++;
            if (available == 0) return null;

            var choice = UnityEngine.Random.Range(0, available);
            for (var i = 0; i < clips.Length; i++)
            {
                if (clips[i] == null) continue;
                if (choice-- == 0) return clips[i];
            }
            return null;
        }

        private static AudioClip Find(AudioClip[] clips, string clipName)
        {
            if (clips == null) return null;
            foreach (var clip in clips)
                if (clip != null && string.Equals(clip.name, clipName, StringComparison.OrdinalIgnoreCase)) return clip;
            return null;
        }

        private static AudioClip[] Filter(AudioClip[] clips, string prefix)
        {
            if (clips == null) return Array.Empty<AudioClip>();
            var matches = new System.Collections.Generic.List<AudioClip>();
            foreach (var clip in clips)
                if (clip != null && clip.name.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) matches.Add(clip);
            matches.Sort((left, right) => string.CompareOrdinal(left.name, right.name));
            return matches.ToArray();
        }

        private static int CompareMusicTracks(AudioClip left, AudioClip right)
        {
            var leftNumber = LeadingNumber(left != null ? left.name : string.Empty);
            var rightNumber = LeadingNumber(right != null ? right.name : string.Empty);
            var compare = leftNumber.CompareTo(rightNumber);
            return compare != 0 ? compare : string.CompareOrdinal(left?.name, right?.name);
        }

        private static int LeadingNumber(string value)
        {
            var length = 0;
            while (length < value.Length && char.IsDigit(value[length])) length++;
            return length > 0 && int.TryParse(value.Substring(0, length), out var number) ? number : int.MaxValue;
        }
    }
}
