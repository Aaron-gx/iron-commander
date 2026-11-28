extends Node3D
const Ammo=preload("res://scripts/demo/ammunition_catalog.gd")
const Models = preload("res://scripts/demo/unit_model_catalog.gd")
var battle: Node3D
var projectiles: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var pending_impacts: Array[Dictionary] = []
var collapses: Array[Dictionary] = []
var impacts := 0
var serial := 0
static var smoke_texture: ImageTexture
static var puff_mesh: QuadMesh
## 粒子节点对象池：重用 MeshInstance3D，避免反复 new/add_child/queue_free 造成的场景树抖动。
var _pool: Array[MeshInstance3D] = []
## 粒子材质缓存：相同颜色+发光标记复用同一份 StandardMaterial3D，减少材质创建与状态切换。
static var _particle_mats: Dictionary = {}
## 当前存活粒子数（用于画质档位下的降级控制）。
var active_particles := 0
## 粒子的最大可见距离（米）。超过它完全不提交绘制：远处的烟尘在屏幕上只剩几个
## 像素，却仍要付出透明混合的 fill rate 与 draw call 开销——低配时按可视距离收紧是纯赚。
const PARTICLE_VIEW := 2600.0

func launch(kind: String,start: Vector3,end: Vector3,damage: float,target: int,building: int,allied: bool,delay:=0.0,source:=-1) -> void:
 kind=Ammo.key_for(kind)
 var camera:=get_viewport().get_camera_3d()
 var data:=Ammo.spec(kind)
 var duration:=clampf(start.distance_to(end)/float(data.speed),0.04,6.0)
 if source>=0:
  # First-person fire must never draw an enlarged projectile end-on over the sight.
  serial+=1
  pending_impacts.append({"kind":kind,"start":start,"end":end,"age":-delay,"duration":duration,"damage":damage,"target":target,"building":building,"allied":allied,"source":source})
  if battle.soundscape!=null: battle.soundscape.play_weapon(kind,start)
  _puff(start,Vector3.ZERO,Color(1,0.65,0.12),0.06,0.035,true)
  return
 # Unseen small-arms rounds still arrive and apply damage, without mesh/audio churn.
 if camera!=null and data.blast<1 and (camera.global_position.distance_to(start)>1800 or camera.is_position_behind(start)):
  serial+=1
  pending_impacts.append({"kind":kind,"start":start,"end":end,"age":-delay,"duration":duration,"damage":damage,"target":target,"building":building,"allied":allied})
  return
 if projectiles.size()>=192:
  # Keep flight timing and damage even when the visible pool is full.
  var oldest: Dictionary=projectiles.pop_front()
  oldest.node.queue_free()
  oldest.erase("node")
  pending_impacts.append(oldest)
 var root:=Ammo.create(kind)
 root.name="Projectile_%s_%d" % [kind,serial]
 serial+=1
 add_child(root)
 root.position=start
 root.visible=delay<=0
 var heavy: bool=data.blast>10
 var speed: float=data.speed
 if battle!=null and battle.soundscape!=null: battle.soundscape.play_weapon(kind,start)
 var arc:=minf(300,start.distance_to(end)*0.35) if kind in ["mortar","howitzer","spg","bomber"] else 30.0 if kind=="engineer" else 0.0
 projectiles.append({"node":root,"kind":kind,"start":start,"end":end,"age":-delay,"duration":duration,"arc":arc,"damage":damage,"target":target,"building":building,"allied":allied,"trail":0.0})
 var close: bool=camera!=null and camera.global_position.distance_to(start)<5
 _puff(start,Vector3.ZERO,Color(1,0.65,0.12),4.5 if heavy and not close else 0.16 if close else 1.0,0.055,true)
 if heavy:
  for i in 4: _puff(start,Vector3(randf_range(-8,8),10,randf_range(-8,8)),Color(0.65,0.60,0.49,0.4),3,0.6)

