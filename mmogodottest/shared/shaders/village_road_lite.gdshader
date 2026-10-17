shader_type spatial;
render_mode cull_disabled;

uniform vec4 road_color : source_color = vec4(0.55, 0.42, 0.27, 1.0);
uniform int road_style = 1;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D wood_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float texture_detail_strength : hint_range(0.0, 1.0) = 0.22;

void fragment() {
	float row = floor(UV.y * 7.4);
	vec2 local_tile = fract(vec2(UV.x * 4.7 + mod(row, 2.0) * 0.5, UV.y * 7.4));
	float edge_distance = min(min(local_tile.x, 1.0 - local_tile.x), min(local_tile.y, 1.0 - local_tile.y));
	float cell_noise = fract(sin(dot(floor(UV * vec2(4.7, 7.4)), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 base = road_color.rgb * (0.91 + cell_noise * 0.12) * mix(0.66, 1.0, smoothstep(0.055, 0.12, edge_distance));
	vec2 uv = UV * vec2(0.26, 0.30);
	vec3 detail = vec3(0.5);
	if (road_style == 0) {
		detail = texture(earth_albedo, uv).rgb;
	} else if (road_style == 3) {
		detail = texture(wood_albedo, uv).rgb;
	} else {
		detail = texture(cobble_albedo, uv).rgb;
	}
	ALBEDO = mix(base, base * detail * 1.55, texture_detail_strength);
	ROUGHNESS = 0.97;
}
