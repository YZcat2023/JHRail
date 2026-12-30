extends RefCounted
const Board=preload("board.gd")
const Editor=preload("editor.gd")
const KEY=&"jh_direction_board"
var cache:Dictionary={}

func start()->void:
    Engine.set_meta(KEY,self)
    var tree:=Engine.get_main_loop() as SceneTree
    tree.call_group("jh_board_hosts","refresh_direction_board")

func stop()->void:
    if Engine.get_meta(KEY,null)==self:Engine.remove_meta(KEY)
    var tree:=Engine.get_main_loop() as SceneTree
    tree.call_group("jh_board_hosts","refresh_direction_board")
    tree.call_group("jh_board_editors","queue_free")
    cache.clear()

func show_editor(host:Control,data:Dictionary,apply:Callable)->void:
    Editor.new().open(host,data,apply)

func make_svg(data:Dictionary)->String:
    return Board.svg(data)

func texture(data:Dictionary)->Texture2D:
    var code:=make_svg(data)
    if code.is_empty():return null
    if cache.has(code):return cache[code]
    var image:=Board.raster(data,.53)
    if image==null:return null
    image.generate_mipmaps()
    var tex:=ImageTexture.create_from_image(image)
    if cache.size()>=48:cache.erase(cache.keys()[0])
    cache[code]=tex
    return tex
