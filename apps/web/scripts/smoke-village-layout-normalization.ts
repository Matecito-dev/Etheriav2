import assert from "node:assert/strict";
import { normalizeVillageLayout } from "../src/lib/villageLayout";

const layout = normalizeVillageLayout({
  sceneObjects: [
    { id: "guard-spawn-smoke", kind: "npc_spawn", npcType: "guard", x: 0.4, z: 0.6, scale: 1, rotation: 0, source: "manual" },
    { id: "mist-smoke", kind: "ambient_effect", effectType: "mist", intensity: 1.4, x: 0.6, z: 0.4, scale: 1, rotation: 0, source: "manual" },
  ],
  editor: { layers: { npcSpawns: false, effects: false } },
});

assert.equal(layout.sceneObjects.length, 2);
assert.equal(layout.sceneObjects[0]?.kind, "npc_spawn");
assert.equal(layout.sceneObjects[1]?.kind, "ambient_effect");
assert.equal(layout.sceneObjects[1]?.intensity, 1.4);
assert.equal(layout.editor?.layers?.npcSpawns, false);
assert.equal(layout.editor?.layers?.effects, false);

console.log("Village layout normalization OK: guard spawns, ambient effects, intensity, and visibility layers.");
