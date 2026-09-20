shader_type spatial;
// 水面按不透明处理：泡沫用亮度而不是透明度表达，避免半透明排序在桥墩处穿帮。
// cull_disabled 是因为玩家可以把相机压到贴近河面，从水下或背面看到条带。
render_mode cull_disabled;

uniform vec4 deep_color : source_color = vec4(0.020, 0.062, 0.072, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.085, 0.175, 0.155, 1.0);
uniform vec4 bed_color : source_color = vec4(0.155, 0.142, 0.102, 1.0);
uniform vec4 foam_color : source_color = vec4(0.80, 0.87, 0.90, 1.0);
uniform vec3 sky_zenith : source_color = vec3(0.235, 0.325, 0.412);
uniform vec3 sky_horizon : source_color = vec3(0.545, 0.612, 0.647);
uniform vec3 sun_color : source_color = vec3(1.0, 0.949, 0.863);
uniform vec3 sun_direction = vec3(0.35, -0.74, -0.57);
// 7 座桥：x = 桥中心 x，y = 桥中心 z，z = 桥面半进深（0 表示该槽位未使用）
uniform vec3 bridges[7];
uniform float flow_speed : hint_range(0.0, 4.0) = 1.0;
uniform float wave_amplitude : hint_range(0.0, 2.0) = 0.55;
uniform float chop : hint_range(0.0, 3.0) = 1.0;
uniform float foam_amount : hint_range(0.0, 3.0) = 1.0;
uniform float glitter : hint_range(0.0, 3.0) = 1.0;
uniform float roughness_base : hint_range(0.01, 0.5) = 0.05;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
// 顶点色: R = 横向参数 [-1,1], G = 归一化水深, B = 流速系数, A = 1 表示沿世界 Z 流动
varying vec3 world_pos;
varying mat3 world_to_view;
varying vec3 camera_world;
varying float lateral;
varying float water_depth;
varying float flow_rate;
varying float flow_axis;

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

vec2 flow_dir() {
	// 主河自北向南流；两条支流朝主河汇流，所以按所在的一侧决定 x 方向
	if (flow_axis > 0.5) {
		return vec2(0.0, 1.0);
	}
	return vec2(-sign(world_pos.x), 0.0);
}

vec2 scrolled(vec2 at, float layer) {
	// 无滑移边界：河心快、贴岸慢，这是"看得出在流动"最主要的线索
	float edge = 1.0 - abs(lateral);
	float speed = flow_speed * flow_rate * (0.30 + 0.70 * edge);
	return at + flow_dir() * TIME * speed * (11.0 + layer * 6.0);
}

float surface_shape(vec2 q) {
	return value_noise(q * 0.0104) * 0.62 + value_noise(q * 0.0225 + vec2(4.3, 1.7)) * 0.38
			+ value_noise(q * 0.0520 + vec2(9.1, 2.3)) * 0.17
			// 高频小波纹：只提供法线纹理，幅度很小，是让镜面碎裂成水面的那一层
			+ value_noise(q * 0.2400 + vec2(2.7, 8.1)) * 0.05;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// 兼容管线里没有 CAMERA_MATRIX / VIEW_MATRIX，只有 MODELVIEW_MATRIX 可在顶点阶段取到。
	// 水面节点直接挂在场景根下（模型矩阵为单位阵），所以 MODELVIEW 就是视图矩阵，
	// 相机世界坐标可由其平移列反解。
	mat4 view = MODELVIEW_MATRIX;
	world_to_view = mat3(view[0].xyz, view[1].xyz, view[2].xyz);
	camera_world = vec3(0.0) - transpose(world_to_view) * view[3].xyz;
	lateral = COLOR.r;
	water_depth = COLOR.g;
	flow_rate = COLOR.b;
	flow_axis = COLOR.a;
	// 起伏在河心最强、贴岸收敛到 0，否则水面会"浮"过岸坡
	float edge = 1.0 - abs(lateral);
	vec2 q = scrolled(world_pos.xz, 0.0);
	VERTEX.y += wave_amplitude * edge * edge * (surface_shape(q) * 1.7 - 0.95);
}

vec3 sky_tint(vec3 dir) {
	vec3 d = normalize(dir);
	vec3 base = mix(sky_horizon, sky_zenith, pow(clamp(d.y, 0.0, 1.0), 0.55));
	float halo = pow(max(dot(d, normalize(-sun_direction)), 0.0), 40.0);
	return base + sun_color * halo * 0.85;
}

