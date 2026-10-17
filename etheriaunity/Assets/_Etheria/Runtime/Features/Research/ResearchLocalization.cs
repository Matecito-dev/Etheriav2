using System.Collections.Generic;

namespace Etheria.Runtime.Features.Research
{
    /// <summary>Spanish presentation strings mirrored from the existing web locale; server IDs remain authoritative.</summary>
    public static class ResearchLocalization
    {
        private static readonly Dictionary<string, string> Names = new Dictionary<string, string>
        {
            { "COLLECTION_EFFICIENT_I", "Recolección Eficiente I" },
            { "COLLECTION_EFFICIENT_II", "Recolección Eficiente II" },
            { "COLLECTION_EFFICIENT_III", "Recolección Eficiente III" },
            { "ADVANCED_STORAGE", "Almacenamiento Avanzado" },
            { "WARTIME_ECONOMY", "Economía de Guerra" },
            { "TRADE", "Rutas Comerciales" },
            { "WEAPON_FORGE_I", "Forja de Armas I" },
            { "WEAPON_FORGE_II", "Forja de Armas II" },
            { "REINFORCED_BOWS", "Arcos Reforzados" },
            { "HORSE_BREEDING", "Cría de Caballos" },
            { "HEAVY_CAVALRY", "Caballería Pesada" },
            { "SIEGE_ENGINEERING", "Ingeniería de Asedio" },
            { "BALLISTICS", "Balística" },
            { "GUERRILLA_TACTICS", "Tácticas de Guerrilla" },
            { "MASONRY", "Mampostería" },
            { "STONE_WALLS", "Muros de Piedra" },
            { "WATCHTOWER", "Red de Atalayas" },
            { "POISONED_ARROWS", "Flechas Envenenadas" },
            { "FORTIFICATIONS", "Fortificaciones" },
            { "SPY_NETWORK", "Red de Espionaje" },
            { "SPEC_SIEGE", "Maestría de Asedio" },
            { "SPEC_CAVALRY", "Maestría de Caballería" }
        };

        private static readonly Dictionary<string, string> Descriptions = new Dictionary<string, string>
        {
            { "COLLECTION_EFFICIENT_I", "Aumenta la producción de todos los recursos un 5%." },
            { "COLLECTION_EFFICIENT_II", "Aumenta la producción de todos los recursos un 10%." },
            { "COLLECTION_EFFICIENT_III", "Aumenta la producción de todos los recursos un 15%." },
            { "ADVANCED_STORAGE", "Aumenta la capacidad de almacenamiento un 20%." },
            { "WARTIME_ECONOMY", "Reduce los costos de entrenamiento de unidades un 15%." },
            { "TRADE", "Desbloquea el comercio en el mercado y aumenta la producción de oro un 10%." },
            { "WEAPON_FORGE_I", "Aumenta el ataque de todas las unidades un 10%." },
            { "WEAPON_FORGE_II", "Aumenta el ataque de todas las unidades un 15% y la penetración de armadura en 5." },
            { "REINFORCED_BOWS", "Ataque de arqueros +20% y bonus de alcance." },
            { "HORSE_BREEDING", "Desbloquea unidades de caballería. HP de caballería +15%." },
            { "HEAVY_CAVALRY", "Defensa de caballería +20% y ataque +10%." },
            { "SIEGE_ENGINEERING", "Desbloquea unidades de asedio. Ataque de asedio +15%." },
            { "BALLISTICS", "Penetración de armadura de asedio +15 y ataque +10%." },
            { "GUERRILLA_TACTICS", "Velocidad de todas las unidades +10%." },
            { "MASONRY", "Efectividad de defensa de Torre +25%." },
            { "STONE_WALLS", "Efectividad de fortificación de Torre +40%." },
            { "WATCHTOWER", "Daño de Torre +10 por ronda." },
            { "POISONED_ARROWS", "Daño de Torre +20 por ronda y ataque de Arqueros +10%." },
            { "FORTIFICATIONS", "Fortificaciones de Torre +50%." },
            { "SPY_NETWORK", "Desbloquea unidades de Espía." },
            { "SPEC_SIEGE", "Unidades de Asedio: ataque +30%, penetración de armadura +20, HP +20%." },
            { "SPEC_CAVALRY", "Unidades de Caballería: ataque +25%, velocidad +20%, HP +25%." }
        };

        public static string Name(string techId, string fallback)
        {
            return !string.IsNullOrEmpty(techId) && Names.TryGetValue(techId, out var value) ? value : fallback;
        }

        public static string Description(string techId, string fallback)
        {
            return !string.IsNullOrEmpty(techId) && Descriptions.TryGetValue(techId, out var value) ? value : fallback;
        }
    }
}