func step(delta: float) -> void:
 for i in range(pending_impacts.size()-1,-1,-1):
  var shot: Dictionary=pending_impacts[i]
  shot.age+=delta
  if shot.age>=shot.duration:
   if shot.get("source",-1)>=0 and get_viewport().get_camera_3d().global_position.distance_to(shot.end)>8: impact(shot.kind,shot.end)
   if battle!=null: battle.resolve_projectile(shot)
   pending_impacts.remove_at(i)
 for i in range(projectiles.size()-1,-1,-1):
  var p: Dictionary=projectiles[i]
  p.age+=delta
  if p.age<0: continue
  p.node.visible=true
  var t:=minf(1,p.age/p.duration)
  var pos: Vector3=p.start.lerp(p.end,t)+Vector3.UP*(4*p.arc*t*(1-t))
  var direction: Vector3=p.end-p.start+Vector3.UP*(4*p.arc*(1-2*t))
  p.node.position=pos
  if direction.length_squared()>0.01: p.node.quaternion=Quaternion(Vector3.RIGHT,direction.normalized())
  p.trail+=delta
  if p.kind in ["antitank","mlrs","mortar"] and p.trail>0.07:
   p.trail=0.0
   _puff(pos,Vector3.UP*4,Color(0.72,0.72,0.65,0.3),2.0,0.6)
  if t>=1:
   impact(p.kind,p.end)
   if battle!=null: battle.resolve_projectile(p)
   p.node.queue_free()
   projectiles.remove_at(i)
 for i in range(particles.size()-1,-1,-1):
  var p: Dictionary=particles[i]
  p.age+=delta
  p.node.position+=p.velocity*delta
  p.velocity+=p.gravity*delta
  var t:=clampf(p.age/p.life,0,1)
  p.node.scale=Vector3.ONE*p.radius*(1+t*p.growth)
  if p.fade: p.material.albedo_color.a=p.alpha*(1-t)
  if p.age>=p.life:
   _recycle(p.node)
   particles.remove_at(i)
 for i in range(collapses.size()-1,-1,-1):
  var item: Dictionary=collapses[i]
  item.age+=delta
  var t:=clampf(item.age/2.2,0,1)
  var b: Dictionary=item.building
  b.intact.position.y=-b.height*t*t*0.88
  b.intact.rotation.z=sin(t*PI)*0.14
  b.intact.scale.y=maxf(0.08,1-t*0.9)
  b.rubble.visible=t>0.35
  b.rubble.scale=Vector3.ONE*maxf(0.01,t)
  if t>=1:
   b.intact.visible=false
   b.rubble.scale=Vector3.ONE
   b.collapsing=false
   collapses.remove_at(i)

func impact(kind: String,p: Vector3) -> void:
 impacts+=1
 if battle!=null and battle.soundscape!=null: battle.soundscape.play_weapon(kind,p,true)
 var heavy:=kind in ["tank","mortar","antitank","engineer","howitzer","spg","mlrs","bomber"]
 if not heavy:
  for i in 3: _puff(p,Vector3(randf_range(-16,16),randf_range(5,18),randf_range(-16,16)),Color(0.95,0.73,0.3),0.55,0.22,true)
  _puff(p,Vector3.UP*6,Color(0.55,0.48,0.36,0.55),1.8,0.5)
  return
 var strength:=1.3 if kind=="mortar" else 1.6 if kind in ["howitzer","bomber","mlrs"] else 1.0
 _puff(p,Vector3.ZERO,Color(1,0.62,0.16),10*strength,0.32,true)
 for i in 12:
  var angle:=float(i)*TAU/12
  _puff(p,Vector3(cos(angle)*25,randf_range(9,24),sin(angle)*25),Color(0.49,0.43,0.32,0.65),4*strength,1.4)
 for i in 8:
  _puff(p+Vector3(randf_range(-7,7),randf_range(2,9),randf_range(-7,7)),Vector3(randf_range(-12,12),randf_range(18,40),randf_range(-12,12)),Color(0.23,0.24,0.22,0.4),4*strength,2.5)
  _puff(p,Vector3(randf_range(-45,45),randf_range(30,65),randf_range(-45,45)),Color(0.38,0.32,0.23),1.1,1.0,false,Vector3(0,-65,0),0)

