"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import * as THREE from "three";
import { FBXLoader } from "three/addons/loaders/FBXLoader.js";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { MTLLoader } from "three/addons/loaders/MTLLoader.js";
import { OBJLoader } from "three/addons/loaders/OBJLoader.js";
import { clone as cloneSkeleton } from "three/addons/utils/SkeletonUtils.js";
import { VillageDesignWorkbench } from "./VillageDesignWorkbench";

export type AssetCategory = "Personajes" | "Edificios" | "Naturaleza" | "Terreno" | "Objetos";
export type Asset = {
  id: string;
  name: string;
  category: AssetCategory;
  format: string;
  collection: string;
  origin: "En juego" | "Pack local";
  url: string;
  resourceBaseUrl: string;
  materialUrl?: string;
  relativePath: string;
};

const CATEGORIES: AssetCategory[] = ["Personajes", "Edificios", "Naturaleza", "Terreno", "Objetos"];
const PAGE_SIZE = 48;

function disposeObject(root: THREE.Object3D) {
  root.traverse((object) => {
    if (!(object instanceof THREE.Mesh)) return;
    object.geometry.dispose();
    const materials = Array.isArray(object.material) ? object.material : [object.material];
    materials.forEach((material) => {
      Object.values(material).forEach((value) => {
        if (value instanceof THREE.Texture) value.dispose();
      });
      material.dispose();
    });
    if (object instanceof THREE.SkinnedMesh) object.skeleton.dispose();
  });
}

async function loadAsset(asset: Asset): Promise<{ model: THREE.Object3D; clips: THREE.AnimationClip[] }> {
  switch (asset.format) {
    case "GLB":
    case "GLTF": {
      const loader = new GLTFLoader();
      loader.setResourcePath(asset.resourceBaseUrl);
      const gltf = await loader.loadAsync(asset.url);
      return { model: cloneSkeleton(gltf.scene), clips: gltf.animations };
    }
    case "FBX": {
      const loader = new FBXLoader();
      loader.setResourcePath(asset.resourceBaseUrl);
      const model = await loader.loadAsync(asset.url);
      return { model, clips: model.animations };
    }
    case "OBJ": {
      const loader = new OBJLoader();
      if (asset.materialUrl) {
        const materialLoader = new MTLLoader();
        materialLoader.setResourcePath(asset.resourceBaseUrl);
        const materials = await materialLoader.loadAsync(asset.materialUrl);
        materials.preload();
        loader.setMaterials(materials);
      }
      return { model: await loader.loadAsync(asset.url), clips: [] };
    }
    default:
      throw new Error(`Formato ${asset.format} no compatible con la vista previa`);
  }
}

