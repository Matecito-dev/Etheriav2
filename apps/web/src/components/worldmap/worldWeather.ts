import * as THREE from "three";
import { GLTFLoader, type GLTF } from "three/addons/loaders/GLTFLoader.js";

export type WorldWeatherType = "CLEAR" | "CLOUDY" | "RAIN" | "STORM" | "SNOW" | "FOG" | "SANDSTORM";
export type WorldWeatherOverride = { type: WorldWeatherType; intensity: number } | null;
export type WeatherTerrain = {
  cols: number; rows: number; width: number; height: number;
  heights: Uint8Array; cells: Uint8Array; moisture: Uint8Array;
};
export type WorldWeatherVisualState = {
  type: WorldWeatherType;
  intensity: number;
  cloudCover: number;
  windX: number;
  windZ: number;
  temperature: number;
  fogIntensity: number;
  rainIntensity: number;
  snowIntensity: number;
  dustIntensity: number;
  lightning: number;
  regionX: number;
  regionZ: number;
  validFrom: number;
  validUntil: number;
};

const REGION_SIZE = 2_000;
const WEATHER_BUCKET_MS = 15 * 60 * 1_000;
const WEATHER_TRANSITION_MS = 7_500;
const HEIGHT_SCALE = 12;
const BIOMES = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"] as const;
const WEATHER_LOADER = new GLTFLoader();
const WEATHER_MODELS = new Map<string, Promise<GLTF>>();

function hash32(value: string) {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) hash = Math.imul(hash ^ value.charCodeAt(i), 16777619);
  return hash >>> 0;
}

function random01(value: string) { return hash32(value) / 0xffffffff; }
function clamp(value: number, min: number, max: number) { return Math.max(min, Math.min(max, value)); }
function lerp(a: number, b: number, t: number) { return a + (b - a) * t; }
function smoothstep(value: number) { const t = clamp(value, 0, 1); return t * t * (3 - 2 * t); }
function wrap(value: number, min: number, max: number) { const range = Math.max(1, max - min); return ((value - min) % range + range) % range + min; }

function sampleTerrain(terrain: WeatherTerrain, x: number, z: number) {
  const col = clamp(Math.floor((x / terrain.width + 0.5) * terrain.cols), 0, terrain.cols - 1);
  const row = clamp(Math.floor((z / terrain.height + 0.5) * terrain.rows), 0, terrain.rows - 1);
  const index = row * terrain.cols + col;
  return {
    biome: BIOMES[terrain.cells[index]] ?? "PLAINS",
    moisture: (terrain.moisture[index] ?? 128) / 255,
    elevation: (terrain.heights[index] ?? 0) * HEIGHT_SCALE,
  };
}

function weatherFor(type: WorldWeatherType, humidity: number, roll: number, temperature: number, windX: number, windZ: number, regionX: number, regionZ: number, validFrom: number): WorldWeatherVisualState {
  const intensity = type === "CLEAR" ? 0 : clamp(0.42 + roll * 0.55, 0.2, 1);
  const cloudCover = type === "CLEAR" ? 0.16 + roll * 0.13
    : type === "CLOUDY" ? 0.5 + roll * 0.28
      : type === "FOG" ? 0.44 + roll * 0.3
        : type === "RAIN" ? 0.72 + roll * 0.22
          : type === "STORM" ? 0.9 + roll * 0.1
            : type === "SNOW" ? 0.68 + roll * 0.25 : 0.84 + roll * 0.15;
  return {
    type, intensity, cloudCover: clamp(cloudCover, 0, 1), windX, windZ, temperature,
    fogIntensity: type === "FOG" ? clamp(0.28 + humidity * 0.58, 0.2, 0.9) : 0,
    rainIntensity: type === "RAIN" || type === "STORM" ? intensity : 0,
    snowIntensity: type === "SNOW" ? intensity : 0,
    dustIntensity: type === "SANDSTORM" ? intensity : 0,
    lightning: 0, regionX, regionZ, validFrom, validUntil: validFrom + WEATHER_BUCKET_MS,
  };
}

