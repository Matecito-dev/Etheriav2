extends Node

const COLORS := [
	"#24472e", "#173f66", "#762f32", "#49316b", "#a75d24", "#18716b",
	"#be9a42", "#d4c6a1", "#272b31", "#9b3c68", "#66743b", "#3f7180",
]
const SHAPES := ["heater", "round", "kite", "banner"]
const PATTERNS := ["solid", "diagonal", "perPale", "perFess", "quartered", "chevron"]
const SYMBOLS := ["wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star"]
const DISPLAY_TYPES := ["shield", "city-banner", "alliance-standard"]
const SHIELD_PATHS := {
	"heater": "M16 12 Q64 2 112 12 L108 76 Q103 112 64 136 Q25 112 20 76 Z",
	"round": "M64 7 C96 7 116 28 116 58 C116 94 91 121 64 137 C37 121 12 94 12 58 C12 28 32 7 64 7 Z",
	"kite": "M18 12 H110 L103 76 Q96 113 64 137 Q32 113 25 76 Z",
	"banner": "M18 12 H110 V108 L64 136 L18 108 Z",
}
const SYMBOL_PATHS := {
	"wolf": "<path d=\"M34 31 22 19l3 27-5 15 12-4 9 19 10-9 13 4 10-14-2-20-16-13-12 10-10-3Z\"/><path d=\"m43 49 5 2m18-2-5 2\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"4\" stroke-linecap=\"round\"/><path d=\"m48 61 8 3 7-4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"3\" stroke-linecap=\"round\"/>",
	"eagle": "<path d=\"M64 49 55 37 10 22l18 30-18 7 33 5 21 22 21-22 33-5-18-7 18-30-45 15-9 12Z\"/><path d=\"M64 43v46\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"5\"/><path d=\"m64 45 13-12-3 21-10 9-10-9-3-21 13 12Z\"/>",
	"dragon": "<path d=\"M94 28 72 20 48 29 34 44l15 4-9 12 18-2 13 9-3 22 14-15 14-4 9-13-17-5 16-9-18-3 8-12Z\"/><path d=\"m58 36-21-15 8 25m26 12 19 17\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"5\" stroke-linejoin=\"round\"/>",
	"castle": "<path d=\"M26 86V43h13V28h16v15h18V28h16v15h13v43h-22V65H48v21H26Z\"/><path d=\"M20 91h88v10H20zM57 71h14v20H57z\"/><path d=\"M27 50h10v14H27zm50 0h10v14H77z\"/>",
	"sword": "<path d=\"m64 14 13 42-13 13-13-13 13-42Z\"/><path d=\"M59 68h10v26H59zM43 88h42v9H43zM53 101h22v7H53z\"/>",
	"crown": "<path d=\"m19 44 23 17 22-35 22 35 23-17-9 49H28l-9-49Z\"/><path d=\"M30 101h68v8H30zM19 37h10v10H19zm40-17h10v10H59zm39 17h10v10H98z\"/>",
	"axe": "<path d=\"M61 25h9v82h-9zM70 30c27-2 37 11 35 31-2 14-14 20-35 18V30Zm0 11v27c10 1 17-4 18-13 1-9-5-14-18-14Z\"/>",
	"tree": "<path d=\"m64 14 30 34H77l24 27H71v19h18v10H39V94h18V75H27l24-27H34l30-34Z\"/><path d=\"M59 101h10v9H59z\"/>",
	"star": "<path d=\"m64 15 13 30 33 3-25 22 8 33-29-18-29 18 8-33-25-22 33-3 13-30Z\"/>",
}

const CACHE_LIMIT := 128
var _texture_cache: Dictionary = {}
var _cache_order: Array[String] = []

func default_config(seed: String) -> Dictionary:
	var hash_value: int = 2166136261
	for index in range(seed.length()):
		hash_value = ((hash_value ^ seed.unicode_at(index)) * 16777619) & 0xffffffff
	var primary_index := hash_value % COLORS.size()
	var secondary_index := ((hash_value >> 7) % COLORS.size())
	if secondary_index == primary_index:
		secondary_index = (secondary_index + 1) % COLORS.size()
	return {
		"shape": SHAPES[(hash_value >> 3) % SHAPES.size()],
		"primaryColor": COLORS[primary_index],
		"secondaryColor": COLORS[secondary_index],
		"symbol": SYMBOLS[(hash_value >> 11) % SYMBOLS.size()],
		"pattern": PATTERNS[(hash_value >> 17) % PATTERNS.size()],
	}

func normalize_config(value: Variant, seed: String = "etheria") -> Dictionary:
	var fallback := default_config(seed)
	if not value is Dictionary:
		return fallback
	var config: Dictionary = value
	var shape := str(config.get("shape", ""))
	var pattern := str(config.get("pattern", ""))
	var symbol := str(config.get("symbol", ""))
	var primary := str(config.get("primaryColor", ""))
	var secondary := str(config.get("secondaryColor", ""))
	if not SHAPES.has(shape) or not PATTERNS.has(pattern) or not SYMBOLS.has(symbol):
		return fallback
	if not _is_hex_color(primary) or not _is_hex_color(secondary):
		return fallback
	return {"shape": shape, "primaryColor": primary.to_lower(), "secondaryColor": secondary.to_lower(), "symbol": symbol, "pattern": pattern}

