shader_type spatial;
render_mode cull_disabled;

uniform vec4 road_color : source_color = vec4(0.55, 0.42, 0.27, 1.0);
uniform int road_style = 1;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D wood_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D wood_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wood_roughness : filter_linear_mipmap, repeat_enable;
uniform float texture_detail_strength : hint_range(0.0, 1.0) = 0.35;
uniform float normal_strength : hint_range(0.0, 0.25) = 0.08;

void fragment() {
	float row = floor(UV.y * 7.4);
	vec2 local_tile = fract(vec2(UV.x * 4.7 + mod(row, 2.0) * 0.5, UV.y * 7.4));
	float edge_distance = min(min(local_tile.x, 1.0 - local_tile.x), min(local_tile.y, 1.0 - local_tile.y));
	float stone_face = smoothstep(0.055, 0.12, edge_distance);
	float cell_noise = fract(sin(dot(floor(UV * vec2(4.7, 7.4)), vec2(12.9898, 78.233))) * 43758.5453);
	float shade = 0.91 + cell_noise * 0.12;
	vec3 procedural_color = road_color.rgb * shade;
	vec2 texture_uv = UV * vec2(0.26, 0.30);
	vec3 detail_albedo = vec3(0.5);
	vec3 detail_normal = vec3(0.5, 0.5, 1.0);
	float detail_rough = 0.96;
	if (road_style == 0) {
		detail_albedo = texture(earth_albedo, texture_uv).rgb;
		detail_normal = texture(earth_normal, texture_uv).rgb;
		detail_rough = texture(earth_roughness, texture_uv).r;
	} else if (road_style == 3) {
		detail_albedo = texture(wood_albedo, texture_uv).rgb;
		detail_normal = texture(wood_normal, texture_uv).rgb;
		detail_rough = texture(wood_roughness, texture_uv).r;
	} else {
		detail_albedo = texture(cobble_albedo, texture_uv).rgb;
		detail_normal = texture(cobble_normal, texture_uv).rgb;
		detail_rough = texture(cobble_roughness, texture_uv).r;
	}
	ALBEDO = mix(procedural_color, procedural_color * detail_albedo * 1.55, texture_detail_strength);
	if (normal_strength > 0.001) {
		NORMAL_MAP = detail_normal;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	ROUGHNESS = mix(0.97, detail_rough, texture_detail_strength * 0.72);
	METALLIC = 0.0;
	SPECULAR = 0.12;
}