function ModelPreview({ asset }: { asset: Asset }) {
  const hostRef = useRef<HTMLDivElement>(null);
  const zoomRef = useRef<((factor: number) => void) | null>(null);
  const resetRef = useRef<(() => void) | null>(null);
  const [status, setStatus] = useState("Cargando modelo…");

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    let disposed = false;
    let frame = 0;
    let model: THREE.Object3D | null = null;
    let mixer: THREE.AnimationMixer | null = null;
    let lastTime = performance.now();
    let fitDistance = 4;
    let currentDistance = 4;
    let cameraAzimuth = Math.PI / 4;
    let cameraPolar = 1.1;
    let cameraTarget = new THREE.Vector3();
    let fitRadius = 1;
    let pointerDistance = 0;
    const activePointers = new Map<number, { x: number; y: number }>();
    const scene = new THREE.Scene();
    scene.background = new THREE.Color("#14221d");
    scene.fog = new THREE.Fog("#14221d", 12, 28);
    scene.add(new THREE.HemisphereLight(0xf7e9c9, 0x33453c, 2.2));
    const key = new THREE.DirectionalLight(0xffdca1, 3.2);
    key.position.set(-4, 8, 5);
    scene.add(key);
    const fill = new THREE.DirectionalLight(0x8dc8d3, 1.35);
    fill.position.set(5, 4, -5);
    scene.add(fill);

    const camera = new THREE.PerspectiveCamera(38, 1, 0.05, 200);
    const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: "low-power" });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.5));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;
    renderer.setSize(host.clientWidth, host.clientHeight, false);
    renderer.domElement.style.touchAction = "none";
    renderer.domElement.style.cursor = "grab";
    host.appendChild(renderer.domElement);

    const platformRadius = asset.category === "Personajes" ? 0.58 : asset.category === "Edificios" ? 1.03 : 0.82;
    const platform = new THREE.Mesh(
      new THREE.CylinderGeometry(platformRadius, platformRadius + 0.09, 0.12, 64),
      new THREE.MeshStandardMaterial({ color: "#353329", roughness: 0.92, metalness: 0.02 }),
    );
    platform.position.y = -0.11;
    scene.add(platform);
    const platformTop = new THREE.Mesh(
      new THREE.CylinderGeometry(platformRadius - 0.04, platformRadius - 0.04, 0.025, 64),
      new THREE.MeshStandardMaterial({ color: "#625b46", roughness: 0.96 }),
    );
    platformTop.position.y = -0.025;
    scene.add(platformTop);

    const applyCamera = () => {
      const sinPolar = Math.sin(cameraPolar);
      camera.position.set(
        cameraTarget.x + currentDistance * sinPolar * Math.sin(cameraAzimuth),
        cameraTarget.y + currentDistance * Math.cos(cameraPolar),
        cameraTarget.z + currentDistance * sinPolar * Math.cos(cameraAzimuth),
      );
      camera.lookAt(cameraTarget);
    };
    const fitCamera = () => {
      const verticalFov = THREE.MathUtils.degToRad(camera.fov);
      const horizontalFov = 2 * Math.atan(Math.tan(verticalFov / 2) * camera.aspect);
      const limitingFov = Math.min(verticalFov, horizontalFov);
      fitDistance = Math.max(3.5, fitRadius / Math.sin(limitingFov / 2) * 1.32);
      currentDistance = fitDistance;
      cameraAzimuth = Math.PI / 4;
      cameraPolar = 1.1;
      applyCamera();
    };
    const setDistance = (distance: number) => {
      currentDistance = THREE.MathUtils.clamp(distance, fitDistance * 0.65, fitDistance * 2.4);
      applyCamera();
    };
    const resetCamera = () => fitCamera();
    zoomRef.current = (factor) => setDistance(currentDistance * factor);
    resetRef.current = resetCamera;

    const resizeObserver = new ResizeObserver(() => {
      const width = host.clientWidth;
      const height = host.clientHeight;
      if (!width || !height) return;
      const zoomRatio = currentDistance / Math.max(0.001, fitDistance);
      const previousAzimuth = cameraAzimuth;
      const previousPolar = cameraPolar;
      camera.aspect = width / height;
      camera.updateProjectionMatrix();
      renderer.setSize(width, height, false);
      if (model) {
        fitCamera();
        cameraAzimuth = previousAzimuth;
        cameraPolar = previousPolar;
        setDistance(fitDistance * zoomRatio);
      }
    });
    resizeObserver.observe(host);

    setStatus("Cargando modelo…");
    loadAsset(asset).then(({ model: loadedModel, clips }) => {
      if (disposed) {
        disposeObject(loadedModel);
        return;
      }
      model = loadedModel;
      const bounds = new THREE.Box3().setFromObject(model);
      const size = bounds.getSize(new THREE.Vector3());
      const center = bounds.getCenter(new THREE.Vector3());
      const largest = Math.max(size.x, size.y, size.z, 0.001);
      const scale = 2 / largest;
      model.scale.setScalar(scale);
      model.position.set(-center.x * scale, -bounds.min.y * scale, -center.z * scale);
      scene.add(model);

      const normalizedBounds = new THREE.Box3().setFromObject(model);
      const fitBounds = normalizedBounds.clone();
      fitBounds.min.y = Math.min(fitBounds.min.y, -0.2);
      fitBounds.min.x = Math.min(fitBounds.min.x, -platformRadius - 0.09);
      fitBounds.max.x = Math.max(fitBounds.max.x, platformRadius + 0.09);
      fitBounds.min.z = Math.min(fitBounds.min.z, -platformRadius - 0.09);
      fitBounds.max.z = Math.max(fitBounds.max.z, platformRadius + 0.09);
      fitRadius = fitBounds.getBoundingSphere(new THREE.Sphere()).radius;
      const modelCenter = normalizedBounds.getCenter(new THREE.Vector3());
      const modelSize = normalizedBounds.getSize(new THREE.Vector3());
      const targetHeightRatio = asset.category === "Edificios" ? 0.32 : 0.5;
      cameraTarget.set(modelCenter.x, normalizedBounds.min.y + modelSize.y * targetHeightRatio, modelCenter.z);
      fitCamera();

      const clip = clips.find((item) => /idle|walk|run|breath/i.test(item.name)) ?? clips[0];
      if (clip) {
        mixer = new THREE.AnimationMixer(model);
        mixer.clipAction(clip).play();
        setStatus(`Animación · ${clip.name}`);
      } else {
        setStatus("Sin animación incluida");
      }
    }).catch((error: unknown) => {
      if (!disposed) setStatus(error instanceof Error ? `No se pudo cargar: ${error.message}` : "No se pudo cargar el modelo");
    });

    const onPointerDown = (event: PointerEvent) => {
      if (event.pointerType === "mouse" && event.button !== 0) return;
      renderer.domElement.setPointerCapture(event.pointerId);
      activePointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      if (activePointers.size === 2) {
        const points = [...activePointers.values()];
        pointerDistance = Math.hypot(points[0].x - points[1].x, points[0].y - points[1].y);
      }
      renderer.domElement.style.cursor = "grabbing";
      event.preventDefault();
    };
    const onPointerMove = (event: PointerEvent) => {
      const previous = activePointers.get(event.pointerId);
      if (!previous) return;
      activePointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      if (activePointers.size >= 2) {
        const points = [...activePointers.values()];
        const nextDistance = Math.hypot(points[0].x - points[1].x, points[0].y - points[1].y);
        if (pointerDistance > 0 && nextDistance > 0) setDistance(currentDistance * pointerDistance / nextDistance);
        pointerDistance = nextDistance;
      } else {
        cameraAzimuth -= (event.clientX - previous.x) * 0.008;
        cameraPolar = THREE.MathUtils.clamp(cameraPolar + (event.clientY - previous.y) * 0.006, 0.42, 1.42);
        applyCamera();
      }
      event.preventDefault();
    };
    const onPointerUp = (event: PointerEvent) => {
      activePointers.delete(event.pointerId);
      if (activePointers.size < 2) pointerDistance = 0;
      if (renderer.domElement.hasPointerCapture(event.pointerId)) renderer.domElement.releasePointerCapture(event.pointerId);
      if (activePointers.size === 0) renderer.domElement.style.cursor = "grab";
    };
    const onWheel = (event: WheelEvent) => {
      event.preventDefault();
      setDistance(currentDistance * Math.exp(event.deltaY * 0.001));
    };
    const onDoubleClick = () => resetCamera();
    renderer.domElement.addEventListener("pointerdown", onPointerDown);
    renderer.domElement.addEventListener("pointermove", onPointerMove);
    renderer.domElement.addEventListener("pointerup", onPointerUp);
    renderer.domElement.addEventListener("pointercancel", onPointerUp);
    renderer.domElement.addEventListener("wheel", onWheel, { passive: false });
    renderer.domElement.addEventListener("dblclick", onDoubleClick);

    const animate = (time: number) => {
      if (disposed) return;
      const delta = Math.min(0.05, Math.max(0, (time - lastTime) / 1000));
      lastTime = time;
      mixer?.update(delta);
      renderer.render(scene, camera);
      frame = window.requestAnimationFrame(animate);
    };
    frame = window.requestAnimationFrame(animate);

    return () => {
      disposed = true;
      window.cancelAnimationFrame(frame);
      resizeObserver.disconnect();
      renderer.domElement.removeEventListener("pointerdown", onPointerDown);
      renderer.domElement.removeEventListener("pointermove", onPointerMove);
      renderer.domElement.removeEventListener("pointerup", onPointerUp);
      renderer.domElement.removeEventListener("pointercancel", onPointerUp);
      renderer.domElement.removeEventListener("wheel", onWheel);
      renderer.domElement.removeEventListener("dblclick", onDoubleClick);
      zoomRef.current = null;
      resetRef.current = null;
      mixer?.stopAllAction();
      if (model) disposeObject(model);
      platform.geometry.dispose();
      (platform.material as THREE.Material).dispose();
      platformTop.geometry.dispose();
      (platformTop.material as THREE.Material).dispose();
      renderer.dispose();
      renderer.forceContextLoss();
      renderer.domElement.remove();
    };
  }, [asset]);

  return (
    <div className="relative h-[min(68vh,620px)] min-h-[380px] overflow-hidden rounded-2xl border border-amber-200/15 bg-[#14221d] sm:min-h-[440px]">
      <div ref={hostRef} className="h-full w-full" />
      <span className="absolute bottom-3 left-3 max-w-[82%] truncate rounded-lg border border-white/10 bg-black/55 px-3 py-1.5 text-xs text-amber-100/80 sm:max-w-[45%]">{status}</span>
      <div className="absolute right-3 top-3 flex items-center gap-1.5 rounded-xl border border-white/10 bg-black/55 p-1.5 backdrop-blur-sm">
        <button type="button" onClick={() => zoomRef.current?.(1.2)} aria-label="Alejar modelo" className="flex h-8 w-8 items-center justify-center rounded-lg text-lg text-amber-100 hover:bg-white/10">−</button>
        <button type="button" onClick={() => resetRef.current?.()} aria-label="Restablecer vista del modelo" className="rounded-lg px-2 py-1 text-[10px] uppercase tracking-wider text-stone-200 hover:bg-white/10">Ajustar</button>
        <button type="button" onClick={() => zoomRef.current?.(0.83)} aria-label="Acercar modelo" className="flex h-8 w-8 items-center justify-center rounded-lg text-lg text-amber-100 hover:bg-white/10">+</button>
      </div>
      <span className="pointer-events-none absolute bottom-3 right-3 hidden rounded-lg border border-white/10 bg-black/45 px-2.5 py-1.5 text-[10px] text-stone-300 sm:block">Arrastrá para girar · rueda o pellizco para zoom · doble clic para ajustar</span>
    </div>
  );
}

