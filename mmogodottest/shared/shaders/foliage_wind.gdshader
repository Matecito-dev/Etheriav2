shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float base_roughness : hint_range(0.0, 1.0) = 0.9;
uniform float wind_strength : hint_range(0.0, 0.12) = 0.035;
uniform float wind_speed : hint_range(0.0, 2.0) = 0.62;
uniform float normal_strength : hint_range(0.0, 1.0) = 0.18;

varying vec3 etheria_world_pos;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float height_mask = smoothstep(0.08, 2.2, VERTEX.y);
	float sway = sin(TIME * wind_speed + world.x * 0.17 + world.z * 0.21) * wind_strength * height_mask;
	VERTEX.x += sway;
	etheria_world_pos = world;
}

void fragment() {
	vec4 texel = texture(albedo_texture, UV) * base_color;
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	if (normal_strength > 0.001) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	} else {
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
		NORMAL_MAP_DEPTH = 0.0;
	}
	ROUGHNESS = base_roughness;
}
