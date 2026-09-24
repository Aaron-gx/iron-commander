// 热浪空气抖动（顶点噪声版，非屏幕扭曲）
// 用途：炮口/爆炸上方"空气受热扭曲"的视觉。Compatibility 管线无法做 SCREEN_TEXTURE
//       屏幕扭曲，但用顶点位移 + 程序化抖动可达到近似的"抖动感"。
// 渲染器：gl_compatibility（Spatial，顶点阶段纯数学，fragment 0 次纹理采样）
// 用法：给一个半透明 quad / 粒子 mesh 挂上，配合 additive 混合。顶点越多抖动越细腻。
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// 热浪强度（顶点位移幅度）
uniform float distortion : hint_range(0.0, 0.6) = 0.18;
// 抖动频率
uniform float frequency : hint_range(1.0, 40.0) = 18.0;
// 上升速度
uniform float rise_speed : hint_range(0.0, 4.0) = 1.2;
// 热浪颜色（偏暖橙，极淡）
uniform vec4 haze_color : source_color = vec4(1.0, 0.72, 0.45, 1.0);
// 亮度
uniform float energy : hint_range(0.0, 4.0) = 0.6;

void vertex() {
	// 用世界坐标做噪声输入，让热浪在空间中稳定（不受对象旋转影响）
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// 多层正弦叠加：x/z 方向抖动 + y 上升
	float t = TIME * rise_speed;
	float wobble_x = sin(world.x * frequency * 0.01 + t * 5.0)
				   + sin(world.z * frequency * 0.008 - t * 3.0);
	float wobble_y = sin(world.x * frequency * 0.012 + world.z * frequency * 0.006 + t * 4.0);

	// 顶点位移（主要横向抖动 + 轻微纵向）
	VERTEX.x += wobble_x * distortion * 2.0;
	VERTEX.z += wobble_y * distortion * 1.5;
}

void fragment() {
	// 沿高度方向渐隐（下密上疏），模拟热浪集中在低空
	float fade = 1.0 - UV.y;
	EMISSION = haze_color.rgb * energy * fade * 0.5;
	ALBEDO = haze_color.rgb;
	ALPHA = fade * 0.4;
}
