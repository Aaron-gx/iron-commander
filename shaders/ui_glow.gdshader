// 标题辉光呼吸（2D CanvasItem）
// 用途：主菜单大标题的柔和辉光 + 呼吸脉动。叠加在原文字之上。
// 渲染器：gl_compatibility（CanvasItem）
// 性能：每片元 0 次外部纹理采样。配合原文字的 alpha 边缘产生辉光。
shader_type canvas_item;

// 辉光强度
uniform float glow_strength : hint_range(0.0, 4.0) = 1.8;
// 呼吸速度
uniform float breathe_speed : hint_range(0.0, 6.0) = 1.2;
// 呼吸幅度（0~1）
uniform float breathe_amount : hint_range(0.0, 1.0) = 0.35;
// 辉光颜色
uniform vec4 glow_color : source_color = vec4(0.40, 0.85, 1.0, 1.0);

void fragment() {
	// 取原文字（含 alpha 边缘）
	vec4 tex = texture(TEXTURE, UV);

	// 呼吸脉动
	float breathe = 1.0 + breathe_amount * sin(TIME * breathe_speed);

	// 辉光：基于文字 alpha 的模糊近似——用 alpha 的 soft 幂次做扩散
	// 这里用 TEXTURE_PIXEL_SIZE 做 4 邻域采样合成辉光，成本可控
	vec2 px = TEXTURE_PIXEL_SIZE;
	float glow = 0.0;
	glow += texture(TEXTURE, UV + vec2(px.x * 3.0, 0.0)).a;
	glow += texture(TEXTURE, UV - vec2(px.x * 3.0, 0.0)).a;
	glow += texture(TEXTURE, UV + vec2(0.0, px.y * 3.0)).a;
	glow += texture(TEXTURE, UV - vec2(0.0, px.y * 3.0)).a;
	glow *= 0.25;
	glow = pow(glow, 2.0) * glow_strength * breathe;

	// 本体保持原色，叠加辉光
	vec3 col = tex.rgb + glow_color.rgb * glow * (1.0 - tex.a * 0.5);
	float alpha = max(tex.a, glow * 0.5);

	COLOR = vec4(col, alpha);
}
