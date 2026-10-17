// Install tsx's CommonJS TypeScript hook inside this thread; unlike its default
// ESM hook, it also remaps source `.js` specifiers to neighboring `.ts` files.
require("tsx/cjs/api").register();
require("./worldTerrainGenerationWorker.ts");
