extends Node3D
var animation: AnimationPlayer
var skeleton: Skeleton3D
var current_motion:=""

func _ready() -> void:
	animation=find_child("AnimationPlayer",true,false)
	skeleton=find_child("Skeleton3D",true,false)
	if animation:
		for name in ["Idle","Walk","Run"]:
			animation.get_animation(name).loop_mode=Animation.LOOP_LINEAR
		animation.play("Idle")
		animation.advance(0)
	if skeleton:
		for side in ["Right","Left"]:
			var target:=Marker3D.new()
			target.name=side+"Grip"
			target.position=Vector3(3,11,1.4) if side=="Right" else Vector3(6,12,1.4)
			add_child(target)
			var ik:=SkeletonIK3D.new()
			ik.root_bone="mixamorig_"+side+"Arm"
			ik.tip_bone="mixamorig_"+side+"Hand"
			ik.override_tip_basis=false
			ik.interpolation=1.0
			skeleton.add_child(ik)
			ik.target_node=ik.get_path_to(target)
			ik.start()

func animate_unit(u: Dictionary,dt: float) -> void:
	if not animation: return
	var motion: String="Walk" if u.moved else "Idle"
	if current_motion!=motion:
		animation.play(motion,0.18)
		current_motion=motion
	var crouching: bool=u.get("stance","")=="crouch"
	position.y=move_toward(position.y,-2.4 if crouching else 0,dt*10)
	# Preserve the authored skeleton and skin rather than deforming legacy spheres.
	if skeleton and crouching:
		for index in [41,45]: skeleton.set_bone_pose_rotation(index,Quaternion(Vector3.RIGHT,0.45))
		for index in [42,46]: skeleton.set_bone_pose_rotation(index,Quaternion(Vector3.RIGHT,-0.85))
