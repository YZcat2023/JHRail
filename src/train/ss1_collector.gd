extends RefCounted
## R24: surfaces 0/2 lower links, 1 upper, 3/6/7 base gear, 4 elbow, 5/8..11 shoe.
## Solve the elbow as the intersection of circles. Link and shoe sections stay rigid.
static func raised(source:Mesh,mirror:float,top:float)->ArrayMesh:
    var ankle:=Vector3.ZERO
    var joint:=Vector3(-11.695*mirror,1.68,0)
    var head:=Vector3(2.594*mirror,2.16,0)
    var rise:=Vector3.UP*(top-source.get_aabb().end.y)
    var up:=head+rise
    var radius:=joint.length()
    var span:=joint.distance_to(head)
    var d:=up.length()
    var along:=(radius*radius-span*span+d*d)/(2.*d)
    var tangent:=up/d
    var knee:=along*tangent+Vector3(-tangent.y,tangent.x,0)*mirror*sqrt(maxf(0.,radius*radius-along*along))
    var low:=Basis(Vector3.BACK,joint.signed_angle_to(knee,Vector3.BACK))
    var high:=Basis(Vector3.BACK,(head-joint).signed_angle_to(up-knee,Vector3.BACK))
    var result:=ArrayMesh.new()
    for i in source.get_surface_count():
        var xf:=Transform3D.IDENTITY
        match i:
            0,2:xf=Transform3D(low,ankle)
            1:xf=Transform3D(high,knee-high*joint)
            4:xf.origin=knee-joint
            5,8,9,10,11:xf.origin=rise
        var arrays:=source.surface_get_arrays(i)
        var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
        var normals:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
        var tangents:PackedFloat32Array=PackedFloat32Array()
        if arrays[Mesh.ARRAY_TANGENT]!=null:tangents=arrays[Mesh.ARRAY_TANGENT]
        for j in points.size():
            points[j]=xf*points[j]
            normals[j]=xf.basis*normals[j]
            if not tangents.is_empty():
                var n:=4*j
                var t:=xf.basis*Vector3(tangents[n],tangents[n+1],tangents[n+2])
                tangents[n]=t.x
                tangents[n+1]=t.y
                tangents[n+2]=t.z
        arrays[Mesh.ARRAY_VERTEX]=points
        arrays[Mesh.ARRAY_NORMAL]=normals
        if not tangents.is_empty():arrays[Mesh.ARRAY_TANGENT]=tangents
        result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        result.surface_set_material(i,source.surface_get_material(i))
    return result
