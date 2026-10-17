"use client";

import { useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { clone as cloneSkeleton } from "three/addons/utils/SkeletonUtils.js";

const CHARACTERS = [
  { name: "Rogue", role: "Explorador", path: "/assets/village/kaykit-adventurers/Rogue.glb" },
  { name: "Mage", role: "Maga", path: "/assets/village/kaykit-adventurers/Mage.glb" },
  { name: "Knight", role: "Guardia", path: "/assets/village/kaykit-adventurers/Knight.glb" },
] as const;

const SPRITES = [
  { name: "Guerrero", path: "/assets/units/warrior-walk.png", note: "Sprite animado · combate" },
  { name: "Arquero", path: "/assets/units/archer-walk.png", note: "Sprite animado · combate" },
  { name: "Caballería", path: "/assets/units/cavalry-walk.png", note: "Sprite animado · combate" },
  { name: "Hoja de unidades", path: "/assets/units/source-unit-spritesheet.png", note: "Hoja completa · fondo verde" },
] as const;

const ETHERIA_SPRITES = [
  { name: "Guerrero", path: "/assets/units/etheria/warrior.webp" },
  { name: "Arquero", path: "/assets/units/etheria/archer.webp" },
  { name: "Caballería", path: "/assets/units/etheria/cavalry.webp" },
  { name: "Catapulta", path: "/assets/units/etheria/catapult.webp" },
  { name: "Ballestero", path: "/assets/units/etheria/crossbowman.webp" },
  { name: "Piquero", path: "/assets/units/etheria/pikeman.webp" },
  { name: "Espía", path: "/assets/units/etheria/spy.webp" },
] as const;

function CharacterModelPreview({ path }: { path: string }) {
  const hostRef = useRef<HTMLDivElement>(null);
  const [animationName, setAnimationName] = useState("Vista giratoria");

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    let disposed = false;
    let frame = 0;
    let mixer: THREE.AnimationMixer | null = null;
    let model: THREE.Object3D | null = null;
    let lastFrameTime = performance.now();
    const scene = new THREE.Scene();
    scene.background = new THREE.Color("#17241f");
    scene.add(new THREE.HemisphereLight(0xe8e1ca, 0x4d5949, 2.1));
    const keyLight = new THREE.DirectionalLight(0xffe2ad, 3.1);
    keyLight.position.set(-3, 7, 5);
    scene.add(keyLight);
    const fillLight = new THREE.DirectionalLight(0x9dc8cd, 1.2);
    fillLight.position.set(4, 3, -4);
    scene.add(fillLight);

    const camera = new THREE.PerspectiveCamera(34, 1, 0.1, 100);
    camera.position.set(3.2, 2.3, 5.2);
    camera.lookAt(0, 1, 0);
    const renderer = new THREE.WebGLRenderer({ alpha: false, antialias: true, powerPreference: "low-power" });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.25));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.setSize(host.clientWidth, host.clientHeight, false);
    host.appendChild(renderer.domElement);

    const resizeObserver = new ResizeObserver(() => {
      if (!host.clientWidth || !host.clientHeight) return;
      camera.aspect = host.clientWidth / host.clientHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(host.clientWidth, host.clientHeight, false);
    });
    resizeObserver.observe(host);

    new GLTFLoader().load(path, (gltf) => {
      if (disposed) return;
      const character = cloneSkeleton(gltf.scene);
      model = character;
      const bounds = new THREE.Box3().setFromObject(character);
      const size = bounds.getSize(new THREE.Vector3());
      const center = bounds.getCenter(new THREE.Vector3());
      const scale = 2.25 / Math.max(0.001, size.y);
      character.scale.setScalar(scale);
      character.position.set(-center.x * scale, -bounds.min.y * scale, -center.z * scale);
      scene.add(character);
      camera.position.set(3.2, 2.3, 5.2);
      camera.lookAt(0, 0.95, 0);
      const walkClip = gltf.animations.find((clip) => clip.name === "Walking_A")
        ?? gltf.animations.find((clip) => clip.name.startsWith("Walking_"));
      if (walkClip) {
        mixer = new THREE.AnimationMixer(character);
        mixer.clipAction(walkClip).setLoop(THREE.LoopRepeat, Infinity).play();
        setAnimationName(walkClip.name);
      } else {
        setAnimationName("Vista giratoria");
      }
    }, undefined, () => setAnimationName("No se pudo cargar"));

    const animate = (timestamp: number) => {
      if (disposed) return;
      const delta = Math.min(0.05, Math.max(0, (timestamp - lastFrameTime) / 1000));
      lastFrameTime = timestamp;
      mixer?.update(delta);
      if (model && !mixer) model.rotation.y += delta * 0.28;
      renderer.render(scene, camera);
      frame = window.requestAnimationFrame(animate);
    };
    frame = window.requestAnimationFrame(animate);

    return () => {
      disposed = true;
      window.cancelAnimationFrame(frame);
      resizeObserver.disconnect();
      mixer?.stopAllAction();
      scene.traverse((object) => {
        if (!(object instanceof THREE.Mesh)) return;
        object.geometry.dispose();
        const materials = Array.isArray(object.material) ? object.material : [object.material];
        materials.forEach((material) => {
          const maps = Object.values(material).filter((value): value is THREE.Texture => value instanceof THREE.Texture);
          maps.forEach((texture) => texture.dispose());
          material.dispose();
        });
      });
      renderer.dispose();
      renderer.domElement.remove();
    };
  }, [path]);

  return (
    <div className="relative h-72 overflow-hidden rounded-xl border border-amber-100/10 bg-[#17241f] sm:h-80">
      <div ref={hostRef} className="h-full w-full" />
      <span className="absolute bottom-3 right-3 rounded-md border border-white/10 bg-black/55 px-2 py-1 text-[11px] text-amber-50/75">
        {animationName}
      </span>
    </div>
  );
}

