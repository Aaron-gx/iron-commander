shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
varying float frame_index;
void vertex() {
 vec3 origin=MODEL_MATRIX[3].xyz;
 vec3 toward=normalize(CAMERA_POSITION_WORLD-origin);
 vec3 forward=normalize(MODEL_MATRIX[0].xyz);
 vec3 side=normalize(MODEL_MATRIX[2].xyz);
 float angle=atan(dot(toward,side),dot(toward,forward));
 frame_index=mod(floor(angle/6.28318530718*8.0+0.5)+8.0,8.0);
 vec3 right=normalize(vec3(INV_VIEW_MATRIX[0].x,0.0,INV_VIEW_MATRIX[0].z));
 vec3 point=origin+right*VERTEX.x+vec3(0.0,VERTEX.y+9.0,0.0);
 VERTEX=(VIEW_MATRIX*vec4(point,1.0)).xyz;
}
void fragment() {
 vec4 color=texture(atlas,vec2((UV.x+frame_index)/8.0,UV.y));
 ALBEDO=color.rgb;
 ALPHA=color.a;
 ALPHA_SCISSOR_THRESHOLD=0.45;
}
