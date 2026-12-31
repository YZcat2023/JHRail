extends CompositorEffect
## Architecture inspired by https://github.com/ARez2/compositor-effect-lens-effects
## Original optics; sample the resolved sun once before modifying HDR color.
var _rng := RandomNumberGenerator.new()
var _style := -1
var _sun := Vector4.ZERO
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _visibility: RID

func _init() -> void:
	_rng.randomize()
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_prepare)

func update_sun(direction: Vector3, gray: float, precipitation: float) -> void:
	var gain := smoothstep(0.0, 0.09, direction.y) * (1.0 - smoothstep(0.15, 0.45, gray))
	if precipitation > 0.0 or gain <= 0.0:
		_sun = Vector4.ZERO
		return
	if _sun.w == 0.0:
		_style = _rng.randi_range(0, 4)
	_sun = Vector4(direction.x, direction.y, direction.z, gain)

func _prepare() -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		return
	var source := RDShaderSource.new()
	source.source_compute = COMPUTE
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	_sampler = _rd.sampler_create(RDSamplerState.new())
	_visibility = _rd.storage_buffer_create(16)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		for rid in [_shader, _sampler, _visibility]:
			if rid.is_valid():
				_rd.free_rid(rid)

func _render_callback(_type: int, data: RenderData) -> void:
	var sun := _sun
	if sun.w <= 0 or not _pipeline.is_valid():
		return
	var scene := data.get_render_scene_data()
	var dir := scene.get_cam_transform().basis.inverse() * Vector3(sun.x, sun.y, sun.z)
	if dir.z >= -0.001:
		return
	var clip := scene.get_cam_projection() * Vector4(dir.x, dir.y, dir.z, 0)
	if clip.w <= 0:
		return
	var uv := Vector2(clip.x, clip.y) * (0.5 / clip.w) + Vector2.ONE * 0.5
	var edge := maxf(absf(uv.x - 0.5), absf(uv.y - 0.5))
	if edge >= 0.5:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	for view in buffers.get_view_count():
		var color := RDUniform.new()
		color.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		color.add_id(buffers.get_color_layer(view))
		var depth := RDUniform.new()
		depth.binding = 1
		depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		depth.add_id(_sampler)
		depth.add_id(buffers.get_depth_layer(view))
		var vis := RDUniform.new()
		vis.binding = 2
		vis.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		vis.add_id(_visibility)
		var bindings := UniformSetCacheRD.get_cache(_shader, 0, [color, depth, vis])
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline)
		_rd.compute_list_bind_uniform_set(list, bindings, 0)
		var gain := sun.w * (1.0 - smoothstep(0.46, 0.5, edge))
		for stage in 2:
			var params := PackedFloat32Array([uv.x, uv.y, gain, _style, stage, 0, 0, 0])
			_rd.compute_list_set_push_constant(list, params.to_byte_array(), 32)
			if stage == 0:
				_rd.compute_list_dispatch(list, 1, 1, 1)
				_rd.compute_list_add_barrier(list)
			else:
				_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_rd.compute_list_end()

const COMPUTE := """
#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(set=0,binding=0,rgba16f) uniform image2D hdr;
layout(set=0,binding=1) uniform sampler2D depth_map;
layout(set=0,binding=2,std430) buffer Visibility { float visibility; };
layout(push_constant,std430) uniform Params { vec2 sun; float gain; float style; vec4 stage; };

float spot(vec2 p,float r){
	return 1.-smoothstep(.48*r,r,length(p));
}
float ring(vec2 p,float r,float w){
	return 1.-smoothstep(0.,w,abs(length(p)-r));
}
void main(){
	ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
	ivec2 size=imageSize(hdr);
	if(stage.x==0.){
		if(any(notEqual(pixel,ivec2(0)))) return;
		float sum=0.;
		for(int i=0;i<21;i++){
			float a=float(i)*2.4;
			vec2 offset=vec2(cos(a),sin(a))*sqrt(float(i)/20.)*.004;
			ivec2 q=clamp(ivec2(sun*vec2(size)+offset*float(size.y)),ivec2(0),size-1);
			if(texelFetch(depth_map,q,0).r==0.){
				float l=dot(imageLoad(hdr,q).rgb,vec3(.213,.715,.072));
				sum+=smoothstep(.65,2.5,l);
			}
		}
		visibility=sum/21.;
		return;
	}
	if(visibility<=0. || any(greaterThanEqual(pixel,size))) return;
	vec2 p=(vec2(pixel)+.5-.5*vec2(size))/float(size.y);
	vec2 s=(sun-.5)*vec2(size)/float(size.y);
	vec2 d=p-s;
	float r=length(d);
	vec3 warm=vec3(1.,.74,.43), mint=vec3(.32,1.,.68);
	vec3 f=vec3(1.,.91,.81)*(.42*exp(-13.*r)+1.6*exp(-85.*r));
	int mode=int(style);
	if(mode==0){
		float a=atan(d.y,d.x+1e-7);
		float rays=pow(abs(cos(7.*a)),24.);
		f*=.55;
		f+=warm*.85*rays*exp(-43.*r);
		// Broad overlapping bands, fading out before the arc closes.
		vec3 halo=vec3(ring(d,.359,.024),ring(d,.355,.024),ring(d,.351,.024));
		f+=halo*.004*smoothstep(.06,.34,d.y-.32*d.x);
	}else if(mode==1){
		// Soft magenta veil and muted amber discs.
		f+=vec3(.27,.18,.26)*exp(-4.*r);
		f+=warm*(.13*spot(p-.43*s,.022)+.035*spot(p+.57*s,.075)+.026*spot(p+.81*s,.05));
	}else if(mode==2){
		f+=warm*.24*exp(-2.8*r);
		f+=mint*.29*spot(p+.36*s,.012)+warm*.55*spot(p+.39*s,.017);
		f+=vec3(.63,.81,1.)*.62*spot(p+.67*s,.016);
	}else if(mode==3){
		f+=vec3(1.,.93,.53)*.17*exp(-1.9*r);
		f+=mint*.11*ring(p-.62*s,.057,.027)+warm*.35*spot(p-.55*s,.026);
		f+=warm*.53*spot(p+1.03*s,.057)+mint*.44*spot(p+.97*s,.042);
		f+=vec3(.98,1.,.25)*(.48*spot(p+.82*s,.018)+.25*spot(p-.26*s,.008));
	}else{
		f+=vec3(.38,.22,.39)*exp(-5.*r);
		f+=vec3(.33,.48,1.)*.32*spot(p-.68*s,.039)+mint*.51*spot(p-.34*s,.022);
		f+=mint*.043*ring(p+.51*s,.048,.018);
		vec2 arc=p+1.04*s;
		f+=vec3(1.,.39,.12)*.31*ring(arc,.099,.015)*smoothstep(-.07,.08,-arc.x);
	}
	vec4 c=imageLoad(hdr,pixel);
	imageStore(hdr,pixel,vec4(c.rgb+f*gain*visibility,c.a));
}
"""
