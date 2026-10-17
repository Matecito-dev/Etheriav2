shader_type spatial;
render_mode cull_disabled;

uniform float cloud_strength : hint_range(0.0, 0.16) = 0.035;
uniform float daylight = 1.0;
uniform float wetness = 0.0;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float ground_detail_strength : hint_range(0.0, 0.5) = 0.13;
uniform vec2 voxel_grid_origin = vec2(-85.0, -53.0);
uniform vec2 voxel_cell_size = vec2(1.15, 1.15);
uniform float voxel_grout_strength : hint_range(0.0, 0.3) = 0.08;
varying vec3 etheria_world_pos;

void vertex() {
	etheria_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float cloud_field = sin(etheria_world_pos.x * 0.12 + sin(etheria_world_pos.z * 0.08 + TIME * 0.018))
		* cos(etheria_world_pos.z * 0.10 - etheria_world_pos.x * 0.025);
	float cloud_shadow = smoothstep(-0.25, 0.72, cloud_field) * cloud_strength;
	float surface_id = floor(COLOR.a * 4.0 + 0.5);
	vec2 uv = etheria_world_pos.xz * 0.24;
	vec3 albedo = texture(grass_albedo, uv).rgb;
	if (surface_id >= 0.5 && surface_id < 1.5) {
		albedo = texture(earth_albedo, uv).rgb;
	} else if (surface_id < 2.5) {
		albedo = texture(stone_albedo, uv).rgb;
	} else if (surface_id < 3.5) {
		albedo = texture(earth_albedo, uv).rgb;
	} else {
		albedo = texture(rock_albedo, uv).rgb;
	}
	vec2 cell = (etheria_world_pos.xz - voxel_grid_origin) / max(voxel_cell_size, vec2(0.001));
	vec2 edge_distance = min(fract(cell), 1.0 - fract(cell)) * voxel_cell_size;
	float edge = 1.0 - smoothstep(0.018, 0.055, min(edge_distance.x, edge_distance.y));
	float variation = mix(1.0, 0.93 + dot(albedo, vec3(0.299, 0.587, 0.114)) * 0.14, ground_detail_strength);
	ALBEDO = COLOR.rgb * vec3(1.18, 1.20, 1.03) * mix(vec3(1.0), albedo * 1.45, ground_detail_strength) * variation
		* (1.0 - edge * voxel_grout_strength) * (1.0 - cloud_shadow);
	ROUGHNESS = mix(0.96, 0.80, wetness * 0.20);
	EMISSION = ALBEDO * mix(0.01, 0.004, daylight);
}