export function CharacterAssetGallery() {
  return (
    <main className="min-h-screen bg-[#0b1311] px-4 py-8 text-amber-50 sm:px-8">
      <div className="mx-auto max-w-6xl space-y-10">
        <header className="space-y-3">
          <p className="text-xs uppercase tracking-[0.28em] text-amber-300/70">Biblioteca local de Etheria</p>
          <h1 className="font-serif text-3xl text-amber-100 sm:text-4xl">Personajes disponibles</h1>
          <p className="max-w-3xl text-sm leading-6 text-stone-300">
            Los modelos 3D pueden caminar por la aldea y girar en distintas direcciones. Los sprites son unidades de combate en 2D; esta vista sirve para comparar su estilo antes de elegir.
          </p>
        </header>

        <section className="space-y-4">
          <div className="flex items-end justify-between gap-4">
            <div>
              <h2 className="text-xl font-semibold text-amber-100">Modelos 3D</h2>
              <p className="mt-1 text-xs text-stone-400">KayKit Adventurers · vista animada cuando el modelo incluye caminata</p>
            </div>
            <span className="text-xs text-stone-500">3 modelos</span>
          </div>
          <div className="grid gap-4 md:grid-cols-3">
            {CHARACTERS.map((character) => (
              <article key={character.name} className="overflow-hidden rounded-2xl border border-amber-100/10 bg-[#111c18] shadow-xl shadow-black/20">
                <CharacterModelPreview path={character.path} />
                <div className="flex items-center justify-between gap-3 p-4">
                  <div>
                    <h3 className="font-semibold text-amber-50">{character.name}</h3>
                    <p className="mt-1 text-xs text-stone-400">{character.role} · personaje 3D</p>
                  </div>
                  <div className="flex flex-col items-end gap-1.5">
                    <span className="rounded-full border border-emerald-300/15 bg-emerald-300/5 px-2.5 py-1 text-[10px] uppercase tracking-wider text-emerald-200/75">GLB</span>
                    {character.name === "Knight" && (
                      <span className="rounded-full border border-amber-300/20 bg-amber-300/10 px-2.5 py-1 text-[9px] uppercase tracking-wider text-amber-200">En uso en aldea</span>
                    )}
                  </div>
                </div>
              </article>
            ))}
          </div>
        </section>

        <section className="space-y-4">
          <div>
            <h2 className="text-xl font-semibold text-amber-100">Sprites de unidades Etheria</h2>
            <p className="mt-1 text-xs text-stone-400">Siete sprites pixel art estáticos; sirven como referencia visual, no tienen animación de caminata.</p>
          </div>
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-7">
            {ETHERIA_SPRITES.map((sprite) => (
              <article key={sprite.name} className="overflow-hidden rounded-xl border border-amber-100/10 bg-[#111c18]">
                <div className="flex h-32 items-center justify-center bg-[#17241f] p-2">
                  <img src={sprite.path} alt={sprite.name} className="max-h-full max-w-full object-contain" />
                </div>
                <p className="px-2 py-2 text-center text-xs text-amber-50">{sprite.name}</p>
              </article>
            ))}
          </div>
        </section>

        <section className="space-y-4">
          <div>
            <h2 className="text-xl font-semibold text-amber-100">Sprites 2D de combate</h2>
            <p className="mt-1 text-xs text-stone-400">Hojas de movimiento disponibles en la carpeta de unidades.</p>
          </div>
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {SPRITES.map((sprite) => (
              <article key={sprite.name} className="overflow-hidden rounded-2xl border border-amber-100/10 bg-[#111c18]">
                <div className="flex h-40 items-center justify-center bg-[#1c281f] p-3">
                  <img src={sprite.path} alt={sprite.name} className="max-h-full max-w-full object-contain" />
                </div>
                <div className="p-3">
                  <h3 className="text-sm font-medium text-amber-50">{sprite.name}</h3>
                  <p className="mt-1 text-[11px] text-stone-400">{sprite.note}</p>
                </div>
              </article>
            ))}
          </div>
        </section>

        <footer className="border-t border-white/10 pt-4 text-xs text-stone-500">
          Archivos de origen: <code>assets/village/kaykit-adventurers/</code> y <code>assets/units/</code>.
        </footer>
      </div>
    </main>
  );
}
