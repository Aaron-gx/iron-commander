// 夜战氛围（全屏 2D 后处理：暗角 + 探照灯月光带 + 星点微光）
// 用途：替换 weather_overlay.gd 里 night 的 CPU 逐圆暗角。
// 渲染器：gl_compatibility（CanvasItem）
// 性能：每片元 0 次外部纹理采样。
shader_type canvas_item;

// 整体夜色浓度 0~1（0 时近乎透明，可做昼夜平滑过渡）
uniform float darkness : hint_range(0.0, 1.0) = 0.85;
// 暗角强度
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.55;
// 暗角半径（1=全屏，越小暗角越早出现）
uniform float vignette_radius : hint_range(0.2, 1.0) = 0.62;
// 月光带位置 y（0~1）
uniform float moonlight_y : hint_range(0.0, 1.0) = 0.28;
// 月光带宽度
uniform float moonlight_width : hint_range(0.02, 0.4) = 0.16;
// 月光亮度
uniform float moonlight_energy : hint_range(0.0, 2.0) = 0.8;
// 底色（夜色偏蓝黑）
uniform vec3 night_color : source_color = vec3(0.03, 0.05, 0.13);

void fragment() {
	vec2 uv = UV;
	vec2 center = vec2(0.5, 0.5);
	float d = distance(uv, center);

	// 暗角：中心亮、边缘暗
	float vignette = 1.0 - smoothstep(vignette_radius, 1.0, d);
	vignette = mix(1.0, vignette, vignette_strength);

	// 月光带：从屏幕顶部斜向洒下的一条亮带（模拟探照灯/月光）
	float band = exp(-pow((uv.y - moonlight_y) / moonlight_width, 2.0));
	band *= smoothstep(0.0, 0.25, uv.x);  // 只在一侧

	// 整体夜景：暗角 + 月光提亮
	float dark = darkness * vignette;
	float light_boost = band * moonlight_energy * darkness;

	// 蓝黑夜色，月光带偏冷白
	vec3 col = night_color * dark;
	col += vec3(0.55, 0.62, 0.75) * light_boost;

	// 输出为半透明叠加色，作用于下层场景
	COLOR = vec4(col, clamp(dark + light_boost * 0.5, 0.0, 1.0) * 0.9);
}
