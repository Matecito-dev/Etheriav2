shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 cloud_tint : source_color = vec4(0.94, 0.96, 0.95, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.34;
uniform float seed = 0.0;
uniform float drift = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	vec2 p = uv * vec2(1.0, 1.32);
	vec2 flow = vec2(drift * 0.00032, TIME * 0.006);
	vec2 seed_offset = vec2(seed, seed * 0.73);
	vec2 warp = vec2(
		noise2(p * 2.1 + seed_offset + flow),
		noise2(p * 2.1 + vec2(5.2, 1.7) - seed_offset * 0.6 + flow * 0.8)
	);
	vec2 cloud_p = p + (warp - 0.5) * 0.34;
	float large = noise2(cloud_p * 2.4 + seed_offset + flow);
	float medium = noise2(cloud_p * 5.2 - vec2(seed * 0.51, seed) + flow * 1.7);
	float fine = noise2(cloud_p * 10.4 + vec2(seed * 0.31, seed * 0.21) + flow * 2.4);
	float radius = length(cloud_p * vec2(0.91, 1.17));
	float ragged_edge = radius + (large - 0.5) * 0.28 + (medium - 0.5) * 0.12;
	float envelope = 1.0 - smoothstep(0.37, 1.04, ragged_edge);
	float cloud_field = large * 0.52 + medium * 0.32 + fine * 0.16;
	float vapor = smoothstep(0.39, 0.68, cloud_field + envelope * 0.32);
	float feather = smoothstep(0.0, 0.38, envelope);
	ALBEDO = cloud_tint.rgb * mix(0.78, 1.0, large) * mix(0.94, 1.0, medium);
	ALPHA = vapor * feather * opacity * cloud_tint.a;
}
