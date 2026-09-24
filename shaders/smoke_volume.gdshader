// 程序化烟柱（替代 GPUParticles 烟，用一张不断上涌的片 + 程序化纹理）
// 用途：战场建筑起火后的持续烟柱。比 GPUParticles3D 更省（单 mesh，无粒子管理开销）。
// 渲染器：gl_compatibility（Spatial）
// 性能：每片元 1 次纹理采样（程序化噪声在 fragment 内生成，0 次外部纹理）。
// 用法：一个细长 quad（约 1xN），UV.y 沿高度。挂到燃烧点，配合 alpha 混合。
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

// 烟色（深灰，透光）
uniform vec4 smoke_color : source_color = vec4(0.16, 0.16, 0.17, 0.75);
// 翻滚幅度
uniform float turbulence : hint_range(0.0, 0.5) = 0.22;
// 上升速度
uniform float rise_speed : hint_range(0.0, 3.0) = 0.9;
// 烟柱膨胀（越往上越宽）
uniform float spread : hint_range(0.0, 0.6) = 0.30;
// 底部较实、顶部渐淡
uniform float top_fade : hint_range(0.0, 1.0) = 0.6;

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

void fragment() {
	// UV.y = 高度，0 底部，1 顶部
	float h = UV.y;

	// 时间驱动烟往上涌
	vec2 n_uv = vec2(UV.x * 2.0, UV.y * 6.0);
	n_uv.y -= TIME * rise_speed;

	// 多层噪声：大块翻滚 + 细碎
	float n1 = value_noise(n_uv);
	float n2 = value_noise(n_uv * 2.3 + vec2(17.0, 5.0));

	// 烟的主体形状：越往顶越淡（alpha 衰减）
	float body = smoothstep(0.0, 1.0, h) * (1.0 - smoothstep(0.5, 1.0, h) * top_fade);

	// 翻滚扰动：噪声破坏边缘
	float roll = smoothstep(0.30, 0.75, n1 * 0.7 + n2 * 0.3);

	// 膨胀：顶部更宽（用 UV.x 越靠边越透明）
	float edge = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 2.0);
	edge = mix(edge, 1.0, h * spread);

	float alpha = body * roll * edge;

	// 烟色沿高度变浅（顶部被阳光照亮）
	vec3 col = mix(smoke_color.rgb, smoke_color.rgb * 1.4, h * 0.5);

	ALBEDO = col;
	ALPHA = smoke_color.a * alpha;
	// 无镜面，柔和
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}
