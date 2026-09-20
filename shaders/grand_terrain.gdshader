shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	float slope = 1.0 - clamp(dot(normalize(world_normal), vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	float detail = value_noise(world_pos.xz * 0.028) * 0.10 + value_noise(world_pos.xz * 0.007) * 0.16;
	vec3 grass = texture(grass_tex, world_pos.xz * 0.018).rgb * vec3(0.57, 0.65, 0.48) + detail * 0.12;
	vec3 earth = vec3(0.28, 0.24, 0.17) + detail * 0.55;
	vec3 weights = pow(abs(normalize(world_normal)), vec3(4.0));
	weights /= max(weights.x + weights.y + weights.z, 0.001);
	vec3 rock = (texture(rock_tex, world_pos.zy * 0.025).rgb * weights.x + texture(rock_tex, world_pos.xz * 0.025).rgb * weights.y + texture(rock_tex, world_pos.xy * 0.025).rgb * weights.z) * 0.65;
	vec3 snow = vec3(0.76, 0.80, 0.82);
	vec3 albedo = mix(grass, earth, smoothstep(0.16, 0.42, slope));
	albedo = mix(albedo, rock, smoothstep(0.38, 0.72, slope));
	albedo = mix(albedo, snow, smoothstep(510.0, 780.0, world_pos.y) * (1.0 - smoothstep(0.3, 0.7, slope)));
	ALBEDO = albedo;
	NORMAL_MAP=mix(texture(grass_normal,world_pos.xz*0.018).rgb,texture(rock_normal,world_pos.xz*0.025).rgb,smoothstep(0.2,0.6,slope));
	NORMAL_MAP_DEPTH=0.55;
	ROUGHNESS = 0.92;
	SPECULAR = 0.18;
}
