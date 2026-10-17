CREATE TABLE "village_layouts" (
    "id" TEXT NOT NULL DEFAULT 'global',
    "revision" INTEGER NOT NULL DEFAULT 0,
    "schemaVersion" INTEGER NOT NULL DEFAULT 1,
    "data" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "village_layouts_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "village_layout_revisions" (
    "id" TEXT NOT NULL,
    "layoutId" TEXT NOT NULL DEFAULT 'global',
    "revision" INTEGER NOT NULL,
    "schemaVersion" INTEGER NOT NULL,
    "data" JSONB NOT NULL,
    "note" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "village_layout_revisions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "village_layout_revisions_layoutId_revision_key"
    ON "village_layout_revisions"("layoutId", "revision");
CREATE INDEX "village_layout_revisions_layoutId_createdAt_idx"
    ON "village_layout_revisions"("layoutId", "createdAt");
ALTER TABLE "village_layout_revisions"
    ADD CONSTRAINT "village_layout_revisions_layoutId_fkey"
    FOREIGN KEY ("layoutId") REFERENCES "village_layouts"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "village_assets" (
    "id" TEXT NOT NULL,
    "url" TEXT NOT NULL,
    "resourceBaseUrl" TEXT NOT NULL,
    "format" TEXT NOT NULL,
    "checksum" TEXT NOT NULL,
    "license" TEXT NOT NULL,
    "dependencies" JSONB NOT NULL,
    "metadata" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "village_assets_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "village_prefabs" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "objects" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "village_prefabs_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "village_prefabs_name_key" ON "village_prefabs"("name");
