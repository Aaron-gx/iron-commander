shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// 四个采样器全部改成各向异性线性 mipmap 采样。
// 地形在玩家平视远方时是典型的掠射角：一个屏幕像素覆盖的纹理足迹是长条，
// 普通三线性采样会为了消除闪烁一路取样到最粗的 mip，地面因此糊成一片。
// 各向异性过滤按足迹方向多取几次，是「地面不清晰」的头号修复项，代价极低。
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// 近景细节层。用同一张草贴图在高频尺度上再采一次，补偿 1K 源贴图在近景的清晰度。
// 只在相机附近淡入：远处那点细节本来就会被 mip 抹掉，白花一次采样。
// 需要时把 detail_strength 置 0 即可一键关闭，不影响其它效果。
uniform float detail_strength : hint_range(0.0, 1.0) = 0.35;
uniform float detail_near : hint_range(200.0, 4000.0) = 1200.0;

varying vec3 world_pos;
varying vec3 world_normal;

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

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	float slope = 1.0 - clamp(dot(normalize(world_normal), vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	// 高频振幅下调（0.10→0.06、0.16→0.10）：原值在 1080P 上是细密的噪点层，
	// 镜头移动时会整片闪烁，是长时间观看眼睛不适的来源之一。
	float detail = value_noise(world_pos.xz * 0.028) * 0.06 + value_noise(world_pos.xz * 0.007) * 0.10;
	float slope_mix = smoothstep(0.16, 0.42, slope);
	float rock_mix = smoothstep(0.38, 0.72, slope);

	vec3 grass = texture(grass_tex, world_pos.xz * 0.018).rgb * vec3(0.57, 0.65, 0.48) + detail * 0.12;
	vec3 earth = vec3(0.28, 0.24, 0.17) + detail * 0.55;
	vec3 weights = pow(abs(normalize(world_normal)), vec3(4.0));
	weights /= max(weights.x + weights.y + weights.z, 0.001);
	vec3 rock = (texture(rock_tex, world_pos.zy * 0.025).rgb * weights.x + texture(rock_tex, world_pos.xz * 0.025).rgb * weights.y + texture(rock_tex, world_pos.xy * 0.025).rgb * weights.z) * 0.65;
	vec3 snow = vec3(0.76, 0.80, 0.82);
	vec3 albedo = mix(grass, earth, slope_mix);
	albedo = mix(albedo, rock, rock_mix);
	albedo = mix(albedo, snow, smoothstep(510.0, 780.0, world_pos.y) * (1.0 - smoothstep(0.3, 0.7, slope)));

	// 近景细节层：按「相对自身亮度」做微调制（均值保持 1.0），不会把地面整体提亮发灰。
	// 岩石/坡面不叠，否则斜坡上会长出规律噪点。
	float near_fade = 1.0 - smoothstep(detail_near, detail_near * 2.0, distance(CAMERA_POSITION_WORLD, world_pos));
	vec3 fine = texture(grass_tex, world_pos.xz * 0.085).rgb;
	albedo *= mix(vec3(1.0), vec3(0.70) + fine * 0.60, detail_strength * near_fade * (1.0 - rock_mix));

	ALBEDO = albedo;
	NORMAL_MAP=mix(texture(grass_normal,world_pos.xz*0.018).rgb,texture(rock_normal,world_pos.xz*0.025).rgb,smoothstep(0.2,0.6,slope));
	NORMAL_MAP_DEPTH=0.55;
	ROUGHNESS = 0.92;
	// 镜面从 0.18 降到 0.10：地面上的细碎高光斑点在镜头移动时会形成闪斑，
	// 属于典型的视觉疲劳源，而地形并不需要多少镜面反射。
	SPECULAR = 0.10;
}
