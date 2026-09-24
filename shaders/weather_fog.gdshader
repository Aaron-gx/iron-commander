// GPU 雾团（全屏 2D 后处理，替代 weather_overlay.gd 里 CPU 绘制的 26 个圆）
// 用法：全屏 ColorRect，挂本着色器。用多频值噪声生成大块飘动的雾。
// 渲染器：gl_compatibility（CanvasItem，无需 SCREEN_TEXTURE）
// 性能：每片元 0 次外部纹理采样，4 层噪声合成（一次 fragment 内），远快于逐圆 draw_circle。
shader_type canvas_item;

// 雾浓度 0~1
uniform float density : hint_range(0.0, 1.0) = 0.7;
// 雾的明暗色（偏灰白）
uniform vec3 fog_color : source_color = vec3(0.74, 0.78, 0.76);
// 雾块尺度（越大块越少）
uniform float scale : hint_range(0.5, 6.0) = 1.6;
// 飘动速度
uniform float speed : hint_range(0.0, 2.0) = 0.25;
// 底雾（始终存在的均匀薄雾）
uniform float base_fog : hint_range(0.0, 0.5) = 0.12;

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

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = p * 2.03 + vec2(13.1, 7.7);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	// 世界时间让雾缓慢漂移
	uv += TIME * speed * 0.08;

	// 多层噪声合成出大块雾团 + 细碎雾
	float n1 = fbm(uv * 1.3 * scale);
	float n2 = fbm(uv * 4.1 * scale + TIME * speed * 0.04);
	float fog = n1 * 0.7 + n2 * 0.3;

	// 平滑成雾团（抬升、对比）
	fog = smoothstep(0.28, 0.85, fog);

	// 加入均匀底雾
	float total = clamp(base_fog + fog * density, 0.0, 1.0);

	COLOR = vec4(fog_color, total);
}
