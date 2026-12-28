extends Control
const NpcIdle = preload("res://npc_idle.gd")
const TILE := 104.0
const TREE_HEIGHT := TILE * 1.75
const WHEAT_HEIGHT := TILE * 1.25
const STEP_DURATION := 0.40
const MEMORY_TINT := Color(0.43,0.47,0.51,1)
const FOG := Color("#111614")
var game: Control
var camera := Vector2.ZERO
var visual_player := Vector2.ZERO
var target_player := Vector2.ZERO
var walk_start := Vector2.ZERO
var progress := 1.0
var overview := false
var hover_cell := Vector2i(-1,-1)
var idle_seconds := 0.0

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_STOP
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST

func reset_view() -> void:
	visual_player=Vector2(game.player)
	target_player=visual_player
	walk_start=visual_player
	progress=1.0
	camera=camera_for(visual_player)
	queue_redraw()

func camera_for(p: Vector2) -> Vector2:
	return p+Vector2(0.5,0.5)-size/TILE/2.0

func is_walking() -> bool:
	return progress<1.0 or target_player!=Vector2(game.player)

func _process(delta: float) -> void:
	if game==null: return
	idle_seconds+=maxf(delta,0.0)
	var next:=Vector2(game.player)
	if next!=target_player:
		walk_start=visual_player
		target_player=next
		progress=0.0
	progress=minf(progress+delta/STEP_DURATION,1.0)
	visual_player=walk_start.lerp(target_player,progress)
	camera=camera_for(visual_player)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover_cell=cell_at(event.position)
		game.hover_at(hover_cell)
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var cell:=cell_at(event.position)
		if not overview: game.click_cell(cell)
		accept_event()

func cell_at(p: Vector2) -> Vector2i:
	if overview:
		var unit:=minf(size.x/game.width(),size.y/game.height())
		var offset: Vector2=(size-Vector2(game.width(),game.height())*unit)/2.0
		return Vector2i(((p-offset)/unit).floor())
	return Vector2i((p/TILE+camera).floor())

func tex(kind: String,name: String,rect: Rect2,tint:=Color.WHITE) -> void:
	var t: Texture2D=game.texture_for(kind,name)
	if t!=null: draw_texture_rect(t,rect,false,tint)

func cell_tint(cell: Vector2i) -> Color:
	return Color.WHITE if game.cell_visible(cell) else MEMORY_TINT

func player_frame() -> String:
	var direction: String=game.facing_name()
	if direction=="down":
		return str(mini(int(progress*8),7)) if is_walking() else "0"
	if not is_walking(): return direction+"/idle"
	var frame:=mini(int(progress*4),3)
	return "%s/%d"%[direction,frame]

func player_sprite_kind() -> String:
	# Armor is permanently retained in the existing quest inventory. Reading
	# that inventory also makes pre-upgrade saves immediately show the armor.
	return "walk_armored" if game.has_item("доспехи") else "walk"

func draw_player(origin: Vector2) -> void:
	var center:=origin+visual_player*TILE+Vector2(TILE/2,TILE-12)
	draw_shadow(center+Vector2(0,1),Vector2(30,9),Color(0,0,0,0.34))
	var r:=Rect2(center-Vector2(52,99),Vector2(104,104))
	if is_walking():
		tex(player_sprite_kind(),player_frame(),r)
	else:
		draw_idle_sprite(player_sprite_kind(),player_frame(),r,"player",Vector2i.ZERO,Color.WHITE)

func draw_idle_sprite(kind: String, name: String, rect: Rect2, id: String, cell: Vector2i, tint: Color) -> void:
	var texture: Texture2D=game.texture_for(kind,name)
	if texture!=null:
		NpcIdle.draw_pose(self,texture,rect,id,cell,idle_seconds,tint)

# Trees are 1.75 visual tiles high, but their roots occupy just one map cell.
# The map overlay keeps the original compact icon and its existing semantics.
# Fixed offsets from world coordinates: alternating rows shift left/right,
# with variations in magnitude and root height so trees never jitter on camera motion.
func tree_offset(cell: Vector2i) -> Vector2:
	var seed:=posmod(cell.x*47+cell.y*71+cell.x*cell.y*13,97)
	var side:=1.0 if posmod(cell.y,2)==0 else -1.0
	return Vector2(side*(17.0+float(seed%10)),-5.0-float((seed*17)%10))

func world_object_rect(id: String, pos: Vector2, n: float, cell: Vector2i) -> Rect2:
	if id=="field":
		return Rect2(pos-Vector2(0,WHEAT_HEIGHT-TILE),Vector2(TILE,WHEAT_HEIGHT))
	if id in ["pine","oak"]:
		return Rect2(pos-Vector2(0,TREE_HEIGHT-TILE)+tree_offset(cell),Vector2(TILE,TREE_HEIGHT))
	return Rect2(pos+Vector2((TILE-n)/2,TILE-n-4),Vector2(n,n))

func world_object_name(id: String, asset_name: String) -> String:
	return id+"_tall" if id in ["pine","oak"] else asset_name