func emblem_texture(value: Variant, seed: String = "etheria", display: String = "shield", pixel_size: int = 128) -> Texture2D:
	if not DISPLAY_TYPES.has(display):
		display = "shield"
	var size := clampi(pixel_size, 32, 512)
	var config := normalize_config(value, seed)
	var cache_key := "%d:%s:%s" % [size, display, JSON.stringify(config)]
	if _texture_cache.has(cache_key):
		_cache_order.erase(cache_key)
		_cache_order.append(cache_key)
		return _texture_cache[cache_key] as Texture2D
	var image := Image.new()
	var error := image.load_svg_from_string(_create_svg(config, display, size))
	if error != OK:
		push_warning("No se pudo rasterizar el emblema heráldico: %s" % error_string(error))
		return null
	var texture := ImageTexture.create_from_image(image)
	_texture_cache[cache_key] = texture
	_cache_order.append(cache_key)
	while _cache_order.size() > CACHE_LIMIT:
		var oldest: String = _cache_order.pop_front()
		_texture_cache.erase(oldest)
	return texture

func _is_hex_color(value: String) -> bool:
	if value.length() != 7 or not value.begins_with("#"):
		return false
	for index in range(1, value.length()):
		if not "0123456789abcdefABCDEF".contains(value.substr(index, 1)):
			return false
	return true

func _create_svg(config: Dictionary, display: String, size: int) -> String:
	var shape := str(config.shape)
	var symbol := str(config.symbol)
	var primary := str(config.primaryColor)
	var secondary := str(config.secondaryColor)
	var path: String
	var inner_path: String
	var is_shield := display == "shield"
	if is_shield:
		path = str(SHIELD_PATHS[shape])
		inner_path = "M22 17 Q64 8 106 17 L102 75 Q98 106 64 128 Q30 106 26 75 Z"
	else:
		if display == "city-banner":
			path = "M22 12 H106 V105 L64 132 L22 105 Z"
			inner_path = "M27 18 H101 V101 L64 124 L27 101 Z"
		else:
			path = "M20 12 H108 V104 Q103 121 64 138 Q25 121 20 104 Z"
			inner_path = "M25 18 H103 V101 Q98 116 64 130 Q30 116 25 101 Z"
	var motif: String = str(SYMBOL_PATHS[symbol])
	var pattern_markup := _pattern_markup(str(config.pattern), secondary)
	var clip_id := "etheria-heraldry-clip"
	return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 128 144\"><defs><clipPath id=\"%s\"><path d=\"%s\"/></clipPath><linearGradient id=\"etheria-shade\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\"><stop stop-color=\"#fff\"/><stop offset=\".48\" stop-color=\"#fff\" stop-opacity=\"0\"/><stop offset=\"1\" stop-color=\"#000\"/></linearGradient></defs><path d=\"%s\" fill=\"%s\"/><g clip-path=\"url(#%s)\">%s</g><path d=\"%s\" fill=\"none\" stroke=\"#d8bc79\" stroke-width=\"5\" stroke-linejoin=\"round\"/><path d=\"%s\" fill=\"none\" stroke=\"#f2e2b7\" stroke-width=\"1.5\" opacity=\".82\"/><g fill=\"#f5e6bd\" stroke=\"#f5e6bd\" stroke-linejoin=\"round\" transform=\"translate(0 4)\">%s</g><path d=\"%s\" fill=\"url(#etheria-shade)\" opacity=\".13\"/></svg>" % [size, size, clip_id, path, path, primary, clip_id, pattern_markup, path, inner_path, motif, path]

func _pattern_markup(pattern: String, secondary: String) -> String:
	match pattern:
		"diagonal": return "<path d=\"M-12 36 38-14h22L10 36Zm0 44 94-94h22L10 80Zm44 44 94-94v22l-72 72Z\" fill=\"%s\" opacity=\".78\"/>" % secondary
		"perPale": return "<path d=\"M0 0h64v144H0z\" fill=\"%s\" opacity=\".82\"/>" % secondary
		"perFess": return "<path d=\"M0 0h128v72H0z\" fill=\"%s\" opacity=\".82\"/>" % secondary
		"quartered": return "<path d=\"M0 0h64v72H0zm64 72h64v72H64z\" fill=\"%s\" opacity=\".82\"/>" % secondary
		"chevron": return "<path d=\"m-8 20 72 40 72-40v25L64 85-8 45Zm0 49 72 40 72-40v25l-72 40-72-40Z\" fill=\"%s\" opacity=\".78\"/>" % secondary
		_: return ""
