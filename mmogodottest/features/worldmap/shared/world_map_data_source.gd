@tool
class_name WorldMapDataSource
extends RefCounted

const MAX_TERRAIN_CELLS := 1_440_000
const CHUNK_CELLS := 64

static func decode_ewm3(payload: PackedByteArray, terrain_version: String = "") -> Dictionary:
	var bytes := payload
	if bytes.size() >= 2 and bytes[0] == 0x1f and bytes[1] == 0x8b:
		bytes = bytes.decompress_dynamic(32 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	if bytes.size() < 24 or bytes.slice(0, 4).get_string_from_ascii() != "EWM3":
		return {}
	var cols := _read_u32_le(bytes, 4)
	var rows := _read_u32_le(bytes, 8)
	var count := cols * rows
	if cols < 2 or rows < 2 or count > MAX_TERRAIN_CELLS or bytes.size() < 24 + count * 5:
		return {}
	var offset := 24
	return {
		"cols": cols,
		"rows": rows,
		"width": float(_read_u32_le(bytes, 12)),
		"height": float(_read_u32_le(bytes, 16)),
		"seed": _read_u32_le(bytes, 20),
		"cells": bytes.slice(offset, offset + count),
		"heights": bytes.slice(offset + count, offset + count * 2),
		"river_flow": bytes.slice(offset + count * 2, offset + count * 3),
		"lake_mask": bytes.slice(offset + count * 3, offset + count * 4),
		"moisture": bytes.slice(offset + count * 4, offset + count * 5),
		"version": terrain_version,
	}

static func decode_ewc1(payload: PackedByteArray, terrain_version: String = "") -> Dictionary:
	var bytes := payload
	if bytes.size() >= 2 and bytes[0] == 0x1f and bytes[1] == 0x8b:
		bytes = bytes.decompress_dynamic(128 * 1024, FileAccess.COMPRESSION_GZIP)
	if bytes.size() < 52 or bytes.slice(0, 4).get_string_from_ascii() != "EWC1" or _read_u16_le(bytes, 4) != 1:
		return {}
	if int(bytes[6]) not in [1, 2, 4] or int(bytes[7]) != 5:
		return {}
	var chunk_x := _read_u32_le(bytes, 8)
	var chunk_y := _read_u32_le(bytes, 12)
	var global_cols := _read_u32_le(bytes, 16)
	var global_rows := _read_u32_le(bytes, 20)
	var sample_cols := _read_u16_le(bytes, 48)
	var sample_rows := _read_u16_le(bytes, 50)
	var count := sample_cols * sample_rows
	if sample_cols < 2 or sample_rows < 2 or sample_cols > 80 or sample_rows > 80 or bytes.size() != 52 + count * 5:
		return {}
	var offset := 52
	var terrain := {
		"cols": sample_cols, "rows": sample_rows,
		"global_cols": global_cols, "global_rows": global_rows,
		"width": float(_read_u32_le(bytes, 24)), "height": float(_read_u32_le(bytes, 28)),
		"seed": _read_u32_le(bytes, 32), "origin_col": _read_u32_le(bytes, 36), "origin_row": _read_u32_le(bytes, 40),
		"local_chunk_col": _read_u16_le(bytes, 44), "local_chunk_row": _read_u16_le(bytes, 46),
		"chunk_cx": chunk_x, "chunk_cy": chunk_y, "lod_hint": int(bytes[6]), "sample_step": maxi(1, int(bytes[6])),
		"chunk_local": true, "version": terrain_version,
		"cells": bytes.slice(offset, offset + count),
		"heights": bytes.slice(offset + count, offset + count * 2),
		"river_flow": bytes.slice(offset + count * 2, offset + count * 3),
		"lake_mask": bytes.slice(offset + count * 3, offset + count * 4),
		"moisture": bytes.slice(offset + count * 4, offset + count * 5),
	}
	return terrain

static func apply_design(base_terrain: Dictionary, design: Dictionary) -> Dictionary:
	if base_terrain.is_empty():
		return {}
	var result := base_terrain.duplicate()
	for key in ["cells", "heights", "river_flow", "lake_mask", "moisture"]:
		result[key] = (base_terrain.get(key, PackedByteArray()) as PackedByteArray).duplicate()
	var chunks: Variant = design.get("terrainPatches", {})
	if not chunks is Dictionary:
		return result
	for chunk_key in chunks:
		var coords := str(chunk_key).split(",")
		if coords.size() != 2:
			continue
		var cx := int(coords[0])
		var cy := int(coords[1])
		if cx < 0 or cy < 0:
			continue
		var records := Marshalls.base64_to_raw(str(chunks[chunk_key]))
		if records.size() % 8 != 0:
			continue
		for offset in range(0, records.size(), 8):
			var local_index := int(records[offset]) | (int(records[offset + 1]) << 8)
			var mask := int(records[offset + 2])
			if local_index >= CHUNK_CELLS * CHUNK_CELLS or mask == 0 or (mask & 0xe0) != 0:
				continue
			var col := cx * CHUNK_CELLS + local_index % CHUNK_CELLS
			var row := cy * CHUNK_CELLS + int(local_index / CHUNK_CELLS)
			if col >= int(result.cols) or row >= int(result.rows):
				continue
			var index := row * int(result.cols) + col
			for layer in range(5):
				if (mask & (1 << layer)) != 0:
					var field: String = ["cells", "heights", "river_flow", "lake_mask", "moisture"][layer]
					(result[field] as PackedByteArray)[index] = records[offset + 3 + layer]
	return result

static func _read_u32_le(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8) | (int(bytes[offset + 2]) << 16) | (int(bytes[offset + 3]) << 24)

static func _read_u16_le(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)
