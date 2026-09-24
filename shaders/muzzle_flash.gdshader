// 炮口火焰（程序化十字星芒 + 抖动脉冲）
// 用途：坦克主炮、迫击炮开火瞬间的枪口焰。比手绘 circle 更有"炸裂感"。
// 渲染器：gl_compatibility
// 性能：每片元 0 次纹理采样。挂在枪口处的 billboard 平面上，生命周期 0.05~0.15s。
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, skip_vertex_transform;

// 生命进度 0→1（快速衰减，通常由 GDScript 控制）
uniform float life : hint_range(0.0, 1.0) = 1.0;
// 火焰主色
uniform vec4 flame_color : source_color = vec4(1.0, 0.78, 0.30, 1.0);
// 白热核心
uniform vec4 white_core : source_color = vec4(1.0, 0.97, 0.85, 1.0);
// 星芒长度（沿主轴拉伸，炮口焰通常是沿炮管方向的长条）
uniform float streak : hint_range(0.5, 6.0) = 2.6;
// 火焰抖动幅度
uniform float flicker : hint_range(0.0, 2.0) = 1.0;
// 亮度
uniform float energy : hint_range(0.0, 8.0) = 3.2;

varying vec2 local_uv;
varying float seed;

void vertex() {
	local_uv = UV * 2.0 - 1.0;
	// 用顶点世界坐标做种子，让不同炮口焰抖动不同步
	seed = fract(dot(MODEL_MATRIX[3].xyz, vec3(12.9898, 78.233, 37.719)));
}

void fragment() {
	vec2 p = local_uv;
	// 主轴沿 y 拉伸，做出"喷出"的长条形
	p.y /= streak;

	float d = length(p);

	// 时间抖动：核心明暗闪烁 + 边缘锯齿抖动
	float t = TIME * 28.0;
	float flick = 0.75 + 0.25 * sin(t + seed * 6.2831);
	flick += flicker * (sin(t * 2.3 + seed) * 0.18);

	// 中心白热核（小、亮、硬）
	float core = smoothstep(0.22, 0.0, d);

	// 主体火焰（soft falloff）
	float body = pow(1.0 - clamp(d, 0.0, 1.0), 2.2);

	// 星芒：沿 x 轴与 y 轴各拉一细条，形成"十字闪"
	float cross_x = smoothstep(0.30, 0.0, abs(p.x)) * smoothstep(0.9, 0.25, abs(p.y));
	float cross_y = smoothstep(0.30, 0.0, abs(p.y)) * smoothstep(0.9, 0.25, abs(p.x));

	// 合成 alpha：核心 + 主体 + 十字
	float alpha = max(core, body * 0.85) * flick + (cross_x + cross_y) * 0.5 * flick;

	// 颜色：核心白热 → 边缘橙
	vec3 col = mix(flame_color.rgb, white_core.rgb, core);

	// 生命末期整体快速熄灭，并带"噗"的缩收
	float fade = smoothstep(1.0, 0.35, life);
	alpha *= fade;

	EMISSION = col * alpha * energy;
	ALBEDO = col;
	ALPHA = alpha;
}
