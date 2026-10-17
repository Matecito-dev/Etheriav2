shader_type spatial;
render_mode cull_disabled;

uniform sampler2D grass_albedo : source_color, repeat_enable;
uniform sampler2D rock_albedo : source_color, repeat_enable;
uniform sampler2D earth_albedo : source_color, repeat_enable;
uniform sampler2D snow_albedo : source_color, repeat_enable;
uniform sampler2D cobble_albedo : source_color, repeat_enable;
uniform float texture_scale = 0.10;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.0;
uniform float shadow_strength : hint_range(0.0, 0.35) = 0.08;
uniform float detail_near_distance = 4200.0;
uniform vec2 wind_direction = vec2(0.7, 0.3);
uniform vec2 voxel_grid_origin = vec2(-40000.0, -40000.0);
uniform vec2 voxel_cell_size = vec2(100.0, 100.0);
uniform float voxel_edge_strength : hint_range(0.0, 0.4) = 0.08;

varying vec3 etheria_world_pos;
varying vec2 etheria_surface_data;

void vertex() {
	etheria_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	etheria_surface_data = UV2;
}

void fragment() {
	vec2 uv = etheria_world_pos.xz * texture_scale;
	vec2 voxel_uv = fract((etheria_world_pos.xz - voxel_grid_origin) / max(voxel_cell_size, vec2(0.01)));
	vec2 edge_distance = min(voxel_uv, vec2(1.0) - voxel_uv);
	float edge = 1.0 - smoothstep(0.0, 0.032, min(edge_distance.x, edge_distance.y));
	float biome = floor(etheria_surface_data.x * 12.0 + 0.5);
	float height_factor = smoothstep(350.0, 1600.0, etheria_world_pos.y);
	float water_near = clamp(COLOR.a, 0.0, 1.0);
	float mountain = 1.0 - step(0.5, abs(biome - 2.0));
	float road = 1.0 - step(0.5, abs(biome - 4.0));
	float desert = 1.0 - step(0.5, abs(biome - 6.0));
	float tundra = 1.0 - step(0.5, abs(biome - 8.0));
	float hills = 1.0 - step(0.5, abs(biome - 9.0));
	float savanna = 1.0 - step(0.5, abs(biome - 11.0));
	float snow = max(tundra, mountain * height_factor);
	float rock = max(mountain, hills * 0.78) * (1.0 - snow * 0.78);
	float earth = max(desert, max(road, savanna * 0.44));
	float cobble = road;
	float grass = max(0.0, 1.0 - max(max(snow, rock), max(earth, cobble)));
	float total = max(grass + rock + earth + snow + cobble, 0.001);
	grass /= total; rock /= total; earth /= total; snow /= total; cobble /= total;
	vec3 detail = vec3(0.0);
	if (grass > 0.005) { detail += texture(grass_albedo, uv).rgb * grass; }
	if (rock > 0.005) { detail += texture(rock_albedo, uv).rgb * rock; }
	if (earth > 0.005) { detail += texture(earth_albedo, uv).rgb * earth; }
	if (snow > 0.005) { detail += texture(snow_albedo, uv).rgb * snow; }
	if (cobble > 0.005) { detail += texture(cobble_albedo, uv).rgb * cobble; }
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(0.82));
	float water_weight = max((1.0 - step(0.5, abs(biome - 3.0))) * 0.82, water_near * 0.4);
	float detail_visibility = 1.0 - smoothstep(detail_near_distance * 0.8, detail_near_distance * 2.4, distance(etheria_world_pos, CAMERA_POSITION_WORLD));
	vec3 color = mix(base, base * mix(vec3(1.0), detail, 0.20 * detail_visibility), 1.0 - water_weight * 0.66);
	vec2 p = etheria_world_pos.xz * 0.000045 + wind_direction * TIME * 0.00035;
	float cloud = smoothstep(-0.08, 0.64, sin(p.x * 2.2 + sin(p.y * 0.9)) * cos(p.y * 1.7 - p.x * 0.35));
	float shade = cloud * cloud_cover * shadow_strength * 0.65;
	ALBEDO = color * (1.0 - shade) * (1.0 - edge * voxel_edge_strength * 0.72);
	ROUGHNESS = 0.94;
}
