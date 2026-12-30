extends RefCounted
const S=preload("strokes.gd").LINES
static func draw_plate(text:String,background:String,ink:String)->ImageTexture:
    var code:=""
    var x:=2
    for ch in text:
        if ch==" ":
            x+=3
            continue
        var wide:=ch.unicode_at(0)>127
        for line in S[ch].split("|"):
            var path:=""
            for pt in line.split(" "):
                path+=("M" if path=="" else "L")+str(x+int(pt[0]))+" "+str(1+int(pt[1]))
            code+='<path fill="none" stroke="%s" stroke-width="%s" stroke-linejoin="round" stroke-linecap="round" d="%s"/>'%[ink,"0.81" if wide else "1.32",path]
        x+=11 if wide else 7
    var svg:='<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="72" viewBox="0 0 %d 12">'%[x*6,x]
    if not background.is_empty():svg+='<rect width="%d" height="12" fill="%s"/>'%[x,background]
    var img:=Image.new()
    var err:=img.load_svg_from_string(svg+code+"</svg>")
    assert(err==OK)
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

static func add(root:Node3D,opts:Dictionary)->void:
    var number:=("YZ22B " if opts.ac else "YZ22 ")+str(int(opts.serial))+" 硬座车"
    var route:String=opts.origin+" — "+opts.dest+"  "+opts.train
    if opts.relay:route+="/"+opts.next
    for spec in [[number,"","#ffe285",1.467,.139,1.602,[9.28,-9.28]], [str(int(opts.order)),"#f9efd1","#922d20",.155,.117,3.243,[10.656,-10.656]], [route,"#eee8ce","#202d2b",2.04,.17,2.013,[0]], ["120km/h","","#fce482",.463,.087,1.283,[5.66,-5.66]]]:
        var material:=StandardMaterial3D.new()
        material.albedo_texture=draw_plate(spec[0],spec[1],spec[2])
        material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
        material.alpha_scissor_threshold=.37
        var mesh:=QuadMesh.new()
        mesh.size=Vector2(spec[3],spec[4])
        mesh.material=material
        for z in spec[6]:
            for side in [-1,1]:
                var plane:=MeshInstance3D.new()
                plane.mesh=mesh
                plane.position=Vector3(side*(1.581 if spec[5]>3 else 1.558),spec[5],z)
                plane.rotation.y=side*PI*.5
                plane.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                root.add_child(plane)
