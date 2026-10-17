/** Rasterize the downsampled region IDs into a light transparent border layer. */
export function renderRegionBorderPixels(
  ids: Uint8Array,
  cols: number,
  rows: number,
  scale = 2,
): { pixels: Uint8Array; width: number; height: number } {
  const width = cols * scale;
  const height = rows * scale;
  const pixels = new Uint8Array(width * height * 4);

  const mark = (x: number, y: number) => {
    const offset = (y * width + x) * 4;
    pixels[offset] = 240;
    pixels[offset + 1] = 220;
    pixels[offset + 2] = 160;
    pixels[offset + 3] = 56;
  };

  for (let row = 0; row < rows - 1; row++) {
    for (let col = 0; col < cols - 1; col++) {
      const index = row * cols + col;
      const id = ids[index];
      const right = ids[index + 1];
      const below = ids[index + cols];

      if (right !== id && right !== 255) {
        const x = (col + 1) * scale - 1;
        for (let offset = 0; offset < scale; offset++) mark(x, row * scale + offset);
      }
      if (below !== id && below !== 255) {
        const y = (row + 1) * scale - 1;
        for (let offset = 0; offset < scale; offset++) mark(col * scale + offset, y);
      }
    }
  }

  return { pixels, width, height };
}
