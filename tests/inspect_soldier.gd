extends SceneTree
func _initialize() -> void:
	call_deferred("inspect")
func inspect() -> void:
	var model: Node3D=load("res://assets/models/preview_soldier/Soldier.glb").instantiate()
	root.add_child(model)
	for node in model.find_children("*","",true,false):
		if node is MeshInstance3D: print("MESH ",node.get_path()," bounds=",node.get_aabb()," transform=",node.global_transform)
		if node is AnimationPlayer: print("ANIMATIONS ",node.get_animation_list())
		if node is Skeleton3D:
			print("SKELETON transform=",node.global_transform)
			for i in [0,5,26,43]: print("BONE ",i," ",node.get_bone_name(i)," ",node.get_bone_global_rest(i))
	model.free()
	quit()
