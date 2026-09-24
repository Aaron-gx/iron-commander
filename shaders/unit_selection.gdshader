// 单位标记与受击反馈（2D CanvasItem 覆盖层）
// 用途：挂在单位精灵之上的一个与单位同大小的覆盖精灵，
//       用 uniform 驱动"选中脉冲环 + 受伤红闪 + 受击闪光 + 阵营色底"。
// 渲染器：gl_compatibility（CanvasItem）
// 性能：每片元 0 次外部纹理采样。叠加在单位贴图上，只做边缘/闪光，不重绘主体。
shader_type canvas_item;

// —— 选中标记 ——
// 是否选中（由 GDScript 每帧设置）
uniform bool selected = false;
// 选中环颜色（玩家蓝/敌军红）
uniform vec4 select_color : source_color = vec4(0.22, 0.85, 1.0, 1.0);
// 选中环粗细
uniform float ring_width : hint_range(0.01, 0.25) = 0.09;
// 选中环脉冲速度
uniform float pulse_speed : hint_range(0.0, 8.0) = 3.0;

// —— 受击/受伤反馈 ——
// 受击闪光强度 0~1（受击瞬间拉到 1，快速衰减）
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
// 残血红闪（hp_ratio 越低越红）
uniform float hurt_level : hint_range(0.0, 1.0) = 0.0;
// 受伤闪烁频率（受伤时贴图明暗交替）
uniform float hurt_flicker_speed : hint_range(0.0, 30.0) = 14.0;

// —— 阵营色底（可选，半透明地面标圈）——
uniform vec3 team_tint : source_color = vec3(0.34, 0.53, 0.76);
uniform float team_tint_alpha : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV;
	// 居中，距离场
	vec2 p = uv - vec2(0.5, 0.5);
	float d = length(p);

	// 1) 选中脉冲环：在单位外缘画一圈，随时间呼吸缩放
	float ring_pulse = 0.85 + 0.15 * sin(TIME * pulse_speed);
	float ring_r = 0.50 * ring_pulse;
	float ring = smoothstep(ring_r - ring_width, ring_r, d)
			   - smoothstep(ring_r, ring_r + ring_width, d);

	// 2) 受击闪光：整体提亮到白色/橙色
	float flash = step(0.01, hit_flash) * hit_flash;

	// 3) 受伤红闪：残血时边缘泛红 + 明暗闪烁
	float hurt_osc = 0.5 + 0.5 * sin(TIME * hurt_flicker_speed);
	float hurt_ring = smoothstep(0.30, 0.50, d) * hurt_level * hurt_osc;

	// 合成叠加色
	vec3 additive = vec3(0.0);
	float alpha = 0.0;

	if (selected) {
		additive += select_color.rgb;
		alpha += ring * select_color.a;
	}
	// 受击闪光偏白黄
	additive += vec3(1.0, 0.9, 0.6) * flash;
	// 受伤红闪边缘
	additive += vec3(0.95, 0.15, 0.10) * hurt_ring;
	alpha += flash * 0.9 + hurt_ring;

	// 阵营色底（地面椭圆标圈，很淡）
	if (team_tint_alpha > 0.0) {
		float ground = smoothstep(0.50, 0.42, d);
		additive += team_tint * ground * team_tint_alpha;
		alpha += ground * team_tint_alpha;
	}

	COLOR = vec4(additive, clamp(alpha, 0.0, 1.0));
}