# Each grave cell has a rear and a front group, offset in both axes.
# Same 94 px size as before. Root positions stay inside the owning cell.
func grave_sprite_rect(pos: Vector2,cell: Vector2i,index: int) -> Rect2:
	var side:=1.0 if posmod(cell.x+cell.y,2)==0 else -1.0
	var jitter:=float(posmod(cell.x*17+cell.y*11,7)-3)
	var x:=side*(20.0+jitter) if index==0 else -side*(20.0-jitter)
	var y:=-22.0+jitter if index==0 else 12.0+jitter
	return Rect2(pos+Vector2((TILE-94.0)/2+x,TILE-94.0-4+y),Vector2(94,94))

func draw_grave_layer(cell: Vector2i,origin: Vector2,index: int) -> void:
	var pair: Array=game.grave_pair(cell)
	tex("environment",pair[index],grave_sprite_rect(origin+Vector2(cell)*TILE,cell,index),cell_tint(cell))

func _draw() -> void:
	if game==null or game.grid.is_empty(): return
	draw_rect(Rect2(Vector2.ZERO,size),FOG)
	if overview:
		draw_overview()
		return
	var origin:=-camera*TILE
	var first:=Vector2i(camera.floor())-Vector2i.ONE
	var last:=Vector2i((camera+size/TILE).ceil())+Vector2i.ONE
	for y in range(first.y,last.y+1):
		for x in range(first.x,last.x+1):
			var cell:=Vector2i(x,y)
			var id: String=game.display_tile(cell)
			if id=="" or id=="void": continue
			var pos:=origin+Vector2(cell)*TILE
			var floor_id: String=game.floor_for(cell,id)
			tex("terrain",floor_id,Rect2(pos,Vector2(TILE,TILE)),cell_tint(cell))
			if id=="mist":
				draw_rect(Rect2(pos,Vector2(TILE,TILE)),Color(0.55,0.56,0.56,0.17 if game.cell_visible(cell) else 0.06))
			# No tile borders within fields and mountain relief.
			if id not in ["field","mountain","mountain_snow"]:
				draw_rect(Rect2(pos,Vector2(TILE,TILE)),Color(0.09,0.08,0.04,0.12),false,1)
	for y in range(first.y,last.y+1):
		# Draw all rear groups before front groups in the same row.
		for x in range(first.x,last.x+1):
			var cell:=Vector2i(x,y)
			if game.display_tile(cell)=="grave":
				draw_grave_layer(cell,origin,0)
		for x in range(first.x,last.x+1):
			var cell:=Vector2i(x,y)
			var id: String=game.display_tile(cell)
			if id=="" or id=="void": continue
			if id=="grave":
				draw_grave_layer(cell,origin,1)
				continue
			var asset: Array=game.object_for(id,cell)
			if not asset.is_empty():
				var pos:=origin+Vector2(cell)*TILE
				var n: float=asset[2]
				var rect:=world_object_rect(id,pos,n,cell)
				var tint:=cell_tint(cell)
				# Animate visible living sprites only. Fog memory and the
				# overview remain static, without revealing hidden movement.
				if asset[0]=="characters" and game.cell_visible(cell):
					draw_idle_sprite(asset[0],asset[1],rect,id,cell,tint)
				else:
					tex(asset[0],world_object_name(id,asset[1]),rect,tint)
		# Draw by root/foot row: trees south of the hero obscure him; trees north do not.
		if floori(visual_player.y)==y: draw_player(origin)
	var d: Vector2i=hover_cell-game.player
	if abs(d.x)+abs(d.y)==1 and game.cell_visible(hover_cell):
		var pos:=origin+Vector2(hover_cell)*TILE
		draw_rect(Rect2(pos+Vector2(2,2),Vector2(TILE-4,TILE-4)),Color("#deba72"),false,3)
	var p:=origin+Vector2(game.player)*TILE
	draw_rect(Rect2(p+Vector2(3,3),Vector2(TILE-6,TILE-6)),Color(0.94,0.79,0.46,0.65),false,2)

func draw_shadow(center: Vector2,radii: Vector2,color: Color) -> void:
	var points:=PackedVector2Array()
	for i in range(32):
		var a:=TAU*i/32.0
		points.append(center+Vector2(cos(a),sin(a))*radii)
	draw_colored_polygon(points,color)

func draw_overview() -> void:
	var unit:=minf(size.x/game.width(),size.y/game.height())
	var offset: Vector2=(size-Vector2(game.width(),game.height())*unit)/2
	for y in range(game.height()):
		for x in range(game.width()):
			var cell:=Vector2i(x,y)
			var id: String=game.display_tile(cell)
			if id=="" or id=="void": continue
			var pos:=offset+Vector2(cell)*unit
			var tint:=cell_tint(cell)
			tex("terrain",game.floor_for(cell,id),Rect2(pos,Vector2(unit,unit)),tint)
			var asset: Array=game.object_for(id,cell)
			if not asset.is_empty(): tex(asset[0],asset[1],Rect2(pos,Vector2(unit,unit)),tint)
	var p:=offset+Vector2(game.player)*unit
	draw_rect(Rect2(p,Vector2(unit,unit)),Color("#f2d28a"),false,3)
