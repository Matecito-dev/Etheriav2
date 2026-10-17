import { Hono } from "hono";
import { cors } from "hono/cors";
import { logger } from "hono/logger";
import { HTTPException } from "hono/http-exception";
import { ZodError } from "zod";

export function setupMiddleware(app: Hono) {
  const allowedOrigins = [
    "http://localhost:3000",
    "http://127.0.0.1:3000",
    "http://localhost:3001",
    "http://127.0.0.1:3001",
    ...(process.env.WEB_ORIGIN ?? "")
      .split(",")
      .map((origin) => origin.trim())
      .filter(Boolean),
  ];

  const requestLoggingEnabled = process.env.HTTP_REQUEST_LOGS === "true"
    || (process.env.HTTP_REQUEST_LOGS !== "false" && process.env.NODE_ENV !== "production");
  if (requestLoggingEnabled) app.use(logger());
  app.use(
    cors({
      origin: allowedOrigins,
      allowMethods: ["GET", "POST", "PUT", "DELETE", "OPTIONS"],
      allowHeaders: [
        "Content-Type", "Authorization", "X-Admin-Secret",
        "X-Etheria-Base-Revision", "X-Etheria-Base-Terrain-Version",
        "X-Etheria-Terrain-Seed", "X-Etheria-Heightmap-Sha256",
        "X-Etheria-Generator-Version", "X-Etheria-Generator-Parameters",
      ],
      exposeHeaders: [
        "X-Etheria-Server-Time",
        "X-Etheria-Server-Local-Time",
        "X-Etheria-Server-Timezone",
        "X-Etheria-Server-UTC-Offset-Minutes",
        "X-Etheria-Visual-Terrain-Format",
        "X-Etheria-Visual-Terrain-Version",
        "X-Etheria-Visual-Terrain-Chunk",
        "X-Etheria-Visual-Terrain-LOD",
      ],
      credentials: true,
    })
  );

  app.onError((err, c) => {
    if (err instanceof HTTPException) {
      return c.json({ error: err.message }, err.status);
    }

    if (err instanceof ZodError) {
      return c.json(
        {
          error: "Validation error",
          issues: err.issues.map((i) => ({ path: i.path, message: i.message })),
        },
        400
      );
    }

    console.error("Unexpected error:", err);
    return c.json({ error: "Internal server error" }, 500);
  });
}
