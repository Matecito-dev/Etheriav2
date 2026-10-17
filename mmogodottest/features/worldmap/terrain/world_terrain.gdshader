shader_type spatial;
render_mode cull_disabled;

uniform sampler2D grass_albedo : source_color, repeat_enable;
uniform sampler2D grass_normal : hint_normal, repeat_enable;
uniform sampler2D grass_roughness : repeat_enable;
uniform sampler2D grass_ao : repeat_enable;
uniform sampler2D rock_albedo : source_color, repeat_enable;
uniform sampler2D rock_normal : hint_normal, repeat_enable;
uniform sampler2D rock_roughness : repeat_enable;
uniform sampler2D earth_albedo : source_color, repeat_enable;
uniform sampler2D earth_normal : hint_normal, repeat_enable;
uniform sampler2D earth_roughness : repeat_enable;
uniform sampler2D snow_albedo : source_color, repeat_enable;
uniform sampler2D snow_normal : hint_normal, repeat_enable;
uniform sampler2D snow_roughness : repeat_enable;
uniform sampler2D cobble_albedo : source_color, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, repeat_enable;
uniform sampler2D cobble_roughness : repeat_enable;

uniform float texture_scale = 0.10;
uniform float normal_strength : hint_range(0.0, 0.3) = 0.10;
uniform float triplanar_strength : hint_range(0.0, 1.0) = 0.0;
uniform float detail_near_distance = 5000.0;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.0;
uniform float shadow_strength : hint_range(0.0, 0.35) = 0.12;
uniform vec2 wind_direction = vec2(0.7, 0.3);
uniform vec2 voxel_grid_origin = vec2(-40000.0, -40000.0);
uniform vec2 voxel_cell_size = vec2(100.0, 100.0);
uniform float voxel_edge_strength : hint_range(0.0, 0.4) = 0.16;

varying vec3 etheria_world_pos;
varying vec3 etheria_world_normal;
varying vec2 etheria_surface_data;

void vertex() {
	etheria_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	etheria_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	etheria_surface_data = UV2;
}

