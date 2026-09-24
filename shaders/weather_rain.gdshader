// GPU 雨滴（全屏 2D 后处理，替代 weather_overlay.gd 里 CPU 绘制的 220 条线）
// 用法：一个全屏 ColorRect，挂本着色器，用 shader_parameter 控制雨量。
// 渲染器：gl_compatibility（CanvasItem 着色器，无需 SCREEN_TEXTURE）
// 性能：每片元 0 次外部纹理采样，用 UV 数学生成雨丝。远快于逐条 draw_line。
shader_type canvas_item;

// 雨量强度 0~1（0 时完全透明，可做平滑过渡）
uniform float intensity : hint_range(0.0, 1.0) = 0.6;
// 雨丝长度（屏幕相对）
uniform float streak_len : hint_range(0.005, 0.08) = 0.045;
// 雨滴密度（越大越密，注意是数值噪声频率）
uniform float density : hint_range(2.0, 60.0) = 26.0;
// 雨速（沿屏幕下落）
uniform float speed : hint_range(0.1, 2.0) = 0.85;
// 风偏（x 方向的漂移）
uniform float wind : hint_range(-0.8, 0.8) = 0.16;
// 雨丝颜色
uniform vec4 rain_color : source_color = vec4(0.62, 0.70, 0.84, 1.0);
// 雨滴在屏幕上的亮度散布
uniform float brightness : hint_range(0.0, 2.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	// 屏幕坐标（1x1 空间），加风偏 + 下落
	vec2 uv = UV;
	vec2 wind_vel = vec2(wind, speed);

	// 世界时间驱动下落：让雨丝循环
	uv.y -= TIME * wind_vel.y;
	uv.x -= TIME * wind_vel.x;

	// 把屏幕切成一格格的"雨滴槽"
	vec2 cell = floor(uv * vec2(density, density * 2.0));
	vec2 frac_uv = fract(uv * vec2(density, density * 2.0));

	// 每个格子有独立的雨滴（用格子坐标 hash）
	float id = hash21(cell);
	// 让雨滴在格子内垂直延伸成一条丝
	float y_start = hash21(cell + vec2(7.0, 3.0));

	// 雨丝：只有 frac_uv.y 落在 [y_start, y_start + streak_len] 才算雨滴
	float in_band = step(y_start, frac_uv.y) * step(frac_uv.y, y_start + streak_len);

	// 雨丝内沿 x 方向有轻微的散开（模拟飘落方向）
	float x_grad = 1.0 - abs(frac_uv.x - (0.5 + wind * 0.4));

	// 雨的闪烁：个别雨滴更亮
	float sparkle = step(0.7, hash21(cell + vec2(11.0, 5.0)));

	float alpha = in_band * x_grad * (0.4 + 0.6 * sparkle);

	COLOR = vec4(rain_color.rgb, alpha * intensity * brightness);
}