// 桥墩下游的泡沫尾迹：桥墩间距 110 m，用周期函数代替逐墩循环
float pier_wake(vec3 bridge) {
	float along = world_pos.z - bridge.y;
	if (along < -16.0 || along > 430.0) {
		return 0.0;
	}
	float pier_axis = abs(mod(world_pos.x - bridge.x + 55.0, 110.0) - 55.0);
	float width = 13.0 + max(along, 0.0) * 0.11;
	float trail = 1.0 - smoothstep(width * 0.3, width, pier_axis);
	return trail * smoothstep(-14.0, 46.0, along) * (1.0 - smoothstep(150.0, 430.0, along));
}

void fragment() {
	vec2 q = scrolled(world_pos.xz, 0.0);
	// 有限差分取法线：兼容管线里比 dFdx 稳定，且与顶点起伏共用同一套波形。
	float e = 2.4;
	float dhx = surface_shape(q + vec2(e, 0.0)) - surface_shape(q - vec2(e, 0.0));
	float dhz = surface_shape(q + vec2(0.0, e)) - surface_shape(q - vec2(0.0, e));
	float edge = 1.0 - abs(lateral);
	// 差分得到的是高差而不是坡度，必须除以采样间距，否则法线会倾到五六十度，
	// 水面看起来像揉皱的锡纸而不是河。
	vec2 slope = vec2(dhx, dhz) / (2.0 * e);
	// 雨点把水面打毛，方向性坡度信息变钝、细波变密
	float steepness = 6.5 * chop * edge * (1.0 - 0.45 * rain);
	vec3 n = normalize(vec3(-slope.x * steepness, 1.0, -slope.y * steepness));

	vec3 view = normalize(camera_world - world_pos);
	float facing = max(dot(n, view), 0.0);
	float fresnel = clamp(0.055 + 0.945 * pow(1.0 - facing, 5.0), 0.0, 1.0);

	vec3 body = mix(shallow_color.rgb, deep_color.rgb, clamp(water_depth + (value_noise(q * 0.021) - 0.5) * 0.34, 0.0, 1.0));
	body = mix(body, bed_color.rgb, (1.0 - water_depth) * 0.26);
	// 平静河面大半反射的是整片天空，不只是镜面那一条
	vec3 diffuse_sky = sky_tint(vec3(n.x * 0.6, 1.0, n.z * 0.6));
	vec3 mirror = sky_tint(reflect(-view, n));
	vec3 color = mix(body, diffuse_sky, 0.30 + 0.2 * rain);
	color = mix(color, mirror, fresnel * (0.62 + 0.3 * rain));

	vec3 sun = normalize(-sun_direction);
	vec3 half_vec = normalize(view + sun);
	float sparkle = value_noise(q * 0.36 + vec2(TIME * 1.7, TIME * 0.6));
	float glint = pow(max(dot(n, half_vec), 0.0), 190.0)
			* smoothstep(0.32, 0.88, sparkle) * glitter * edge;
	color += sun_color * glint * 2.1;

	// 岸边泡沫带：只在最贴岸的一窄条翻白，并且被噪声打成断续的一串，
	// 连续均匀的白边看起来像贴图边缘而不是水。
	float bank = smoothstep(0.86, 1.0, abs(lateral));
	float churn = value_noise(q * 0.145 + vec2(1.7, 6.4));
	float foam = bank * smoothstep(0.34, 0.72, churn) * (0.85 + 0.3 * sin(TIME * 1.6 + q.y * 0.03));
	float wake = 0.0;
	for (int i = 0; i < 7; i++) {
		if (bridges[i].z > 0.0) {
			wake += pier_wake(bridges[i]);
		}
	}
	if (flow_rate > 1.2) {
		// 支流落差大，整条都带碎白浪
		foam = max(foam, (flow_rate - 1.2) * 0.6 * (0.4 + 0.6 * churn));
	}
	foam = clamp(foam + wake * 0.9, 0.0, 1.0) * foam_amount * (1.0 - 0.45 * rain);
	color = mix(color, foam_color.rgb, clamp(foam, 0.0, 1.0));

	ALBEDO = color;
	// 引擎的镜面高光叠加在程序化天空反射之上，所以把 SPECULAR 压低，
	// 让太阳耀斑由上面的 glint 主导，避免同一片水面出现两个高光。
	NORMAL = normalize(world_to_view * n);
	ROUGHNESS = clamp(roughness_base + (1.0 - water_depth) * 0.07 + foam * 0.5 + rain * 0.2, 0.02, 0.85);
	METALLIC = 0.0;
	SPECULAR = 0.32;
}
