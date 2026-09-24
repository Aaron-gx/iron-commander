// 爆炸冲击波环形贴片（程序化，无贴图）
// 用途：3D 大战场爆炸的"打击感"骨架——一个 billboard 环形波纹，比粒子烟火便宜得多。
// 渲染器：gl_compatibility（无需 SCREEN_TEXTURE / 无计算着色器）
// 性能：每片元 0 次纹理采样，纯数学。挂在 billboard 平面上，用 uniform 驱动扩散。
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, skip_vertex_transform;

// —— 艺术家可调参数 ——
// 扩散进度 0→1，通常由 GDScript 每帧推进
uniform float progress : hint_range(0.0, 1.0) = 0.0;
// 环当前世界半径（贴片缩放比例）
uniform float radius : hint_range(0.0, 300.0) = 40.0;
// 环主色（偏橙黄的爆炸光）
uniform vec4 core_color : source_color = vec4(1.0, 0.62, 0.20, 1.0);
// 边缘冷色（冲击波淡蓝）
uniform vec4 edge_color : source_color = vec4(0.75, 0.88, 1.0, 1.0);
// 环的粗细比例（0.02~0.4）
uniform float thickness : hint_range(0.02, 0.4) = 0.12;
// 边缘光晕柔和度
uniform float softness : hint_range(0.0, 0.5) = 0.12;
// 整体亮度（HDR 增益）
uniform float energy : hint_range(0.0, 8.0) = 3.0;
// 旋转速度（让环看起来在"滚"）
uniform float swirl_speed : hint_range(-8.0, 8.0) = 3.0;

varying vec2 local_uv;

void vertex() {
	// 用顶点本身的位置做归一化：QuadMesh 尺寸=2，UV 从 0..1
	// 把 UV 居中到 -1..1
	local_uv = UV * 2.0 - 1.0;
}

void fragment() {
	vec2 p = local_uv;
	float dist = length(p);

	// 用光滑阶跃在圆环半径处取一条带
	float ring_center = 1.0 - progress * 0.35;   // 环从外向内收拢（冲击感）
	float band = smoothstep(ring_center - thickness, ring_center, dist)
			   - smoothstep(ring_center, ring_center + thickness, dist);

	// 波形凹凸：沿圆周做正弦扰动，让环不是完美圆而是"滚动的冲击波"
	float angle = atan(p.y, p.x);
	float wave = sin(angle * 12.0 + progress * swirl_speed * 8.0) * 0.5 + 0.5;
	// 只有扰动最大处才出现"碎波"，形成撕裂感
	float fragmentation = smoothstep(0.35, 0.9, wave);
	band *= 0.35 + 0.65 * fragmentation;

	// 从外到内的热浪光晕（把整个圆盘铺一层微弱辉光，模拟空气受热）
	float halo = smoothstep(ring_center + thickness * 2.0, 0.0, dist) * 0.18;

	// 颜色：内圈偏白热（core），外缘偏冷（edge）
	vec3 col = mix(core_color.rgb, edge_color.rgb, clamp(dist, 0.0, 1.0));

	float alpha = band + halo;
	alpha = clamp(alpha, 0.0, 1.0);

	ALBEDO = col;
	EMISSION = col * alpha * energy;          // 加法混合 + 发光
	ALPHA = alpha;
}
