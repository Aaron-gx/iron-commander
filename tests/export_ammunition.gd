extends Node
const Models=preload("res://scripts/demo/unit_model_catalog.gd")
const Ammo=preload("res://scripts/demo/ammunition_catalog.gd")
func _ready() -> void:
 DirAccess.make_dir_recursive_absolute("res://assets/models/ammunition")
 var errors:=0
 for kind in Ammo.TYPES:
  var model:=Ammo.create(kind)
  add_child(model)
  Models._owners(model,model)
  var packed:=PackedScene.new()
  packed.pack(model)
  if ResourceSaver.save(packed,"res://assets/models/ammunition/"+kind+".tscn")!=OK: errors+=1
  var doc:=GLTFDocument.new()
  var state:=GLTFState.new()
  if doc.append_from_scene(model,state)==OK:
   if doc.write_to_filesystem(state,"res://assets/models/ammunition/"+kind+".glb")!=OK: errors+=1
  else: errors+=1
  model.free()
 print("AMMUNITION EXPORT models=",Ammo.TYPES.size()," errors=",errors)
 get_tree().quit(errors)
