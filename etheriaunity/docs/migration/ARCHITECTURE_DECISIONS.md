# Architecture decisions

## AD-001 — Unity scenes and UXML/USS own presentation

Fixed player layouts are authored as canonical Unity scenes/prefabs and UI Toolkit UXML/USS. C# controllers bind server data, manage transitions, and attach repeated data templates; they do not generate the screen hierarchy from scratch. No second visual design JSON is introduced.

## AD-002 — Backend remains authoritative

Use the current Hono API and database semantics. Preserve cookie sessions and API validation. Client caches are presentation only and are never treated as authority.

## AD-003 — Keep reference clients during parity work

Godot and Next.js remain intact and operational until feature parity, privacy, platform and rollback gates are evidenced. Unity changes stay inside the Unity project except for read-only inspection of API/reference code.

## AD-004 — World terrain uses streaming contracts

The Unity World Map decodes existing EWM3/EWC1 and uses regional chunks and a bounded cache. Normal gameplay does not fetch the whole world. Coordinate transforms and seed determinism are shared/tested against the reference.

## AD-005 — Project editor version

Unity 6.3 LTS patch `6000.3.26f1` is the selected editor for this migration. The actual Unity target project has been switched to that version, its LTS package lock was resolved, and headless import/compilation and EditMode tests have run there. Re-evaluate the pinned patch only when a newer supported LTS patch is intentionally adopted and validated.

## AD-006 — No fake runtime state

Preview fixtures are editor-only and clearly labeled. Runtime requires real API responses; errors remain visible and recoverable instead of silently substituting example cities, resources, or entities.

## AD-007 — EWC1 stays server-authored and manifest-driven

The Unity map client reads the public EWC1 manifest/chunk endpoints. Chunk size, grid dimensions, revision and supported LODs come from the manifest. The client validates the binary header and bounded layer lengths before use; it does not regenerate terrain or alter server coordinates. A revision conflict invalidates old requests and requires a fresh manifest.

## AD-008 — Village scene owns local composition

The canonical `Village.unity` scene owns its editable transforms and labels. The imported shared layout is a one-time reference only. Unity can export those transforms to a validated interoperable JSON copy under `Assets/_Etheria/Editor/Exports`; exporting does not overwrite the source layout or mutate the web/API project. A future shared publish action must be explicit and use the existing authorized API contract.
