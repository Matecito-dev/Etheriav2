import { execFileSync } from "node:child_process";
import { copyFile, mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../..");
const sourcePacks = path.join(root, "asset-library/source-packs");
const outputRoot = path.join(root, "apps/web/public/assets/ui/etheria");
const manifestOutput = path.join(root, "apps/web/src/data/etheriaGameIcons.ts");

// This curated library is the first 141-icon game set. Keep the complete 4k+
// upstream catalog in asset-library; the browser only serves these selected files.
const selectedIcons = [
  ["archer", "delapouite"], ["barracks", "delapouite"], ["book-pile", "delapouite"],
  ["bow-arrow", "delapouite"], ["calendar", "delapouite"], ["castle-ruins", "delapouite"],
  ["castle", "delapouite"], ["coins-pile", "delapouite"], ["flag-objective", "delapouite"],
  ["grain-bundle", "delapouite"], ["hammer-break", "delapouite"], ["horse-head", "delapouite"],
  ["imperial-crown", "delapouite"], ["person", "delapouite"], ["scroll-quill", "delapouite"],
  ["spy", "delapouite"], ["swords-power", "delapouite"], ["stone-pile", "delapouite"],
  ["templar-shield", "delapouite"], ["trophy-cup", "delapouite"], ["village", "delapouite"],
  ["war-axe", "delapouite"], ["wood-pile", "delapouite"], ["hourglass", "lorc"],
  ["hazard-sign", "lorc"], ["ringing-bell", "lorc"], ["scales", "lorc"],
  ["snowflake-1", "lorc"], ["speaker", "delapouite"],
  ["achievement", "skoll"], ["anchor", "lorc"], ["apple-core", "delapouite"],
  ["axe-swing", "lorc"], ["barbarian", "delapouite"], ["barn", "delapouite"],
  ["barrel", "delapouite"], ["bear-head", "delapouite"], ["blacksmith", "delapouite"],
  ["book-cover", "delapouite"], ["bookmark", "lorc"], ["bread", "delapouite"],
  ["bridge", "lorc"], ["bullseye", "skoll"], ["cancel", "sbed"], ["campfire", "lorc"],
  ["caravan", "delapouite"], ["checklist", "delapouite"], ["chest", "delapouite"],
  ["church", "delapouite"], ["compass", "lorc"], ["conversation", "lorc"],
  ["crossbow", "carl-olsen"], ["crossed-swords", "lorc"], ["crown-of-thorns", "lorc"],
  ["crystal-ball", "lorc"], ["defensive-wall", "heavenly-dog"], ["direction-sign", "delapouite"],
  ["dragon-head", "faithtoken"], ["eagle-emblem", "lorc"], ["envelope", "lorc"],
  ["expand", "delapouite"], ["eye-shield", "lorc"], ["farm-tractor", "delapouite"],
  ["farmer", "delapouite"], ["feather", "lorc"], ["field", "lorc"],
  ["fishing-boat", "delapouite"], ["flame", "carl-olsen"], ["footprint", "lorc"],
  ["footsteps", "skoll"], ["forest", "delapouite"], ["gate", "delapouite"],
  ["gear-hammer", "lorc"], ["globe", "lorc"], ["gems", "lorc"], ["gold-bar", "willdabeast"],
  ["gold-mine", "delapouite"], ["gold-nuggets", "delapouite"], ["gold-stack", "delapouite"],
  ["hand", "lorc"], ["heart-plus", "zeromancer"], ["helmet", "sbed"],
  ["holy-symbol", "lorc"], ["horseshoe", "delapouite"], ["house", "delapouite"],
  ["island", "delapouite"], ["king", "lorc"], ["lantern", "lorc"],
  ["laurel-crown", "lorc"], ["lion", "lorc"], ["mailbox", "delapouite"],
  ["magnifying-glass", "lorc"], ["meat", "lorc"], ["medal-skull", "lorc"],
  ["mining", "lorc"], ["mountain-climbing", "caro-asercion"], ["mountains", "lorc"],
  ["move", "delapouite"], ["oak", "lorc"], ["open-book", "lorc"],
  ["orc-head", "delapouite"], ["ore", "faithtoken"], ["palisade", "delapouite"],
  ["pin", "delapouite"], ["pine-tree", "lorc"], ["quill", "lorc"],
  ["rake", "delapouite"], ["resize", "delapouite"], ["ribbon", "lorc"],
  ["river", "delapouite"], ["road", "delapouite"], ["save", "delapouite"],
  ["scroll-unfurled", "lorc"], ["scythe", "lorc"], ["share", "delapouite"],
  ["shield-bash", "delapouite"], ["ship-wheel", "delapouite"], ["shop", "delapouite"],
  ["shopping-cart", "delapouite"], ["sickle", "delapouite"], ["siege-tower", "delapouite"],
  ["star-medal", "delapouite"], ["stable", "delapouite"], ["stack", "delapouite"],
  ["stone-wall", "delapouite"], ["sword-brandish", "delapouite"], ["sword-clash", "lorc"],
  ["swordman", "cathelineau"], ["temple-gate", "delapouite"], ["torch", "delapouite"],
  ["trade", "lorc"], ["treasure-map", "lorc"], ["trophy", "lorc"],
  ["watchtower", "delapouite"], ["waterfall", "delapouite"], ["wheat", "lorc"],
  ["windmill", "delapouite"], ["wolf-head", "lorc"], ["wooden-crate", "delapouite"],
  ["wooden-door", "lorc"], ["world", "lorc"],
];

const aliases = {
  axe: "war-axe",
  alliance: "eagle-emblem",
  bell: "ringing-bell",
  bow: "bow-arrow",
  combat: "swords-power",
  crown: "imperial-crown",
  cavalry: "horse-head",
  food: "grain-bundle",
  gem: "gems",
  gold: "gold-stack",
  hammer: "hammer-break",
  hazard: "hazard-sign",
  mail: "envelope",
  map: "treasure-map",
  market: "scales",
  medal: "star-medal",
  ruins: "castle-ruins",
  research: "open-book",
  scroll: "scroll-unfurled",
  shield: "templar-shield",
  snowflake: "snowflake-1",
  summary: "laurel-crown",
  flag: "flag-objective",
  trophy: "trophy-cup",
  wood: "wood-pile",
  stone: "stone-pile",
};

const sourceIcons = path.join(sourcePacks, "game-icons-full");
const iconRoot = path.join(outputRoot, "icons/game-icons");
const tiddybub = path.join(sourcePacks, "tiddybub-2d-assets/ui");
const sourceRevision = (repo) => execFileSync("git", ["-C", repo, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();
const gameIconsRevision = sourceRevision(sourceIcons);
const tiddybubRevision = sourceRevision(path.join(sourcePacks, "tiddybub-2d-assets"));

const preparedIcons = [];
for (const [slug, author] of selectedIcons) {
  const source = path.join(sourceIcons, author, `${slug}.svg`);
  let svg = await readFile(source, "utf8");
  const before = svg;
  svg = svg.replace(/<path\b(?=[^>]*\bd=["']M0 0h512v512H0z["'])[^>]*\/>/, "");
  if (svg === before) throw new Error(`No se encontró el fondo opaco esperado para ${author}/${slug}.svg`);
  preparedIcons.push({ slug, author, svg });
}
if (new Set(selectedIcons.map(([slug]) => slug)).size !== selectedIcons.length) {
  throw new Error("La selección de Game Icons contiene nombres duplicados.");
}

await mkdir(iconRoot, { recursive: true });
for (const { slug, author, svg } of preparedIcons) {
  const destination = path.join(iconRoot, author, `${slug}.svg`);
  await mkdir(path.dirname(destination), { recursive: true });
  await writeFile(destination, svg);
}

const kenneySource = path.join(tiddybub, "game-icons/PNG/White/2x");
const kenneyOutput = path.join(outputRoot, "icons/kenney");
await mkdir(kenneyOutput, { recursive: true });
const kenneyFiles = (await readdir(kenneySource)).filter((name) => name.toLowerCase().endsWith(".png"));
for (const name of kenneyFiles) await copyFile(path.join(kenneySource, name), path.join(kenneyOutput, name));

const rpgSource = path.join(tiddybub, "ui-pack-rpg-expansion/PNG");
const rpgOutput = path.join(outputRoot, "rpg-expansion");
await mkdir(rpgOutput, { recursive: true });
for (const name of (await readdir(rpgSource)).filter((file) => file.endsWith(".png"))) {
  await copyFile(path.join(rpgSource, name), path.join(rpgOutput, name));
}

const borderSource = path.join(tiddybub, "fantasy-ui-borders/PNG/Default/Transparent center");
const borderOutput = path.join(outputRoot, "fantasy-borders");
await mkdir(borderOutput, { recursive: true });
const borderFiles = (await readdir(borderSource)).filter((name) => name.endsWith(".png"));
for (const name of borderFiles) await copyFile(path.join(borderSource, name), path.join(borderOutput, name));

const iconPaths = Object.fromEntries(preparedIcons.map(({ slug, author }) => [
  slug,
  `/assets/ui/etheria/icons/game-icons/${author}/${slug}.svg`,
]));
for (const [alias, slug] of Object.entries(aliases)) {
  const entry = preparedIcons.find((icon) => icon.slug === slug);
  if (!entry) throw new Error(`El alias ${alias} apunta a un icono que no fue importado: ${slug}`);
  iconPaths[alias] = `/assets/ui/etheria/icons/game-icons/${entry.author}/${slug}.svg`;
}
const iconEntries = Object.entries(iconPaths).sort(([a], [b]) => a.localeCompare(b));
await writeFile(
  manifestOutput,
  `// Generated by apps/web/scripts/import-etheria-ui-assets.mjs.\nexport const GAME_ICON_PATHS = ${JSON.stringify(Object.fromEntries(iconEntries), null, 2)} as const;\n`,
);

const attribution = [
  "# Etheria UI kit — assets importados",
  "",
  `Fecha de importación: ${new Date().toISOString().slice(0, 10)}.`,
  "",
  "## Game Icons",
  "",
  `Selección de ${preparedIcons.length} SVG de [Game-icons.net](https://game-icons.net), origen [game-icons/icons](https://github.com/game-icons/icons), revisión \`${gameIconsRevision}\`. Licencia predeterminada: [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Se retiró el rectángulo negro de fondo para permitir tintar la silueta con CSS; se conservan los diseños y autores originales. Dar crédito a cada autor y a Game-icons.net al distribuir Etheria.`,
  "",
  ...preparedIcons.map(({ slug, author }) => `- \`${slug}.svg\` — ${author}. [Fuente](https://github.com/game-icons/icons/blob/${gameIconsRevision}/${author}/${slug}.svg).`),
  "",
  "## Kenney Game Icons",
  "",
  `La variante PNG blanca 2× se copió desde Kenney UI / Game Icons, [CC0-1.0](https://creativecommons.org/publicdomain/zero/1.0/), contenida en Tiddybub/2d-assets en la revisión \`${tiddybubRevision}\`. Créditos opcionales: Kenney / kenney.nl.`,
  "",
  "## Kenney UI Pack — RPG Expansion",
  "",
  `Los PNG del marco, botones y barras se copiaron desde [Kenney UI Pack RPG Expansion](https://kenney.nl/assets/ui-pack-rpg-expansion), CC0-1.0; fuente Tiddybub/2d-assets en la revisión \`${tiddybubRevision}\`.`,
  "",
  "## Kenney Fantasy UI Borders",
  "",
  `Los PNG de bordes con centro transparente se copiaron desde [Kenney Fantasy UI Borders](https://kenney.nl/assets/fantasy-ui-borders), CC0-1.0; fuente Tiddybub/2d-assets en la revisión \`${tiddybubRevision}\`. Etheria los usa como marco 9-slice para mantener las esquinas al cambiar de tamaño.`,
  "",
  "Las colecciones fuente completas quedan en `asset-library/source-packs/` y no se sirven desde el juego.",
  "",
].join("\n");
await writeFile(path.join(outputRoot, "ATTRIBUTION.md"), attribution);

const manifest = {
  generatedAt: new Date().toISOString(),
  sources: {
    gameIcons: { repository: "https://github.com/game-icons/icons", revision: gameIconsRevision, license: "CC BY 3.0", count: preparedIcons.length },
    kenneyGameIcons: { source: "https://kenney.nl/assets/game-icons", license: "CC0-1.0", count: kenneyFiles.length },
    kenneyRpgExpansion: { source: "https://kenney.nl/assets/ui-pack-rpg-expansion", license: "CC0-1.0", count: (await readdir(rpgOutput)).length },
    kenneyFantasyBorders: { source: "https://kenney.nl/assets/fantasy-ui-borders", license: "CC0-1.0", count: borderFiles.length },
  },
  gameIcons: iconPaths,
};
await writeFile(path.join(outputRoot, "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);

console.log(`Importados ${preparedIcons.length} Game Icons, ${kenneyFiles.length} Kenney UI Icons, ${(await readdir(rpgOutput)).length} elementos de RPG Expansion y ${borderFiles.length} bordes 9-slice.`);