export function ThreeAssetGallery() {
  const [activeTab, setActiveTab] = useState<"gallery" | "village">("gallery");
  const [assets, setAssets] = useState<Asset[]>([]);
  const [selectedId, setSelectedId] = useState("");
  const [query, setQuery] = useState("");
  const [category, setCategory] = useState("Todas las categorías");
  const [origin, setOrigin] = useState("Todos los orígenes");
  const [format, setFormat] = useState("Todos los formatos");
  const [collection, setCollection] = useState("Todas las colecciones");
  const [page, setPage] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    fetch("/api/dev/3d-assets", { cache: "no-store" })
      .then(async (response) => {
        if (!response.ok) throw new Error(`Error ${response.status} al leer la biblioteca`);
        return response.json() as Promise<{ assets: Asset[] }>;
      })
      .then((data) => {
        if (!active) return;
        setAssets(data.assets);
        setSelectedId(data.assets[0]?.id ?? "");
      })
      .catch((reason: unknown) => {
        if (active) setError(reason instanceof Error ? reason.message : "No se pudo leer la biblioteca 3D");
      })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, []);

  const collections = useMemo(() => [...new Set(assets.map((asset) => asset.collection))].sort((a, b) => a.localeCompare(b)), [assets]);
  const counts = useMemo(() => Object.fromEntries(CATEGORIES.map((item) => [item, assets.filter((asset) => asset.category === item).length])) as Record<AssetCategory, number>, [assets]);
  const filteredAssets = useMemo(() => {
    const normalizedQuery = query.trim().toLocaleLowerCase();
    return assets.filter((asset) =>
      (category === "Todas las categorías" || asset.category === category)
      && (origin === "Todos los orígenes" || asset.origin === origin)
      && (format === "Todos los formatos" || asset.format === format)
      && (collection === "Todas las colecciones" || asset.collection === collection)
      && (!normalizedQuery || `${asset.name} ${asset.collection} ${asset.relativePath} ${asset.category}`.toLocaleLowerCase().includes(normalizedQuery)),
    );
  }, [assets, category, collection, format, origin, query]);
  const selectedAsset = assets.find((asset) => asset.id === selectedId) ?? filteredAssets[0];
  const pageCount = Math.max(1, Math.ceil(filteredAssets.length / PAGE_SIZE));
  const visibleAssets = filteredAssets.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE);

  useEffect(() => { setPage(0); }, [category, collection, format, origin, query]);
  useEffect(() => {
    if (!filteredAssets.some((asset) => asset.id === selectedId) && filteredAssets[0]) setSelectedId(filteredAssets[0].id);
  }, [filteredAssets, selectedId]);

  if (activeTab === "village") {
    return <VillageDesignWorkbench onBackToGallery={() => setActiveTab("gallery")} />;
  }

  return (
    <main className="min-h-screen bg-[#0b1311] px-4 py-6 text-amber-50 sm:px-8 sm:py-9">
      <div className="mx-auto max-w-[1500px] space-y-7">
        <header className="flex flex-col justify-between gap-5 border-b border-amber-100/10 pb-6 lg:flex-row lg:items-end">
          <div className="space-y-2">
            <a href="/dev/character-assets" className="text-xs uppercase tracking-[0.25em] text-amber-300/65 hover:text-amber-200">← Biblioteca de personajes</a>
            <h1 className="font-serif text-3xl text-amber-100 sm:text-4xl">Biblioteca de modelos 3D</h1>
            <p className="max-w-3xl text-sm leading-6 text-stone-300">Explorá todos los modelos del juego y los packs descargados. Seleccioná una pieza para verla en 3D; los modelos con clips incluidos se animan en la vista previa.</p>
          </div>
          <div className="flex gap-3">
            <div className="rounded-xl border border-amber-100/10 bg-[#111c18] px-4 py-3">
              <p className="text-2xl font-semibold text-amber-100">{loading ? "…" : assets.length.toLocaleString("es-AR")}</p>
              <p className="text-[10px] uppercase tracking-wider text-stone-400">archivos de modelos</p>
            </div>
            <div className="rounded-xl border border-amber-100/10 bg-[#111c18] px-4 py-3">
              <p className="text-2xl font-semibold text-emerald-200">{assets.filter((asset) => asset.origin === "En juego").length.toLocaleString("es-AR")}</p>
              <p className="text-[10px] uppercase tracking-wider text-stone-400">en el juego</p>
            </div>
          </div>
        </header>

        <nav className="flex flex-wrap items-center gap-2" aria-label="Herramientas de assets">
          <button onClick={() => setActiveTab("gallery")} className="rounded-xl border border-amber-200/30 bg-amber-200/10 px-4 py-2 text-xs text-amber-100">Biblioteca 3D</button>
          <button onClick={() => setActiveTab("village")} className="rounded-xl border border-white/10 bg-[#111c18] px-4 py-2 text-xs text-stone-200 transition hover:border-amber-200/35 hover:text-amber-100">Editor visual de aldea ↗</button>
          <span className="ml-auto text-[10px] text-stone-500">Posiciones, modelos, caminos, decoración y perímetro</span>
        </nav>

        <div className="grid gap-6 xl:grid-cols-[minmax(0,1.15fr)_minmax(390px,0.85fr)]">
          <section className="min-w-0 space-y-4">
            <div className="flex items-center justify-between gap-3">
              <div>
                <p className="text-xs uppercase tracking-[0.2em] text-amber-300/60">Inspección</p>
                <h2 className="mt-1 text-xl font-semibold text-amber-100">{selectedAsset?.name ?? "Vista previa"}</h2>
              </div>
              {selectedAsset && <span className="rounded-full border border-amber-200/15 bg-amber-100/5 px-3 py-1 text-xs text-amber-100/80">{selectedAsset.format} · {selectedAsset.category}</span>}
            </div>
            {selectedAsset ? <ModelPreview key={selectedAsset.id} asset={selectedAsset} /> : (
              <div className="flex h-[360px] items-center justify-center rounded-2xl border border-white/10 bg-[#14221d] text-sm text-stone-400">{error || (loading ? "Leyendo modelos…" : "No hay modelos para mostrar")}</div>
            )}
            {selectedAsset && <p className="break-all text-xs leading-5 text-stone-500">{selectedAsset.collection} · {selectedAsset.origin} · {selectedAsset.relativePath}</p>}
          </section>

          <section className="min-w-0 space-y-4">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <div>
                <p className="text-xs uppercase tracking-[0.2em] text-amber-300/60">Catálogo</p>
                <h2 className="mt-1 text-xl font-semibold text-amber-100">Personas, edificios y más</h2>
              </div>
              <span className="text-xs text-stone-400">{filteredAssets.length.toLocaleString("es-AR")} resultados</span>
            </div>

            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              {CATEGORIES.map((item) => (
                <button key={item} onClick={() => setCategory(category === item ? "Todas las categorías" : item)} className={`rounded-xl border px-3 py-2 text-left transition ${category === item ? "border-amber-300/40 bg-amber-300/10" : "border-white/10 bg-[#111c18] hover:border-amber-100/25"}`}>
                  <span className="block text-xs text-stone-300">{item}</span>
                  <span className="mt-0.5 block text-lg font-semibold text-amber-100">{counts[item].toLocaleString("es-AR")}</span>
                </button>
              ))}
            </div>

            <input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Buscar modelo, pack o archivo…" className="w-full rounded-xl border border-white/10 bg-[#111c18] px-4 py-3 text-sm text-amber-50 outline-none placeholder:text-stone-500 focus:border-amber-300/40" />
            <div className="grid grid-cols-2 gap-2">
              <select aria-label="Origen" value={origin} onChange={(event) => setOrigin(event.target.value)} className="rounded-lg border border-white/10 bg-[#111c18] px-3 py-2 text-xs text-stone-200">
                <option>Todos los orígenes</option><option>En juego</option><option>Pack local</option>
              </select>
              <select aria-label="Formato" value={format} onChange={(event) => setFormat(event.target.value)} className="rounded-lg border border-white/10 bg-[#111c18] px-3 py-2 text-xs text-stone-200">
                <option>Todos los formatos</option>{[...new Set(assets.map((asset) => asset.format))].sort().map((item) => <option key={item}>{item}</option>)}
              </select>
              <select aria-label="Colección" value={collection} onChange={(event) => setCollection(event.target.value)} className="col-span-2 rounded-lg border border-white/10 bg-[#111c18] px-3 py-2 text-xs text-stone-200">
                <option>Todas las colecciones</option>{collections.map((item) => <option key={item}>{item}</option>)}
              </select>
            </div>

            <div className="grid max-h-[430px] grid-cols-2 gap-2 overflow-y-auto pr-1 sm:grid-cols-3 xl:grid-cols-2 2xl:grid-cols-3">
              {visibleAssets.map((asset) => (
                <button key={asset.id} onClick={() => setSelectedId(asset.id)} className={`min-w-0 rounded-xl border p-3 text-left transition ${selectedAsset?.id === asset.id ? "border-amber-300/50 bg-amber-300/10 shadow-lg shadow-amber-950/20" : "border-white/10 bg-[#111c18] hover:border-amber-100/25 hover:bg-[#18241f]"}`}>
                  <span className="flex items-start justify-between gap-2">
                    <span className="line-clamp-2 min-h-10 text-xs font-medium leading-5 text-amber-50">{asset.name}</span>
                    <span className="shrink-0 rounded bg-black/25 px-1.5 py-0.5 text-[9px] text-stone-400">{asset.format}</span>
                  </span>
                  <span className="mt-2 block truncate text-[10px] text-stone-400">{asset.collection}</span>
                  <span className="mt-1 block text-[9px] uppercase tracking-wider text-amber-200/55">{asset.category} · {asset.origin}</span>
                </button>
              ))}
              {!visibleAssets.length && <p className="col-span-full rounded-xl border border-white/10 bg-[#111c18] p-6 text-center text-sm text-stone-400">No encontramos modelos con esos filtros.</p>}
            </div>
            <div className="flex items-center justify-between border-t border-white/10 pt-3 text-xs text-stone-400">
              <span>Página {Math.min(page + 1, pageCount)} de {pageCount}</span>
              <div className="flex gap-2">
                <button disabled={page === 0} onClick={() => setPage((value) => Math.max(0, value - 1))} className="rounded-lg border border-white/10 px-3 py-1.5 disabled:opacity-30">Anterior</button>
                <button disabled={page + 1 >= pageCount} onClick={() => setPage((value) => Math.min(pageCount - 1, value + 1))} className="rounded-lg border border-white/10 px-3 py-1.5 disabled:opacity-30">Siguiente</button>
              </div>
            </div>
          </section>
        </div>
        <footer className="border-t border-white/10 pt-4 text-xs leading-5 text-stone-500">Los formatos alternativos del mismo modelo se muestran como archivos separados. Los packs locales se sirven desde el servidor de desarrollo y no se copian al juego.</footer>
      </div>
    </main>
  );
}