## 烟幕视觉：几团大而慢散的灰白 billboard。逻辑遮蔽（视线切断）在 battle.smoke_screens，
## 这里只负责看得见的那一半；battle 侧每 4 秒补发一次撑满整段遮蔽时长。
func smoke_screen(p: Vector3,radius: float) -> void:
 for i in 6:
  var angle:=randf()*TAU
  var off:=Vector3(cos(angle)*radius*0.4,randf_range(4,26),sin(angle)*radius*0.4)
  _puff(p+off,Vector3(randf_range(-6,6),randf_range(2,8),randf_range(-6,6)),Color(0.82,0.82,0.80,0.75),radius*0.11,3.6,false,Vector3.ZERO,1.4)


func collapse(b: Dictionary) -> void:
 b.collapsing=true
 collapses.append({"building":b,"age":0.0})
 for i in 24:
  var p: Vector3=b.pos+Vector3(randf_range(-b.size.x/2,b.size.x/2),randf_range(4,b.height),randf_range(-b.size.y/2,b.size.y/2))
  _puff(p,Vector3(randf_range(-16,16),randf_range(3,16),randf_range(-16,16)),Color(0.60,0.55,0.45,0.55),6,2.7)
  _puff(p,Vector3(randf_range(-35,35),randf_range(10,40),randf_range(-35,35)),Color(0.42,0.38,0.31),2.2,1.8,false,Vector3(0,-40,0),0)

func _puff(pos: Vector3,velocity: Vector3,color: Color,radius: float,life: float,emissive:=false,gravity:=Vector3.ZERO,growth:=2.0) -> void:
 if active_particles>=384: return
 if smoke_texture==null:
  var image:=Image.create(64,64,false,Image.FORMAT_RGBA8)
  for y in 64:
   for x in 64:
    var uv:=(Vector2(x,y)-Vector2(31.5,31.5))/31.5
    var density:=pow(maxf(0,1-uv.length()),1.5)
    var pattern:=0.75+0.25*sin(x*0.43)*cos(y*0.37)
    image.set_pixel(x,y,Color(pattern,pattern,pattern,density))
  image.generate_mipmaps()
  smoke_texture=ImageTexture.create_from_image(image)
  puff_mesh=QuadMesh.new()
  puff_mesh.size=Vector2(2,2)
 var node:=_acquire()
 node.mesh=puff_mesh
 node.position=pos
 var mat:=_particle_material(color,emissive)
 node.material_override=mat
 node.scale=Vector3.ONE*radius
 active_particles+=1
 particles.append({"node":node,"velocity":velocity,"gravity":gravity,"radius":radius,"life":life,"age":0.0,"growth":growth,"material":mat,"alpha":color.a,"fade":true})


## 从对象池取一个粒子节点；池空则新建。
## 每次取用都刷新可见距离，这样运行中视距被动态收紧后，粒子会立刻跟着收。
func _acquire() -> MeshInstance3D:
 var reach:=PARTICLE_VIEW*PerformanceManager.get_view_distance()
 if not _pool.is_empty():
  var node: MeshInstance3D=_pool.pop_back()
  node.visible=true
  node.visibility_range_end=reach
  node.visibility_range_end_margin=maxf(10.0,reach*0.05)
  node.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
  return node
 var node:=MeshInstance3D.new()
 add_child(node)
 node.visibility_range_end=reach
 node.visibility_range_end_margin=maxf(10.0,reach*0.05)
 node.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
 return node


## 粒子死亡后回收进池并隐藏，避免反复建删节点。
func _recycle(node: MeshInstance3D) -> void:
 active_particles-=1
 node.visible=false
 node.material_override=null
 _pool.append(node)


## 按颜色+发光标记缓存材质，同参数粒子共享同一份，减少状态切换。
static func _particle_material(color: Color,emissive: bool) -> StandardMaterial3D:
 var key:=str(color)+str(emissive)
 if _particle_mats.has(key): return _particle_mats[key]
 var mat:=StandardMaterial3D.new()
 mat.albedo_color=color
 mat.albedo_texture=smoke_texture
 mat.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED
 mat.billboard_keep_scale=true
 mat.cull_mode=BaseMaterial3D.CULL_DISABLED
 mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
 mat.roughness=1
 mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
 if emissive:
  mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
  mat.emission_enabled=true
  mat.emission=color
  mat.emission_energy_multiplier=2.5
  mat.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
  mat.render_priority=1
 _particle_mats[key]=mat
 return mat
