extends RefCounted
## Profile meshes preserve clothing/anatomical silhouettes without intersecting spheres.
static func loft(rings: Array[Vector4],segments:=16,folds:=0.0) -> ArrayMesh:
 var st:=SurfaceTool.new()
 st.begin(Mesh.PRIMITIVE_TRIANGLES)
 for row in range(rings.size()-1):
  for column in segments:
   for corner in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(0,1)]:
    var r: int=row+corner.y
    var c: int=column+corner.x
    var ring:=rings[r]
    var angle:=TAU*float(c)/segments
    var crease:=1+folds*sin(angle*5+r*1.7)*sin(float(r)/maxi(1,rings.size()-1)*PI)
    st.set_uv(Vector2(float(c)/segments,float(r)/maxi(1,rings.size()-1)))
    st.add_vertex(Vector3(cos(angle)*ring.y*crease+ring.w,ring.x,sin(angle)*ring.z*crease))
 st.generate_normals()
 st.generate_tangents()
 return st.commit()

static func extrude(outline: PackedVector2Array,width: float) -> ArrayMesh:
 var st:=SurfaceTool.new()
 st.begin(Mesh.PRIMITIVE_TRIANGLES)
 var triangles:=Geometry2D.triangulate_polygon(outline)
 for side in [-1,1]:
  for i in range(0,triangles.size(),3):
   for j in [0,1,2] if side>0 else [2,1,0]:
    var p:=outline[triangles[i+j]]
    st.set_uv(p*0.1)
    st.add_vertex(Vector3(p.x,p.y,side*width*0.5))
 for i in outline.size():
  var a:=outline[i]
  var b:=outline[(i+1)%outline.size()]
  for p in [Vector3(a.x,a.y,-width/2),Vector3(b.x,b.y,-width/2),Vector3(b.x,b.y,width/2),Vector3(a.x,a.y,-width/2),Vector3(b.x,b.y,width/2),Vector3(a.x,a.y,width/2)]:
   st.set_uv(Vector2(p.x,p.y)*0.1)
   st.add_vertex(p)
 st.generate_normals()
 st.generate_tangents()
 return st.commit()
