shader_type spatial;
render_mode cull_disabled;

uniform float cloud_strength : hint_range(0.0, 0.16) = 0.055;
uniform float daylight = 1.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_ao : filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_roughness : filter_linear_mipmap, repeat_enable;
uniform float ground_detail_strength : hint_range(0.0, 0.5) = 0.24;
uniform float normal_strength : hint_range(0.0, 0.3) = 0.08;
uniform vec2 voxel_grid_origin = vec2(-85.0, -53.0);
uniform vec2 voxel_cell_size = vec2(1.15, 1.15);
uniform float voxel_grout_strength : hint_range(0.0, 0.3) = 0.12;

varying vec3 etheria_world_pos;
varying vec3 etheria_world_normal;

void vertex() {
	etheria_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	etheria_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float cloud_field = sin(etheria_world_pos.x * 0.12 + sin(etheria_world_pos.z * 0.08 + TIME * 0.018))
		* cos(etheria_world_pos.z * 0.10 - etheria_world_pos.x * 0.025);
	float cloud_shadow = smoothstep(-0.25, 0.72, cloud_field) * cloud_strength;
	float grain = sin(etheria_world_pos.x * 2.3 + sin(etheria_world_pos.z * 1.7)) * 0.012;
	float fleck = step(0.968, fract(sin(dot(floor(etheria_world_pos.xz * 1.8), vec2(12.9898, 78.233))) * 43758.5453));
	vec2 voxel_cell = (etheria_world_pos.xz - voxel_grid_origin) / max(voxel_cell_size, vec2(0.001));
	vec2 cell_id = floor(voxel_cell);
	float cell_noise = fract(sin(dot(cell_id, vec2(127.0, 311.0)) * 12.9898) * 43758.5453);
	float cell_tint = 0.96 + cell_noise * 0.08;
	float surface_id = floor(COLOR.a * 4.0 + 0.5);
	vec2 uv = etheria_world_pos.xz * 0.24;
	vec3 sampled_albedo = vec3(0.5);
	vec3 sampled_normal = vec3(0.5, 0.5, 1.0);
	float sampled_ao = 1.0;
	float sampled_roughness = 0.92;
	if (surface_id < 0.5) {
		sampled_albedo = texture(grass_albedo, uv).rgb;
		sampled_normal = texture(grass_normal, uv).rgb;
		sampled_ao = texture(grass_ao, uv).r;
		sampled_roughness = texture(grass_roughness, uv).r;
	} else if (surface_id < 1.5 || (surface_id >= 2.5 && surface_id < 3.5)) {
		sampled_albedo = texture(earth_albedo, uv).rgb;
		sampled_normal = texture(earth_normal, uv).rgb;
		sampled_roughness = texture(earth_roughness, uv).r;
	} else if (surface_id < 2.5) {
		sampled_albedo = texture(stone_albedo, uv).rgb;
		sampled_normal = texture(stone_normal, uv).rgb;
		sampled_roughness = texture(stone_roughness, uv).r;
	} else {
		sampled_albedo = texture(rock_albedo, uv).rgb;
		sampled_normal = texture(rock_normal, uv).rgb;
		sampled_roughness = texture(rock_roughness, uv).r;
	}
	float detail_luminance = dot(sampled_albedo, vec3(0.299, 0.587, 0.114));
	float natural_variation = mix(1.0, mix(0.90, 1.12, smoothstep(0.035, 0.22, detail_luminance)), ground_detail_strength);
	vec3 palette = COLOR.rgb;
	vec3 voxel_surface = mix(palette, palette * sampled_albedo * 1.45, ground_detail_strength);
	voxel_surface *= vec3(1.18, 1.20, 1.03) * cell_tint * natural_variation * (0.99 + grain + fleck * 0.022);
	vec2 edge_distance = min(fract(voxel_cell), 1.0 - fract(voxel_cell)) * voxel_cell_size;
	float voxel_edge = 1.0 - smoothstep(0.018, 0.055, min(edge_distance.x, edge_distance.y));
	float block_shading = 1.0 - voxel_edge * voxel_grout_strength;
	ALBEDO = voxel_surface * block_shading * (1.0 - cloud_shadow) * mix(0.99, 1.0, daylight);
	if (normal_strength > 0.001 && abs(etheria_world_normal.y) > 0.45) {
		NORMAL_MAP = sampled_normal;
		NORMAL_MAP_DEPTH = normal_strength;
	} else {
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
		NORMAL_MAP_DEPTH = 0.0;
	}
	EMISSION = voxel_surface * mix(0.012, 0.004, daylight);
	float dampness = clamp(wetness * 0.72, 0.0, 1.0);
	ROUGHNESS = mix(0.97, sampled_roughness, ground_detail_strength * 0.70) * mix(1.0, 0.78, dampness);
	SPECULAR = 0.12 + wetness * 0.20;
	AO = mix(1.0, sampled_ao, ground_detail_strength * 0.20);
	AO_LIGHT_AFFECT = 0.08;
}
