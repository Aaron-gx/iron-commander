extends RefCounted
var mesh:=MultiMesh.new()
var count:=0
func _init() -> void:
	mesh.transform_format=MultiMesh.TRANSFORM_2D
	mesh.use_colors=true
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE
	mesh.mesh=quad
func begin(capacity: int) -> void:
	if mesh.instance_count<capacity: mesh.instance_count=capacity
	count=0
func rect(center: Vector2,size: Vector2,color: Color) -> void:
	mesh.set_instance_transform_2d(count,Transform2D(0,size,0,center))
	mesh.set_instance_color(count,color)
	count+=1
func draw_to(canvas: CanvasItem) -> void:
	mesh.visible_instance_count=count
	canvas.draw_multimesh(mesh,null)