/** A shared, reproducible climate snapshot for the same world, region, season and 15-minute window. */
export function sampleWorldWeather(input: {
  worldId: string; seed: number; x: number; z: number; terrain: WeatherTerrain;
  season?: string | null; now?: number; override?: WorldWeatherOverride;
}): WorldWeatherVisualState {
  const now = input.now ?? Date.now();
  const bucket = Math.floor(now / WEATHER_BUCKET_MS);
  const validFrom = bucket * WEATHER_BUCKET_MS;
  const regionX = Math.floor((input.x + input.terrain.width / 2) / REGION_SIZE);
  const regionZ = Math.floor((input.z + input.terrain.height / 2) / REGION_SIZE);
  const regionKey = `${input.worldId}:${input.seed}:${regionX}:${regionZ}:${bucket}`;
  const climate = sampleTerrain(
    input.terrain,
    -input.terrain.width / 2 + (regionX + 0.5) * REGION_SIZE,
    -input.terrain.height / 2 + (regionZ + 0.5) * REGION_SIZE,
  );
  const season = input.season?.toUpperCase() ?? "SPRING";
  const seasonalTemperature = season === "WINTER" ? -5 : season === "SUMMER" ? 25 : season === "AUTUMN" ? 9 : 15;
  const temperature = seasonalTemperature - climate.elevation / 190;
  const wetBiome = climate.biome === "FOREST" || climate.biome === "SWAMP" || climate.biome === "JUNGLE" || climate.biome === "TAIGA";
  const dryBiome = climate.biome === "DESERT" || climate.biome === "SAVANNA";
  const humidity = clamp(climate.moisture * 0.76 + (wetBiome ? 0.18 : 0) + (climate.biome === "WATER" ? 0.2 : 0), 0, 1);
  const roll = random01(`${regionKey}:weather`);
  const windAngle = random01(`${input.worldId}:${input.seed}:wind:${bucket}`) * Math.PI * 2;
  const windSpeed = 0.3 + random01(`${regionKey}:wind-speed`) * 0.7;
  const windX = Math.cos(windAngle) * windSpeed;
  const windZ = Math.sin(windAngle) * windSpeed;
  const rainChance = clamp(0.07 + humidity * 0.56 + (wetBiome ? 0.08 : 0), 0.06, 0.76);
  let type: WorldWeatherType;
  if (input.override) type = input.override.type;
  else if (dryBiome && humidity < 0.42 && roll < 0.12) type = "SANDSTORM";
  else if (temperature <= 1 && roll < rainChance * 0.75) type = "SNOW";
  else if (roll < rainChance * 0.13) type = "STORM";
  else if (roll < rainChance * 0.7) type = "RAIN";
  else if (wetBiome && roll < rainChance + 0.2) type = "FOG";
  else if (roll < 0.67 || humidity > 0.68) type = "CLOUDY";
  else type = "CLEAR";

  const snapshot = weatherFor(type, humidity, roll, temperature, windX, windZ, regionX, regionZ, validFrom);
  if (input.override) {
    const intensity = clamp(input.override.intensity, 0, 1);
    snapshot.intensity = intensity;
    snapshot.cloudCover = type === "CLEAR" ? 0.14 : clamp(0.18 + intensity * 0.78, 0, 1);
    snapshot.fogIntensity = type === "FOG" ? intensity : 0;
    snapshot.rainIntensity = type === "RAIN" || type === "STORM" ? intensity : 0;
    snapshot.snowIntensity = type === "SNOW" ? intensity : 0;
    snapshot.dustIntensity = type === "SANDSTORM" ? intensity : 0;
  }
  return snapshot;
}

function loadWeatherModel(path: string) {
  let promise = WEATHER_MODELS.get(path);
  if (!promise) {
    promise = WEATHER_LOADER.loadAsync(path).then((gltf) => {
      gltf.scene.traverse((object) => {
        const mesh = object as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.geometry.userData.sharedWeatherModel = true;
      });
      return gltf;
    }).catch((error) => { WEATHER_MODELS.delete(path); throw error; });
    WEATHER_MODELS.set(path, promise);
  }
  return promise;
}

type Particle = { x: number; y: number; z: number; phase: number; speed: number };
function makeParticles(count: number, seed: string): Particle[] {
  return Array.from({ length: count }, (_, index) => {
    const key = `${seed}:${index}`;
    return { x: random01(`${key}:x`) * 2 - 1, y: random01(`${key}:y`), z: random01(`${key}:z`) * 2 - 1, phase: random01(`${key}:phase`), speed: 0.65 + random01(`${key}:speed`) * 0.8 };
  });
}

