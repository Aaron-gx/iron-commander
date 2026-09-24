// 加载屏噪点 + 扫描线（2D CanvasItem）
// 用途：加载屏/过场/战斗开始前的"战术屏幕"质感。
// 渲染器：gl_compatibility（CanvasItem）
// 性能：每片元 0 次外部纹理采样，值噪声生成噪点。
shader_type canvas_item;

// 噪点强度 0~1
uniform float noise_strength : hint_range(0.0, 1.0) = 0.12;
// 噪点粒度（越小越细密）
uniform float noise_scale : hint_range(1.0, 200.0) = 90.0;
// 扫描线强度
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.08;
// 扫描线密度
uniform float scanline_density : hint_range(1.0, 200.0) = 60.0;
// 垂直扫过的高光带速度
uniform float sweep_speed : hint_range(0.0, 3.0) = 0.6;
// 高光带强度
uniform float sweep_strength : hint_range(0.0, 1.0) = 0.18;
// 是否启用滚动噪点（时间驱动）
uniform bool animated = true;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);

	// 动态噪点（白噪声）
	vec2 n_uv = UV * noise_scale;
	if (animated) {
		n_uv += vec2(TIME * 40.0, TIME * 23.0);
	}
	float grain = hash21(n_uv);

	// 扫描线：水平明暗条纹
	float scan = 0.5 + 0.5 * sin(UV.y * scanline_density * TAU);

	// 垂直扫过高光带（从屏幕顶部往下）
	float sweep = 0.0;
	if (animated) {
		float y = fract(TIME * sweep_speed);
		sweep = exp(-pow((UV.y - y) / 0.06, 2.0));
	}

	// 叠加
	vec3 col = base.rgb;
	col += vec3(grain) * noise_strength * 0.5;
	col += vec3(scan) * scanline_strength;
	col += vec3(0.8, 0.9, 1.0) * sweep * sweep_strength;

	// 保持原有透明度
	COLOR = vec4(col, base.a);
}