void fragment() {
	vec2 uv = etheria_world_pos.xz * texture_scale;
	vec2 voxel_uv = fract((etheria_world_pos.xz - voxel_grid_origin) / max(voxel_cell_size, vec2(0.01)));
	vec2 voxel_edge_distance = min(voxel_uv, vec2(1.0) - voxel_uv);
	float voxel_edge = 1.0 - smoothstep(0.0, 0.032, min(voxel_edge_distance.x, voxel_edge_distance.y));
	float biome = floor(etheria_surface_data.x * 12.0 + 0.5);
	float moisture = clamp(etheria_surface_data.y, 0.0, 1.0);
	float height_factor = smoothstep(350.0, 1600.0, etheria_world_pos.y);
	float water_near = clamp(COLOR.a, 0.0, 1.0);
	float is_mountain = 1.0 - step(0.5, abs(biome - 2.0));
	float is_road = 1.0 - step(0.5, abs(biome - 4.0));
	float is_desert = 1.0 - step(0.5, abs(biome - 6.0));
	float is_swamp = 1.0 - step(0.5, abs(biome - 7.0));
	float is_tundra = 1.0 - step(0.5, abs(biome - 8.0));
	float is_hills = 1.0 - step(0.5, abs(biome - 9.0));
	float is_savanna = 1.0 - step(0.5, abs(biome - 11.0));
	float is_coast = 1.0 - step(0.5, abs(biome - 5.0));
	float is_water = 1.0 - step(0.5, abs(biome - 3.0));

	float snow_weight = max(is_tundra, max(is_mountain * height_factor, height_factor * 0.35));
	float rock_weight = max(is_mountain, is_hills * 0.78) * (1.0 - snow_weight * 0.78);
	float earth_weight = max(is_desert, max(is_road, max(is_coast * 0.78, is_savanna * 0.44)));
	earth_weight = max(earth_weight, is_swamp * (1.0 - moisture) * 0.35);
	float cobble_weight = is_road;
	float grass_weight = max(0.0, 1.0 - max(max(snow_weight, rock_weight), max(earth_weight, cobble_weight)));
	grass_weight = max(grass_weight, is_swamp * moisture * 0.42);
	float weight_sum = max(grass_weight + rock_weight + earth_weight + snow_weight + cobble_weight, 0.001);
	grass_weight /= weight_sum;
	rock_weight /= weight_sum;
	earth_weight /= weight_sum;
	snow_weight /= weight_sum;
	cobble_weight /= weight_sum;

	vec3 detail_color = vec3(0.0);
	vec3 detail_normal = vec3(0.0);
	float detail_roughness = 0.0;
	float detail_ao = 0.0;
	if (grass_weight > 0.005) {
		detail_color += texture(grass_albedo, uv).rgb * grass_weight;
		detail_normal += texture(grass_normal, uv).rgb * grass_weight;
		detail_roughness += texture(grass_roughness, uv).r * grass_weight;
		detail_ao += texture(grass_ao, uv).r * grass_weight;
	}
	if (rock_weight > 0.005) {
		vec3 rock_sample = texture(rock_albedo, uv).rgb;
		if (triplanar_strength > 0.001) {
			float slope = 1.0 - abs(normalize(etheria_world_normal).y);
			float camera_near = 1.0 - smoothstep(detail_near_distance * 0.45, detail_near_distance, distance(etheria_world_pos, CAMERA_POSITION_WORLD));
			float tri = triplanar_strength * camera_near * smoothstep(0.22, 0.78, slope);
			if (tri > 0.001) {
				vec3 tri_weights = pow(abs(normalize(etheria_world_normal)), vec3(4.0));
				tri_weights /= max(tri_weights.x + tri_weights.y + tri_weights.z, 0.001);
				vec3 rock_tri = texture(rock_albedo, etheria_world_pos.zy * texture_scale).rgb * tri_weights.x
					+ texture(rock_albedo, etheria_world_pos.xz * texture_scale).rgb * tri_weights.y
					+ texture(rock_albedo, etheria_world_pos.xy * texture_scale).rgb * tri_weights.z;
				rock_sample = mix(rock_sample, rock_tri, tri);
			}
		}
		detail_color += rock_sample * rock_weight;
		detail_normal += texture(rock_normal, uv).rgb * rock_weight;
		detail_roughness += texture(rock_roughness, uv).r * rock_weight;
	}
	if (earth_weight > 0.005) {
		detail_color += texture(earth_albedo, uv).rgb * earth_weight;
		detail_normal += texture(earth_normal, uv).rgb * earth_weight;
		detail_roughness += texture(earth_roughness, uv).r * earth_weight;
	}
	if (snow_weight > 0.005) {
		detail_color += texture(snow_albedo, uv).rgb * snow_weight;
		detail_normal += texture(snow_normal, uv).rgb * snow_weight;
		detail_roughness += texture(snow_roughness, uv).r * snow_weight;
	}
	if (cobble_weight > 0.005) {
		detail_color += texture(cobble_albedo, uv).rgb * cobble_weight;
		detail_normal += texture(cobble_normal, uv).rgb * cobble_weight;
		detail_roughness += texture(cobble_roughness, uv).r * cobble_weight;
	}
	vec3 voxel_color = pow(max(COLOR.rgb, vec3(0.0)), vec3(0.82));
	float water_weight = max(is_water * 0.82, water_near * (0.32 + moisture * 0.25));
	vec3 wet_color = mix(voxel_color, vec3(0.19, 0.38, 0.39), 0.32);
	vec3 pbr_tint = clamp(detail_color * 1.45 + vec3(0.12), vec3(0.18), vec3(1.25));
	float detail_visibility = 1.0 - smoothstep(detail_near_distance * 0.8, detail_near_distance * 2.4, distance(etheria_world_pos, CAMERA_POSITION_WORLD));
	vec3 surface_tint = mix(vec3(1.0), pbr_tint, 0.18 * detail_visibility);
	vec2 p = etheria_world_pos.xz * 0.000045 + wind_direction * TIME * 0.00035;
	float field_a = sin(p.x * 2.2 + sin(p.y * 0.9)) * cos(p.y * 1.7 - p.x * 0.35);
	float field_b = sin((p.x + p.y) * 1.15 + cos(p.x * 1.4)) * 0.38;
	float cloud = smoothstep(-0.08, 0.64, field_a + field_b);
	float shade = cloud * cloud_cover * shadow_strength * 0.72;
	ALBEDO = mix(voxel_color * surface_tint, wet_color, water_weight * 0.66) * (1.0 - shade) * (1.0 - voxel_edge * voxel_edge_strength * 0.72);
	if (normal_strength * detail_visibility > 0.001 && abs(etheria_world_normal.y) > 0.45) {
		NORMAL_MAP = detail_normal;
		NORMAL_MAP_DEPTH = normal_strength * detail_visibility;
	} else {
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
		NORMAL_MAP_DEPTH = 0.0;
	}
	ROUGHNESS = mix(0.92, detail_roughness, 0.46 * detail_visibility);
	AO = mix(1.0, detail_ao, 0.28 * detail_visibility * (1.0 - water_weight));
	AO_LIGHT_AFFECT = 0.10;
}
