// 弹道曳光（unshaded 发光拖尾）
// 用途：直射武器弹道（机枪/反坦克/坦克炮）的可见拖尾，替代纯 Line2D。
// 渲染器：gl_compatibility
// 性能：每片元 0 次纹理采样。挂在沿弹道拉长的胶囊/圆柱体上。
// 用法：一个细长 box 或 cylinder，局部 y 轴沿飞行方向，UV.y 映射到长度方向。
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// 曳光颜色（按阵营区分：友军亮黄，敌军橙红）
uniform vec4 tracer_color : source_color = vec4(1.0, 0.85, 0.35, 1.0);
// 头端亮度（弹头更亮）
uniform float head_bright : hint_range(1.0, 6.0) = 2.5;
// 尾端淡出长度（UV.y 上 0=头，1=尾）
uniform float tail_fade : hint_range(0.0, 1.0) = 0.7;
// 整体能量
uniform float energy : hint_range(0.0, 8.0) = 2.2;

void fragment() {
	// UV.y = 0 是头部，1 是尾部
	float along = UV.y;

	// 头端更亮、更细，尾部渐隐
	float head = pow(1.0 - along, 2.0);
	float brightness = mix(head * head_bright, 0.0, smoothstep(1.0 - tail_fade, 1.0, along));

	// 轻微的径向衰减让曳光看起来是圆柱而非平板
	float radial = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 3.0);

	vec3 col = tracer_color.rgb;
	float alpha = clamp(brightness * radial, 0.0, 1.0);

	EMISSION = col * alpha * energy;
	ALBEDO = col;
	ALPHA = alpha;
}
