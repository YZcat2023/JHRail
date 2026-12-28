shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://src/weather/rain_beads.gdshaderinc"

uniform float flow = 0.;
uniform float clock_s = 0.;
uniform vec2 near_range = vec2(12.,20.);
uniform vec2 runoff_y_bounds = vec2(-2.,2.);
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
varying vec3 local_m;
varying vec3 face;
varying float span;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	local_m = VERTEX*size;
	face = NORMAL;
	span = (runoff_y_bounds.y-runoff_y_bounds.x)*size.y;
}

void fragment() {
	vec2 p = abs(face.x)>abs(face.z) ? local_m.zy : local_m.xy;
	vec2 sx = dFdx(p), sy = dFdy(p);
	float pixel = max(length(sx),length(sy));
	float up = (mat3(INV_VIEW_MATRIX)*NORMAL).y;
	float dist = length(VERTEX);
	// 只在投影能支持毫米水痕的连续侧面上绘制；投影退化时不能把一条线摊成面。
	float area = abs(sx.x*sy.y-sx.y*sy.x);
	float world_area = length(cross(dFdx(VERTEX),dFdy(VERTEX)));
	if (flow<=.001 || span<.12 || up<-.25 || up>.91 || dist>=near_range.y || pixel>.009
			|| area < .77*world_area || area < .16*pixel*pixel || fwidth(face).x+fwidth(face).z>.22) discard;
	vec4 run = flow_layer(p,clock_s,flow,pixel);
	float mask = max(run.x,.38*run.w)*sqrt(flow)*(1.-smoothstep(near_range.x,near_range.y,dist));
	if (mask<.01) discard;
	vec2 bend = vec2(dot(sx,run.yz),-dot(sy,run.yz))*run.x/max(.00001,pixel);
	NORMAL=normalize(NORMAL+vec3(bend,0.));
	vec3 bg=textureLod(screen_tex,SCREEN_UV+bend*vec2(-.007,.012),0.).rgb;
	ALBEDO=vec3(0.);
	EMISSION=bg*(1.-.22*run.w);
	ROUGHNESS=mix(.23,.09,run.x);
	SPECULAR=.5;
	ALPHA=mask*.63;
}
