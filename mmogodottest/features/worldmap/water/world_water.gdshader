shader_type spatial;
render_mode cull_disabled;

uniform vec4 shallow_color : source_color = vec4(0.20, 0.54, 0.60, 1.0);
uniform vec4 deep_color : source_color = vec4(0.035, 0.20, 0.29, 1.0);
uniform vec4 foam_color : source_color = vec4(0.70, 0.84, 0.80, 1.0);
uniform float wave_height : hint_range(0.0, 0.35) = 0.10;
uniform float flow_speed : hint_range(0.0, 3.0) = 0.72;
uniform float foam_strength : hint_range(0.0, 0.35) = 0.13;

varying vec3 etheria_world_pos;

void vertex() {
	float phase = VERTEX.x * 0.052 + VERTEX.z * 0.041;
	VERTEX.y += sin(phase + TIME * flow_speed) * wave_height;
	VERTEX.y += sin(phase * 1.7 - TIME * flow_speed * 0.63) * wave_height * 0.38;
	etheria_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = etheria_world_pos.xz * 0.092;
	float wave_a = sin(dot(p, vec2(0.82, 0.57)) + TIME * flow_speed);
	float wave_b = sin(dot(p, vec2(-0.34, 0.94)) - TIME * flow_speed * 0.71);
	float wave_c = sin((p.x + p.y) * 2.7 + TIME * flow_speed * 0.42);
	float ripple = (wave_a + wave_b * 0.62 + wave_c * 0.22) * 0.5;
	float light_ripple = smoothstep(0.55, 0.98, ripple) * 0.10;
	float foam = smoothstep(0.89, 1.0, ripple) * foam_strength;
	vec3 water = mix(deep_color.rgb, shallow_color.rgb, clamp(0.48 + ripple * 0.20, 0.0, 1.0));
	ALBEDO = mix(water + light_ripple, foam_color.rgb, foam);
	ROUGHNESS = 0.24;
	SPECULAR = 0.56;
	METALLIC = 0.02;
}
