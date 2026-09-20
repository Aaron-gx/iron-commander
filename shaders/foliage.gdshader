shader_type spatial;
render_mode cull_disabled;
uniform sampler2D diffuse_map : source_color, filter_linear_mipmap;
uniform sampler2D alpha_map : filter_linear_mipmap;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap;
void fragment() {
 ALBEDO=texture(diffuse_map,UV).rgb;
 ALPHA=texture(alpha_map,UV).r;
 ALPHA_SCISSOR_THRESHOLD=0.42;
 NORMAL_MAP=texture(normal_map,UV).rgb;
 ROUGHNESS=0.95;
 SPECULAR=0.05;
 BACKLIGHT=ALBEDO*0.18;
}
