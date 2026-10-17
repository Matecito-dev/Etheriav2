import { readFile, writeFile, mkdir } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const scriptDirectory = path.dirname(fileURLToPath(import.meta.url));
const publicAudioDirectory = path.resolve(scriptDirectory, "../public/assets/audio/sfx");
const metadataPath = path.resolve(scriptDirectory, "../src/data/audioSprite.json");
const outputPath = path.join(publicAudioDirectory, "effects-sprite.wav");
const sampleRate = 48_000;
const gapSamples = Math.round(sampleRate * 0.12);

const sourceEffects = [
  { key: "ui", file: "ui-click.wav" },
  { key: "construction", file: "construction.wav" },
  { key: "battle", file: "battle-clash.wav" },
];

function decodePcm16MonoWav(buffer, fileName) {
  if (buffer.toString("ascii", 0, 4) !== "RIFF" || buffer.toString("ascii", 8, 12) !== "WAVE") {
    throw new Error(fileName + " is not a RIFF/WAVE file.");
  }

  let format = null;
  let data = null;
  for (let offset = 12; offset + 8 <= buffer.length;) {
    const chunkName = buffer.toString("ascii", offset, offset + 4);
    const chunkSize = buffer.readUInt32LE(offset + 4);
    const chunkStart = offset + 8;
    const chunkEnd = chunkStart + chunkSize;
    if (chunkEnd > buffer.length) throw new Error(fileName + " has a truncated WAV chunk.");

    if (chunkName === "fmt ") {
      format = {
        encoding: buffer.readUInt16LE(chunkStart),
        channels: buffer.readUInt16LE(chunkStart + 2),
        sampleRate: buffer.readUInt32LE(chunkStart + 4),
        bitsPerSample: buffer.readUInt16LE(chunkStart + 14),
      };
    } else if (chunkName === "data") {
      data = buffer.subarray(chunkStart, chunkEnd);
    }
    offset = chunkEnd + (chunkSize & 1);
  }

  if (!format || !data || format.encoding !== 1 || format.channels !== 1 || format.bitsPerSample !== 16) {
    throw new Error(fileName + " must use mono PCM16 WAV; convert it before building the sprite.");
  }

  const inputFrames = Math.floor(data.length / 2);
  const outputFrames = Math.round(inputFrames * sampleRate / format.sampleRate);
  const resampled = Buffer.alloc(outputFrames * 2);
  for (let frame = 0; frame < outputFrames; frame++) {
    const sourcePosition = frame * format.sampleRate / sampleRate;
    const firstFrame = Math.min(inputFrames - 1, Math.floor(sourcePosition));
    const secondFrame = Math.min(inputFrames - 1, firstFrame + 1);
    const fraction = sourcePosition - firstFrame;
    const firstSample = data.readInt16LE(firstFrame * 2);
    const secondSample = data.readInt16LE(secondFrame * 2);
    const sample = Math.round(firstSample + (secondSample - firstSample) * fraction);
    resampled.writeInt16LE(Math.max(-32768, Math.min(32767, sample)), frame * 2);
  }
  return resampled;
}

function makeWavHeader(dataLength) {
  const header = Buffer.alloc(44);
  header.write("RIFF", 0, "ascii");
  header.writeUInt32LE(36 + dataLength, 4);
  header.write("WAVE", 8, "ascii");
  header.write("fmt ", 12, "ascii");
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(1, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(sampleRate * 2, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write("data", 36, "ascii");
  header.writeUInt32LE(dataLength, 40);
  return header;
}

const chunks = [];
const sprites = {};
let cursorSamples = 0;
for (let index = 0; index < sourceEffects.length; index++) {
  const { key, file } = sourceEffects[index];
  const source = await readFile(path.join(publicAudioDirectory, file));
  const audio = decodePcm16MonoWav(source, file);
  const durationSamples = audio.length / 2;
  sprites[key] = [
    Math.round(cursorSamples * 1000 / sampleRate),
    Math.round(durationSamples * 1000 / sampleRate),
  ];
  chunks.push(audio);
  cursorSamples += durationSamples;
  if (index < sourceEffects.length - 1) {
    chunks.push(Buffer.alloc(gapSamples * 2));
    cursorSamples += gapSamples;
  }
}

const audioData = Buffer.concat(chunks);
await mkdir(path.dirname(metadataPath), { recursive: true });
await writeFile(outputPath, Buffer.concat([makeWavHeader(audioData.length), audioData]));
const metadata = { src: "/assets/audio/sfx/effects-sprite.wav", sampleRate, sprites };
await writeFile(metadataPath, JSON.stringify(metadata, null, 2) + "\n");

console.log("Built effects-sprite.wav (" + (audioData.length + 44) + " bytes).");