export class WorldWeatherEffects {
  readonly group = new THREE.Group();
  private readonly precipRoot = new THREE.Group();
  private readonly cloudRoot = new THREE.Group();
  private readonly rainParticles: Particle[];
  private readonly snowParticles: Particle[];
  private readonly dustParticles: Particle[];
  private readonly rainGeometry: THREE.BufferGeometry;
  private readonly snowGeometry: THREE.BufferGeometry;
  private readonly dustGeometry: THREE.BufferGeometry;
  private readonly rain: THREE.LineSegments;
  private readonly snow: THREE.Points;
  private readonly dust: THREE.Points;
  private readonly cloudEntries: Array<{ root: THREE.Group; x: number; z: number; y: number; materials: THREE.Material[] }> = [];
  private readonly compact: boolean;
  private readonly worldId: string;
  private readonly seed: number;
  private readonly reducedMotion: boolean;
  private disposed = false;
  private elapsed = 0;
  private activeKey = "";
  private transitionStart = 0;
  private transitionFrom: WorldWeatherVisualState | null = null;
  private targetState: WorldWeatherVisualState | null = null;
  private visualState: WorldWeatherVisualState | null = null;
  private lastCloudCenterX: number | null = null;
  private lastCloudCenterZ: number | null = null;

  constructor(scene: THREE.Scene, options: { compact: boolean; worldId: string; seed: number; width: number; height: number }) {
    this.compact = options.compact; this.worldId = options.worldId; this.seed = options.seed;
    this.reducedMotion = typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const count = options.compact ? 260 : 920;
    this.rainParticles = makeParticles(count, `${this.worldId}:${this.seed}:rain`);
    this.snowParticles = makeParticles(Math.round(count * 0.78), `${this.worldId}:${this.seed}:snow`);
    this.dustParticles = makeParticles(Math.round(count * 0.55), `${this.worldId}:${this.seed}:dust`);
    this.rainGeometry = new THREE.BufferGeometry(); this.rainGeometry.userData.ownsWeatherResource = true;
    this.rainGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(count * 6), 3));
    const rainMaterial = new THREE.LineBasicMaterial({ color: 0xcbe8f5, transparent: true, opacity: 0, depthWrite: false, blending: THREE.AdditiveBlending });
    rainMaterial.userData.ownsWeatherResource = true;
    this.rain = new THREE.LineSegments(this.rainGeometry, rainMaterial); this.rain.frustumCulled = false; this.precipRoot.add(this.rain);
    this.snowGeometry = new THREE.BufferGeometry(); this.snowGeometry.userData.ownsWeatherResource = true;
    this.snowGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(this.snowParticles.length * 3), 3));
    const snowMaterial = new THREE.PointsMaterial({ color: 0xf4fbff, size: this.compact ? 11 : 15, transparent: true, opacity: 0, depthWrite: false, sizeAttenuation: true });
    snowMaterial.userData.ownsWeatherResource = true;
    this.snow = new THREE.Points(this.snowGeometry, snowMaterial); this.snow.frustumCulled = false; this.precipRoot.add(this.snow);
    this.dustGeometry = new THREE.BufferGeometry(); this.dustGeometry.userData.ownsWeatherResource = true;
    this.dustGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(this.dustParticles.length * 3), 3));
    const dustMaterial = new THREE.PointsMaterial({ color: 0xd0ad77, size: this.compact ? 10 : 14, transparent: true, opacity: 0, depthWrite: false, sizeAttenuation: true });
    dustMaterial.userData.ownsWeatherResource = true;
    this.dust = new THREE.Points(this.dustGeometry, dustMaterial); this.dust.frustumCulled = false; this.precipRoot.add(this.dust);
    this.group.add(this.cloudRoot, this.precipRoot); scene.add(this.group);
    void this.loadClouds();
  }

  private async loadClouds() {
    const paths = [
      "/assets/village/kaykit-medieval-hex/gltf/decoration/nature/cloud_big.gltf",
      "/assets/village/kaykit-medieval-hex/gltf/decoration/nature/cloud_small.gltf",
    ];
    const models = await Promise.all(paths.map((path) => loadWeatherModel(path).catch((error) => { console.warn(`[WorldWeather] no se pudo cargar la nube ${path}`, error); return null; })));
    if (this.disposed) return;
    const available = models.filter((model): model is GLTF => !!model);
    if (!available.length) return;
    const count = this.compact ? 10 : 24;
    for (let index = 0; index < count; index++) {
      const gltf = available[index % available.length];
      const root = new THREE.Group();
      const cloudMaterials: THREE.Material[] = [];
      const model = gltf.scene.clone(true);
      model.updateMatrixWorld(true);
      const bounds = new THREE.Box3().setFromObject(model), size = bounds.getSize(new THREE.Vector3()), center = bounds.getCenter(new THREE.Vector3());
      const scale = 1_850 / Math.max(0.001, size.x, size.z);
      model.scale.setScalar(scale); model.position.set(-center.x * scale, -center.y * scale, -center.z * scale);
      model.traverse((object) => {
        const mesh = object as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.castShadow = false; mesh.receiveShadow = false; mesh.renderOrder = 5;
        const originals = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
        const clones = originals.map((material) => {
          const cloned = material.clone(); cloned.userData.ownsWeatherResource = true; cloned.transparent = true; cloned.opacity = 0.32; cloned.depthWrite = false; cloned.userData.cloudIndex = index;
          cloudMaterials.push(cloned); return cloned;
        });
        mesh.material = Array.isArray(mesh.material) ? clones : clones[0];
      });
      root.add(model); root.userData.cloudIndex = index;
      const x = random01(`${this.worldId}:${this.seed}:cloud:${index}:x`) * 2 - 1;
      const z = random01(`${this.worldId}:${this.seed}:cloud:${index}:z`) * 2 - 1;
      const y = random01(`${this.worldId}:${this.seed}:cloud:${index}:y`) * 260;
      this.cloudEntries.push({ root, x, z, y, materials: cloudMaterials }); this.cloudRoot.add(root);
    }
  }

  update(input: {
    terrain: WeatherTerrain; centerX: number; centerY: number; centerZ: number; zoom: number;
    viewportWidth: number; viewportHeight: number; season?: string | null; now: number; delta: number; override?: WorldWeatherOverride; flashesEnabled?: boolean;
  }): WorldWeatherVisualState {
    this.elapsed += input.delta;
    const desired = sampleWorldWeather({ worldId: this.worldId, seed: this.seed, x: input.centerX, z: input.centerZ, terrain: input.terrain, season: input.season, now: input.now, override: input.override });
    const nextKey = `${desired.regionX}:${desired.regionZ}:${desired.validFrom}:${desired.type}:${input.season ?? "SPRING"}`;
    if (nextKey !== this.activeKey) {
      this.transitionFrom = this.visualState ?? desired; this.targetState = desired; this.activeKey = nextKey; this.transitionStart = input.now;
    } else this.targetState = desired;
    const target = this.targetState ?? desired, from = this.transitionFrom ?? target;
    const mix = smoothstep((input.now - this.transitionStart) / WEATHER_TRANSITION_MS);
    const rainFrom = from.type === "RAIN" || from.type === "STORM" ? from.intensity : 0;
    const snowFrom = from.type === "SNOW" ? from.intensity : 0;
    const dustFrom = from.type === "SANDSTORM" ? from.intensity : 0;
    const state: WorldWeatherVisualState = {
      ...target,
      intensity: lerp(from.intensity, target.intensity, mix),
      cloudCover: lerp(from.cloudCover, target.cloudCover, mix),
      windX: lerp(from.windX, target.windX, mix),
      windZ: lerp(from.windZ, target.windZ, mix),
      fogIntensity: lerp(from.fogIntensity, target.fogIntensity, mix),
      rainIntensity: lerp(rainFrom, target.rainIntensity, mix),
      snowIntensity: lerp(snowFrom, target.snowIntensity, mix),
      dustIntensity: lerp(dustFrom, target.dustIntensity, mix),
      lightning: 0,
    };
    if (mix >= 1) this.transitionFrom = target;
    const viewportHalfX = Math.min(input.terrain.width / 2, input.viewportWidth / Math.max(0.02, input.zoom) / 2);
    const viewportHalfZ = Math.min(input.terrain.height / 2, input.viewportHeight / Math.max(0.02, input.zoom) / 2);
    const particlesVisible = input.zoom >= 0.055 && !this.reducedMotion;
    this.precipRoot.position.set(input.centerX, input.centerY, input.centerZ);
    const elapsed = this.elapsed;
    const rainPosition = this.rainGeometry.getAttribute("position") as THREE.BufferAttribute;
    this.rainParticles.forEach((particle, index) => {
      const fall = (particle.phase * 1_250 + elapsed * (720 + particle.speed * 220)) % 1_250;
      const x = particle.x * viewportHalfX + state.windX * fall * 0.24;
      const z = particle.z * viewportHalfZ + state.windZ * fall * 0.24;
      const y = 1_300 - fall;
      const offset = index * 2;
      rainPosition.setXYZ(offset, x, y, z);
      rainPosition.setXYZ(offset + 1, x + state.windX * 34, y - 72, z + state.windZ * 34);
    });
    rainPosition.needsUpdate = true;
    (this.rain.material as THREE.LineBasicMaterial).opacity = particlesVisible ? state.rainIntensity * 0.42 : 0;
    this.rain.visible = particlesVisible && state.rainIntensity > 0.01;
    const snowPosition = this.snowGeometry.getAttribute("position") as THREE.BufferAttribute;
    this.snowParticles.forEach((particle, index) => {
      const fall = (particle.phase * 1_500 + elapsed * (100 + particle.speed * 75)) % 1_500;
      snowPosition.setXYZ(index, particle.x * viewportHalfX + state.windX * fall * 0.22 + Math.sin(elapsed + particle.phase * 6) * 22, 1_450 - fall, particle.z * viewportHalfZ + state.windZ * fall * 0.22);
    });
    snowPosition.needsUpdate = true;
    (this.snow.material as THREE.PointsMaterial).opacity = particlesVisible ? state.snowIntensity * 0.8 : 0;
    this.snow.visible = particlesVisible && state.snowIntensity > 0.01;
    const dustPosition = this.dustGeometry.getAttribute("position") as THREE.BufferAttribute;
    this.dustParticles.forEach((particle, index) => {
      const drift = (particle.phase * 2_000 + elapsed * (110 + particle.speed * 70)) % 2_000;
      dustPosition.setXYZ(index, particle.x * viewportHalfX + state.windX * drift * 0.5, 100 + particle.y * 1_100, particle.z * viewportHalfZ + state.windZ * drift * 0.5);
    });
    dustPosition.needsUpdate = true;
    (this.dust.material as THREE.PointsMaterial).opacity = particlesVisible ? state.dustIntensity * 0.52 : 0;
    this.dust.visible = particlesVisible && state.dustIntensity > 0.01;

    const centerShiftX = this.lastCloudCenterX == null ? 0 : input.centerX - this.lastCloudCenterX;
    const centerShiftZ = this.lastCloudCenterZ == null ? 0 : input.centerZ - this.lastCloudCenterZ;
    this.lastCloudCenterX = input.centerX; this.lastCloudCenterZ = input.centerZ;
    // Clouds live in map coordinates: compensate for camera pan instead of pinning
    // the cloud layer to the viewport. Their height follows the local terrain.
    this.cloudRoot.position.set(input.centerX, input.centerY + 1_000, input.centerZ);
    this.cloudEntries.forEach(({ root, x, z, y, materials }) => {
      if (!root.userData.positioned) {
        root.position.set(x * viewportHalfX, y, z * viewportHalfZ);
        root.userData.positioned = true;
      } else {
        root.position.x -= centerShiftX;
        root.position.z -= centerShiftZ;
      }
      const cloudSpeed = this.reducedMotion ? 42 : 120;
      root.position.x += state.windX * input.delta * cloudSpeed;
      root.position.z += state.windZ * input.delta * cloudSpeed;
      const margin = 1_000;
      root.position.x = wrap(root.position.x, -viewportHalfX - margin, viewportHalfX + margin);
      root.position.z = wrap(root.position.z, -viewportHalfZ - margin, viewportHalfZ + margin);
      const globalView = input.zoom < 0.055 ? 0.62 : 1;
      const opacity = clamp((0.13 + state.cloudCover * 0.48) * globalView, 0.1, 0.58);
      root.visible = opacity > 0.04;
      materials.forEach((material) => { material.opacity = opacity; });
    });

    if (state.type === "STORM" && input.flashesEnabled !== false && !this.reducedMotion) {
      const flashWindow = Math.floor(input.now / 115_000);
      const flashSeed = random01(`${this.worldId}:${this.seed}:${state.regionX}:${state.regionZ}:flash:${flashWindow}`);
      const flashPhase = (input.now % 115_000) / 115_000;
      if (flashSeed > 0.52 && flashPhase < 0.025) state.lightning = (1 - flashPhase / 0.025) * state.intensity;
    }
    this.visualState = state;
    return state;
  }

  dispose() {
    this.disposed = true; this.group.parent?.remove(this.group);
    this.group.traverse((object) => {
      const mesh = object as THREE.Mesh;
      if (mesh.geometry?.userData.ownsWeatherResource) mesh.geometry.dispose();
      const materials = Array.isArray(mesh.material) ? mesh.material : mesh.material ? [mesh.material] : [];
      materials.forEach((material) => { if (material.userData.ownsWeatherResource) material.dispose(); });
    });
    this.group.clear(); this.cloudEntries.length = 0;
  }
}
