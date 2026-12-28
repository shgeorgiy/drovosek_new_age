extends Control

const WorldView = preload("res://world_view.gd")
const GOLD := Color("#d9b678")
const CREAM := Color("#f4e6cb")
const MUTED := Color("#b8b09a")
const MAP_SIZE := Vector2(936,728)
const VISION_RADIUS := 3
const GRAVE_VARIANTS := ["burial_mound","double_kurgan","carved_memorial","timber_mound"]
const FORMER_CEMETERY_CHURCH := Vector2i(5,15)
const MOUNTAIN_IDS := ["mountain","mountain_snow"]
const SAVE_PATH := "user://drovosek_save.json"
const TITLES := {
	"home":"Изба","house1":"Деревенский дом","house2":"Деревенский дом","house3":"Горожане","castle":"Крепость","kaban":"Кабан","slime":"Руническое существо","zombie":"Мертвец","wizard":"Колдун","wizard2":"Чернокнижник","vampire":"Вампир","devil":"Бес","ghost":"Призрак","stone":"Валун","fire":"Огонь","tower":"Башня","farmer":"Землепашец","kuznetz":"Кузнец","bandit":"Разбойник","spring":"Живая вода","plemy_zel":"Вождь игромирцев","plemya_roz":"Вождь нюшцев","hamster":"Священный хомяк","key1":"Ключ","key2":"Ключ","lock":"Засов","lake":"Озеро","obez":"Горное чудище","voin":"Дружинник","knyaginya":"Княгиня","knyaz":"Князь","elf":"Эльф","zel":"Игромирная фея","roz":"Нюшная фея","hole":"Яма","looha":"Лоо Ха","looha2":"Лоо Ха","mountain":"Горы","mountain_snow":"Снежные горы","pine":"Хвойный лес","oak":"Лиственный лес","field":"Поле","mist":"Туман","grave":"Кладбище","church":"Церковь","cleared":"Тропа","void":"Край мира"
}
const ICONS := {"топор":"axe","мясо кабана":"boar_meat","хлебный каравай":"bread","доспехи":"armor","кувшин с живой водой":"living_water","гнилой мозг":"fang","свиток колдуна":"wizard_scroll","непонятная руна":"rune","эльфийский лук":"elf_bow","священный хомяк":"hamster","оберег игромирцев":"amulet_zel","оберег нюшцев":"amulet_roz","потёртый ключ":"key1","поддержка народа":"letter","полная поддержка народа":"crown","накачанные мышцы":"gauntlets","задымлённый рассудок":"green_potion","бомба":"bomb","крылья":"feather"}
const ENV := ["home","house1","house2","house3","castle","stone","fire","tower","spring","lake","pine","oak","church"]
const IMPASSABLE := ["void","mountain","mountain_snow"]
const START_DIALOG := "ГГ: Как же надоел этот князь со своими поборами! Я обычный дровосек, нет у меня серебра! Беру свой топор и отправляюсь в столицу, покажу этим толстосумам!"
var data: Dictionary
var northern_mountain_row := -1
var rules: Dictionary
var grid: Array
var inventory: Array
var player := Vector2i.ZERO
var facing := Vector2i.DOWN
# Last known map state, empty string means never seen.
var memory: Array = []
var turn := 1
var ended := false
var ended_won := false
var dialog_head := "Начало баллады"
var dialog_text := START_DIALOG
var cache := {}
var map_view: Control
var stats: Label
var hover_label: Label
var objective: Label
var inventory_box: VBoxContainer
var dialog_title: Label
var dialogue: RichTextLabel
var map_btn: Button
var movement_buttons: Array[Button] = []
var last_input := 0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/world.json"))
	# The northernmost mountain row is determined by the original map, not by fog.
	for y in range(data["grid"].size()):
		if data["grid"][y].any(func(id): return id in MOUNTAIN_IDS):
			northern_mountain_row=y
			break
	rules = data["rules"]
	build_ui()
	reset_game()
	if "--smoke-test" in OS.get_cmdline_user_args():
		smoke_test()
	else:
		set_process(true)

func width() -> int: return grid[0].size()
func height() -> int: return grid.size()
func tile_at(p: Vector2i) -> String:
	if p.x<0 or p.y<0 or p.y>=height() or p.x>=width(): return "void"
	return grid[p.y][p.x]

func in_bounds(p: Vector2i) -> bool:
	return p.x>=0 and p.y>=0 and p.x<width() and p.y<height()

func cell_visible(p: Vector2i) -> bool:
	return in_bounds(p) and (p-player).length_squared()<=VISION_RADIUS*VISION_RADIUS

func remembered_at(p: Vector2i) -> String:
	if not in_bounds(p) or memory.is_empty(): return ""
	return memory[p.y][p.x]

func display_tile(p: Vector2i) -> String:
	return tile_at(p) if cell_visible(p) else remembered_at(p)

func clear_memory() -> void:
	memory.clear()
	for y in range(height()):
		var row: Array=[]
		row.resize(width())
		row.fill("")
		memory.append(row)

func reveal_visible() -> void:
	for y in range(player.y-VISION_RADIUS,player.y+VISION_RADIUS+1):
		for x in range(player.x-VISION_RADIUS,player.x+VISION_RADIUS+1):
			var cell:=Vector2i(x,y)
			if cell_visible(cell): memory[y][x]=tile_at(cell)

func facing_name() -> String:
	match facing:
		Vector2i.UP: return "up"
		Vector2i.LEFT: return "left"
		Vector2i.RIGHT: return "right"
		_: return "down"

func texture_for(kind: String, id: String) -> Texture2D:
	var path := "res://assets/%s/%s.png" % [kind,id]
	if not cache.has(path):
		cache[path] = load(path) if ResourceLoader.exists(path) else null
	return cache[path]

# Visual mountain climate follows latitude, independent of the original
# mountain/mountain_snow collision IDs and the player's current position.
func mountain_family(p: Vector2i) -> String:
	if p.y==northern_mountain_row: return "mountain_peak"
	if p.y<=int(data["start"][1]): return "mountain_slope"
	return "mountain"

func mountain_floor(p: Vector2i) -> String:
	var family:=mountain_family(p)
	# Adjacent mountains of the same climate share a world-aligned 2x2 texture.
	# Draw only its owning cell's quadrant, so slopes never cover paths or fog.
	for direction in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var neighbor: Vector2i=p+direction
		if in_bounds(neighbor) and data["grid"][neighbor.y][neighbor.x] in MOUNTAIN_IDS and mountain_family(neighbor)==family:
			return "%s_%d%d" % [family,posmod(p.x,2),posmod(p.y,2)]
	return family

func floor_for(p: Vector2i,id: String) -> String:
	if id in MOUNTAIN_IDS: return mountain_floor(p)
	if id=="grave" or (id=="cleared" and in_bounds(p) and (data["grid"][p.y][p.x]=="grave" or p==FORMER_CEMETERY_CHURCH)):
		return "cemetery_moss"
	match id:
		"lake": return "water"
		"mist": return "ash"
		"zombie","church": return "ruins_moss"
		"field": return "wheat_field"
		"cleared": return "packed_dirt"
		"pine","oak": return "forest_floor"
		"castle","knyaz","knyaginya","voin","house3": return "cobblestone"
		"fire","looha","looha2": return "ash"
		_: return "grass_flowers" if (p.x*31+p.y*17)%9==0 else "grass"

# Two different visual burial groups per logical grave cell.
func grave_pair(cell: Vector2i) -> Array:
	var index:=posmod(cell.x+2*cell.y,GRAVE_VARIANTS.size())
	var next:=posmod(index+1+posmod(cell.x+cell.y,2),GRAVE_VARIANTS.size())
	return [GRAVE_VARIANTS[index],GRAVE_VARIANTS[next]]

func object_for(id: String,cell: Vector2i) -> Array:
	if id in MOUNTAIN_IDS: return []
	if id=="field":
		var crop: String="wheat_dense_160" if posmod(cell.x+cell.y,2)==0 else "wheat_varied_160"
		return ["environment",crop,104.0]
	if id == "grave": return ["environment",grave_pair(cell)[0],94.0]
	if id in ENV and id!="lake":
		return ["environment",id,96.0]
	if id in ["key1","key2","lock","hole"]:
		return ["inventory","key1" if id=="key2" else id,72.0]
	if texture_for("characters",id)!=null: return ["characters",id,91.0]
	return []

func style(bg: Color,border: Color,radius:=10) -> StyleBoxFlat:
	var s:=StyleBoxFlat.new()
	s.bg_color=bg
	s.border_color=border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left=12
	s.content_margin_right=12
	s.content_margin_top=7
	s.content_margin_bottom=7
	return s

func panel(rect: Rect2, bg: Color, edge:=Color("#665338"), parent: Control=self) -> Panel:
	var p:=Panel.new()
	p.position=rect.position
	p.size=rect.size
	p.add_theme_stylebox_override("panel",style(bg,edge))
	p.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p

func label_at(parent: Control, text: String, rect: Rect2, font_size: int, color:=CREAM) -> Label:
	var l:=Label.new()
	l.text=text
	l.position=rect.position
	l.size=rect.size
	l.add_theme_font_size_override("font_size",font_size)
	l.add_theme_color_override("font_color",color)
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func button_at(parent: Control,text: String,rect: Rect2,action: Callable) -> Button:
	var b:=Button.new()
	b.text=text
	b.position=rect.position
	b.size=rect.size
	b.focus_mode=Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",18)
	b.add_theme_color_override("font_color",CREAM)
	b.add_theme_stylebox_override("normal",style(Color("#342d22"),Color("#775e3d"),8))
	b.add_theme_stylebox_override("hover",style(Color("#57462e"),GOLD,8))
	b.add_theme_stylebox_override("pressed",style(Color("#71603e"),GOLD,8))
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func build_ui() -> void:
	panel(Rect2(0,0,1440,900),Color("#1a1915"),Color("#1a1915"),self)
	label_at(self,"ДРОВОСЕК",Rect2(30,13,400,46),38,GOLD)
	label_at(self,"Пошаговая баллада",Rect2(32,59,420,22),17,MUTED)
	stats=label_at(self,"",Rect2(470,24,400,42),20,CREAM)
	map_btn=button_at(self,"Карта · M",Rect2(830,24,128,48),toggle_map)
	button_at(self,"Сохранить",Rect2(980,24,132,48),save_game)
	button_at(self,"Загрузить",Rect2(1121,24,132,48),load_game)
	button_at(self,"Заново",Rect2(1262,24,150,48),reset_game)
	var frame := panel(Rect2(22,94,940,732),Color("#151510"),GOLD)
	var clip:=Control.new()
	clip.position=Vector2(2,2)
	clip.size=MAP_SIZE
	clip.clip_contents=true
	clip.mouse_filter=Control.MOUSE_FILTER_PASS
	frame.add_child(clip)
	map_view=WorldView.new()
	map_view.size=MAP_SIZE
	map_view.game=self
	clip.add_child(map_view)
	var info:=panel(Rect2(980,94,434,732),Color("#24221b"))
	label_at(info,"ЦЕЛЬ ПУТЕШЕСТВИЯ",Rect2(18,13,398,28),16,GOLD)
	objective=label_at(info,"",Rect2(18,46,398,82),19)
	objective.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	objective.vertical_alignment=VERTICAL_ALIGNMENT_TOP
	panel(Rect2(18,139,398,1),Color("#655238"),Color("#655238"),info)
	label_at(info,"КОТОМКА",Rect2(18,148,398,30),18,GOLD)
	var inv_scroll:=ScrollContainer.new()
	inv_scroll.position=Vector2(16,185)
	inv_scroll.size=Vector2(402,192)
	inv_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	info.add_child(inv_scroll)
	inventory_box=VBoxContainer.new()
	inventory_box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	inventory_box.add_theme_constant_override("separation",4)
	inv_scroll.add_child(inventory_box)
	panel(Rect2(18,388,398,1),Color("#655238"),Color("#655238"),info)
	dialog_title=label_at(info,"",Rect2(18,400,400,32),22,GOLD)
	dialogue=RichTextLabel.new()
	dialogue.position=Vector2(18,442)
	dialogue.size=Vector2(398,268)
	dialogue.add_theme_font_size_override("normal_font_size",20)
	dialogue.add_theme_color_override("default_color",CREAM)
	dialogue.add_theme_constant_override("line_separation",5)
	dialogue.scroll_active=true
	info.add_child(dialogue)
	hover_label=label_at(self,"",Rect2(24,837,700,42),18,MUTED)
	label_at(self,"WASD / стрелки · щелчок по соседней клетке",Rect2(460,838,554,40),16,MUTED)
	var dirs=[Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN,Vector2i.RIGHT]
	var words=["←","↑","↓","→"]
	for i in range(4):
		var dir: Vector2i=dirs[i]
		movement_buttons.append(button_at(self,words[i],Rect2(1096+i*79,839,70,46),func(): step(dir)))

func reset_game() -> void:
	grid=data["grid"].duplicate(true)
	inventory=data["inventory"].duplicate()
	player=Vector2i(int(data["start"][0]),int(data["start"][1]))
	turn=int(data["turn"])
	facing=Vector2i.DOWN
	clear_memory()
	reveal_visible()
	ended=false
	ended_won=false
	dialog_head="Начало баллады"
	dialog_text=START_DIALOG
	map_view.overview=false
	map_btn.text="Карта · M"
	map_view.reset_view()
	refresh()

func toggle_map() -> void:
	map_view.overview=not map_view.overview
	map_btn.text="Вернуться · M" if map_view.overview else "Карта · M"
	map_view.queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	match event.physical_keycode:
		KEY_W,KEY_UP: step(Vector2i.UP)
		KEY_S,KEY_DOWN: step(Vector2i.DOWN)
		KEY_A,KEY_LEFT: step(Vector2i.LEFT)
		KEY_D,KEY_RIGHT: step(Vector2i.RIGHT)
		KEY_M: toggle_map()
		KEY_ESCAPE:
			if map_view.overview: toggle_map()
		_: return
	get_viewport().set_input_as_handled()

func hover_at(p: Vector2i) -> void:
	var id:=display_tile(p)
	if id.is_empty():
		hover_label.text="Неизведанная местность"
		return
	var title: String=TITLES.get(id,id)
	if id in MOUNTAIN_IDS:
		title="Горы" if mountain_family(p)=="mountain" else "Снежные горы"
	hover_label.text="%s  ·  %d, %d" % [title,p.x+1,p.y+1] if id!="void" else "Край мира"

func click_cell(p: Vector2i) -> void:
	var d:=p-player
	if abs(d.x)+abs(d.y)==1: step(d)
	elif p!=player:
		hover_label.text="Выбери соседнюю клетку — каждый шаг является ходом."

func say(title: String,message: String) -> void:
	dialog_head=title
	dialog_text=message
	dialog_title.text=title
	dialogue.text=message
	dialogue.scroll_to_line(0)

func has_item(item: String) -> bool: return item in inventory

func add_item(item: String) -> void:
	if not item.is_empty(): inventory.append(item)

func move_to(cell: Vector2i) -> void:
	grid[player.y][player.x]="cleared"
	player=cell
	grid[cell.y][cell.x]="cleared"
	turn+=1
	reveal_visible()
	if turn>=300 and not has_item("накачанные мышцы"):
		add_item("накачанные мышцы")
		dialog_text+="\n\nСтолько деревьев уже срублено — теперь у меня мощные мышцы!"

func step(dir: Vector2i) -> void:
	if ended or map_view.overview: return
	var now:=Time.get_ticks_msec()
	if now-last_input<120 or map_view.is_walking(): return
	last_input=now
	apply_step(dir)

func apply_step(dir: Vector2i) -> void:
	if ended or abs(dir.x)+abs(dir.y)!=1: return
	facing=dir
	map_view.queue_redraw()
	var cell:=player+dir
	var id:=tile_at(cell)
	if id in IMPASSABLE:
		say("Путь закрыт","ГГ: Я туда не пойду.")
		return
	if id=="knyaz" or id=="knyaginya":
		var ending: Dictionary=rules[id]
		say("Конец баллады",ending.get("fail",""))
		ended=true
		ended_won=true
		refresh()
		return
	if rules.has(id):
		var r: Dictionary=rules[id]
		var req: String=r["require"]
		var permitted:=req.is_empty() or has_item(req)
		if not permitted:
			var message: String=r["fail"]
			if message.is_empty(): message="Пока не хватает: "+req+"."
			say(TITLES.get(id,id),message)
			if r["danger"]:
				ended=true
				ended_won=false
			refresh()
			return
		var msg: String=r["ok"]
		if msg.is_empty(): msg="ГГ: Путь свободен."
		say(TITLES.get(id,id),msg)
		var gain: String=r["gain"]
		var loss: String=r["loss"]
		if not gain.is_empty():
			add_item(gain)
			dialog_text+="\n\nПолучено: "+gain+"."
		if not loss.is_empty():
			inventory.erase(loss)
			dialog_text+="\nПотрачено: "+loss+"."
		if inventory.count("поддержка народа")>=6 and not has_item("полная поддержка народа"):
			for i in range(6): inventory.erase("поддержка народа")
			add_item("полная поддержка народа")
			dialog_text+="\n\nНарод полностью поддерживает тебя!"
		if gain=="задымлённый рассудок":
			for y in range(8,12):
				for x in range(16,20): grid[y][x]="fire"
		if not r["solid"]: move_to(cell)
	else:
		move_to(cell)
	refresh()

func item_icon(item: String) -> Texture2D:
	var id: String=ICONS.get(item,"letter")
	return texture_for("characters","hamster") if id=="hamster" else texture_for("inventory",id)

func current_objective() -> String:
	if ended: return "Баллада завершена. Начни заново, чтобы пройти другим путём." if ended_won else "Путешествие окончено. Начни заново или загрузи сохранение."
	if has_item("полная поддержка народа"): return "Доберись до княжеской крепости."
	if has_item("задымлённый рассудок"): return "Башни повержены. Ищи дорогу к столице."
	if has_item("эльфийский лук"): return "Теперь дружина князя не преграда. Ищи путь к столице."
	if has_item("непонятная руна"): return "Найди эльфов и покажи им руну."
	if has_item("священный хомяк"): return "Реши, какому племени вернуть хомяка."
	if has_item("оберег игромирцев") or has_item("оберег нюшцев"): return "Найди фею своего племени."
	if has_item("свиток колдуна"): return "Свиток поможет убрать валуны. Исследуй мир."
	if has_item("гнилой мозг"): return "Отнеси находку чернокнижнику."
	if has_item("доспехи"): return "Исследуй окрестности, ищи живую воду и пути к столице."
	if has_item("хлебный каравай"): return "Отнеси хлеб кузнецу."
	if has_item("мясо кабана"): return "Найди землепашца."
	return "Доберись до столицы. Начни с разговора с землепашцем и кузнецом."

func refresh() -> void:
	reveal_visible()
	stats.text="Ход %d     •     %s" % [turn, "Баллада окончена" if ended else "В пути"]
	objective.text=current_objective()
	dialog_title.text=dialog_head
	dialogue.text=dialog_text
	for child in inventory_box.get_children():
		inventory_box.remove_child(child)
		child.queue_free()
	var counts: Dictionary={}
	for item in inventory: counts[item]=counts.get(item,0)+1
	for item in counts:
		var row:=HBoxContainer.new()
		row.custom_minimum_size.y=42
		row.add_theme_constant_override("separation",10)
		var icon:=TextureRect.new()
		icon.texture=item_icon(item)
		icon.custom_minimum_size=Vector2(42,42)
		icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(icon)
		var l:=Label.new()
		l.text=item+(" ×%d"%counts[item] if counts[item]>1 else "")
		l.add_theme_font_size_override("font_size",18)
		l.add_theme_color_override("font_color",CREAM)
		l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		row.add_child(l)
		inventory_box.add_child(row)
	for b in movement_buttons: b.disabled=ended
	map_view.queue_redraw()

func save_game() -> void:
	var f:=FileAccess.open(SAVE_PATH,FileAccess.WRITE)
	if f==null:
		say("Сохранение","Не удалось записать сохранение.")
		return
	f.store_string(JSON.stringify(save_state()))
	hover_label.text="Игра сохранена."

func save_state() -> Dictionary:
	return {"grid":grid.duplicate(true),"inventory":inventory.duplicate(),"player":[player.x,player.y],"turn":turn,"ended":ended,"won":ended_won,"dialog_head":dialog_head,"dialog_text":dialog_text,"memory":memory.duplicate(true),"facing":[facing.x,facing.y]}

func restore_state(s: Dictionary) -> void:
	grid=s["grid"].duplicate(true)
	inventory=s["inventory"].duplicate()
	player=Vector2i(int(s["player"][0]),int(s["player"][1]))
	turn=int(s["turn"])
	ended=s["ended"]
	ended_won=s["won"]
	dialog_head=s["dialog_head"]
	dialog_text=s["dialog_text"]
	facing=Vector2i.DOWN
	var saved_facing: Array=s.get("facing",[0,1])
	if saved_facing.size()==2:
		var d:=Vector2i(int(saved_facing[0]),int(saved_facing[1]))
		if abs(d.x)+abs(d.y)==1: facing=d
	clear_memory()
	var saved_memory=s.get("memory",[])
	if saved_memory is Array and saved_memory.size()==height():
		var valid:=true
		for row in saved_memory:
			if not row is Array or row.size()!=width():
				valid=false
				break
		if valid: memory=saved_memory.duplicate(true)
	# Remove the former cemetery church from old saves, including fog memory.
	# Do not touch other churches if the player later edits a different map.
	var p:=FORMER_CEMETERY_CHURCH
	if in_bounds(p) and data["grid"][p.y][p.x]!="church":
		if grid[p.y][p.x]=="church": grid[p.y][p.x]="cleared"
		if memory[p.y][p.x]=="church": memory[p.y][p.x]="cleared"
	reveal_visible()
	map_view.reset_view()
	refresh()

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		hover_label.text="Сохранений пока нет."
		return
	var s=JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not s is Dictionary or not s.has("grid") or not s.has("player"):
		hover_label.text="Сохранение повреждено."
		return
	restore_state(s)
	hover_label.text="Сохранение загружено."

func smoke_test() -> void:
	assert(width()==23 and height()==35)
	assert(player==Vector2i(8,8))
	assert(has_item("топор"))
	# Every character PNG has a continuous idle profile. Grounded characters
	# keep their feet on the same cell, even during animated encounters.
	var idle = WorldView.NpcIdle
	var idle_ids:=0
	for file in DirAccess.get_files_at("res://assets/characters"):
		if file.get_extension()!="png": continue
		var id:=file.get_basename()
		assert(idle.NPC_PROFILES.has(id))
		assert(texture_for("characters",id)!=null)
		var phase: float=idle.phase_for(Vector2i(7,11))
		var p: Vector2=idle.pose_offset(id,Vector2(0.8,0.35),0.0,phase)
		var q: Vector2=idle.pose_offset(id,Vector2(0.8,0.35),0.53,phase)
		assert(p.is_finite() and q.is_finite() and p.distance_to(q)>0.01)
		if id not in idle.FLIGHT:
			for u in [0.0,0.5,1.0]:
				assert(idle.pose_offset(id,Vector2(u,1.0),2.0,phase).length()<0.001)
		idle_ids+=1
	assert(idle_ids==idle.NPC_PROFILES.size())
	assert(idle.phase_for(Vector2i(7,11))!=idle.phase_for(Vector2i(8,11)))
	print("IDLE PROFILES OK: ",idle_ids," characters, continuous motion, grounded feet, independent phases")
	assert(map_view.player_sprite_kind()=="walk")
	assert(cell_visible(Vector2i(11,8)))
	assert(not cell_visible(Vector2i(11,11)))
	assert(remembered_at(Vector2i(11,11))=="")
	assert(remembered_at(Vector2i(8,5))!="")
	# Facing correctly changes for blocked moves as well as successful ones.
	apply_step(Vector2i.DOWN)
	assert(turn==2 and player==Vector2i(8,9))
	assert(facing_name()=="down")
	assert(not cell_visible(Vector2i(8,5)))
	assert(remembered_at(Vector2i(8,5))!="")
	var saved: Dictionary=JSON.parse_string(JSON.stringify(save_state()))
	var previous_memory: Array=memory.duplicate(true)
	reset_game()
	restore_state(saved)
	assert(memory==previous_memory and player==Vector2i(8,9))
	# A remotely changed cell must not change the remembered map until visited.
	var remembered_cell:=Vector2i(8,5)
	var old_tile:=remembered_at(remembered_cell)
	grid[remembered_cell.y][remembered_cell.x]="fire"
	assert(display_tile(remembered_cell)==old_tile)
	grid[remembered_cell.y][remembered_cell.x]=old_tile
	saved.erase("memory")
	restore_state(saved)
	assert(remembered_at(Vector2i(8,5))=="")
	reset_game()
	apply_step(Vector2i.RIGHT)
	assert(facing_name()=="right")
	apply_step(Vector2i.LEFT)
	assert(facing_name()=="left")
	apply_step(Vector2i.UP)
	assert(facing_name()=="up")
	reset_game()
	for dir in ["up","left","right"]:
		assert(texture_for("walk",dir+"/idle")!=null)
		for frame in range(4):
			assert(texture_for("walk",dir+"/"+str(frame))!=null)
	for frame in range(8):
		assert(texture_for("walk",str(frame))!=null)
	# Every original animation frame has a matching armored sprite.
	for dir in ["up","left","right"]:
		assert(texture_for("walk_armored",dir+"/idle").get_size()==Vector2(128,128))
		for frame in range(4):
			assert(texture_for("walk_armored",dir+"/"+str(frame)).get_size()==Vector2(128,128))
	for frame in range(8):
		assert(texture_for("walk_armored",str(frame)).get_size()==Vector2(128,128))
	# Trees stand 1.75 tiles high; their foot cell and sprite base remain unchanged.
	for id in ["pine","oak"]:
		var tall_texture:=texture_for("environment",map_view.world_object_name(id,id))
		assert(tall_texture!=null and tall_texture.get_size()==Vector2(128,256))
		var cell:=Vector2i(2,3)
		var offset: Vector2=map_view.tree_offset(cell)
		var r: Rect2=map_view.world_object_rect(id,Vector2(208,312),96.0,cell)
		assert(r.position==Vector2(208,234)+offset and r.size==Vector2(104,182))
		assert(r.end==Vector2(312,416)+offset)
		assert(offset==map_view.tree_offset(cell))
		assert(absf(offset.x-map_view.tree_offset(cell+Vector2i.DOWN).x)>=34.0)
		assert(absf(offset.x-map_view.tree_offset(cell+Vector2i.UP).x)>=34.0)
		assert(absf(offset.x)<=26.0 and offset.y<=-5.0 and offset.y>=-14.0)
		assert(r.end.y>312.0 and r.end.y<=416.0)
		assert(map_view.world_object_rect("home",Vector2(208,312),96.0,cell)==Rect2(212,316,96,96))
		assert(texture_for("environment",id).get_size()==Vector2(128,128))
	# Farmland is a black-soil tile and a transparent crop 1.25 tiles tall.
	assert(texture_for("terrain","wheat_field").get_size()==Vector2(128,128))
	var fields:=0
	var mountains:=0
	var large_mountains:=0
	var mountain_families: Dictionary={}
	assert(northern_mountain_row==2)
	for y in range(height()):
		for x in range(width()):
			var cell:=Vector2i(x,y)
			if tile_at(cell)=="field":
				assert(floor_for(cell,"field")=="wheat_field")
				var crop:=object_for("field",cell)
				assert(crop[0]=="environment")
				assert(texture_for(crop[0],crop[1]).get_size()==Vector2(128,160))
				var crop_rect: Rect2=map_view.world_object_rect("field",Vector2.ZERO,104.0,cell)
				assert(crop_rect.size==Vector2(104,130) and crop_rect.end==Vector2(104,104))
				fields+=1
			elif tile_at(cell) in MOUNTAIN_IDS:
				var family:=mountain_family(cell)
				var expected: String="mountain_peak" if y==2 else ("mountain_slope" if y<=8 else "mountain")
				assert(family==expected)
				mountain_families[family]=true
				var mountain_tile:=floor_for(cell,tile_at(cell))
				assert(mountain_tile.begins_with(family))
				assert(texture_for("terrain",mountain_tile).get_size()==Vector2(128,128))
				assert(object_for(tile_at(cell),cell).is_empty())
				assert(tile_at(cell) in IMPASSABLE)
				if mountain_tile!=family: large_mountains+=1
				mountains+=1
	assert(fields==4)
	assert(mountains==200 and large_mountains>0 and mountain_families.size()==3)
	# All four pre-Christian burial sprites occur on the original cemetery.
	var grave_types: Dictionary={}
	for y in range(height()):
		for x in range(width()):
			var cell:=Vector2i(x,y)
			if tile_at(cell)=="grave":
				var asset:=object_for("grave",cell)
				grave_types[asset[1]]=true
				assert(texture_for("environment",asset[1]).get_size()==Vector2(128,128))
				assert(floor_for(cell,"grave")=="cemetery_moss")
				assert(floor_for(cell,"cleared")=="cemetery_moss")
				var pair:=grave_pair(cell)
				assert(pair.size()==2 and pair[0]!=pair[1] and pair==grave_pair(cell))
				assert(texture_for("environment",pair[1]).get_size()==Vector2(128,128))
				var back: Rect2=map_view.grave_sprite_rect(Vector2.ZERO,cell,0)
				var front: Rect2=map_view.grave_sprite_rect(Vector2.ZERO,cell,1)
				assert(back.size==Vector2(94,94) and front.size==back.size)
				assert(back.end.y<front.end.y and absf(back.get_center().x-front.get_center().x)>=36.0)
				assert(Rect2(Vector2.ZERO,Vector2(104,104)).has_point(back.get_center()+Vector2(0,36)))
				assert(Rect2(Vector2.ZERO,Vector2(104,104)).has_point(front.get_center()+Vector2(0,36)))
	assert(grave_types.size()==GRAVE_VARIANTS.size())
	assert(texture_for("terrain","cemetery_moss").get_size()==Vector2(128,128))
	assert(floor_for(FORMER_CEMETERY_CHURCH,"cleared")=="cemetery_moss")
	assert(tile_at(FORMER_CEMETERY_CHURCH)=="cleared")
	var old_cemetery:=save_state()
	old_cemetery["grid"][15][5]="church"
	old_cemetery["memory"][15][5]="church"
	restore_state(old_cemetery)
	assert(tile_at(FORMER_CEMETERY_CHURCH)=="cleared")
	assert(remembered_at(FORMER_CEMETERY_CHURCH)=="cleared")
	reset_game()
	# Actual map coordinates, generic rule engine test.
	player=Vector2i(11,4)
	apply_step(Vector2i.UP)
	assert(has_item("мясо кабана"))
	player=Vector2i(11,11)
	apply_step(Vector2i.RIGHT)
	assert(has_item("хлебный каравай") and not has_item("мясо кабана"))
	player=Vector2i(7,6)
	apply_step(Vector2i.LEFT)
	assert(has_item("доспехи") and not has_item("хлебный каравай"))
	assert(map_view.player_sprite_kind()=="walk_armored")
	# Test all idle and walking frame paths in the new outfit, plus the
	# original save format (which already contains the armor item).
	map_view.reset_view()
	for direction in [Vector2i.DOWN,Vector2i.UP,Vector2i.LEFT,Vector2i.RIGHT]:
		facing=direction
		map_view.progress=1.0
		assert(texture_for(map_view.player_sprite_kind(),map_view.player_frame())!=null)
		var frames:=8 if direction==Vector2i.DOWN else 4
		for i in range(frames):
			map_view.progress=(float(i)+0.5)/float(frames)
			assert(texture_for(map_view.player_sprite_kind(),map_view.player_frame())!=null)
	var armored_save: Dictionary=JSON.parse_string(JSON.stringify(save_state()))
	reset_game()
	assert(map_view.player_sprite_kind()=="walk")
	restore_state(armored_save)
	assert(map_view.player_sprite_kind()=="walk_armored" and has_item("доспехи"))
	reset_game()
	player=Vector2i(9,7)
	apply_step(Vector2i.UP)
	assert(ended and not ended_won)
	reset_game()
	add_item("кувшин с живой водой")
	player=Vector2i(7,16)
	apply_step(Vector2i.LEFT)
	assert(has_item("гнилой мозг") and not has_item("кувшин с живой водой"))
	add_item("свиток колдуна")
	player=Vector2i(4,10)
	apply_step(Vector2i.LEFT)
	assert(player==Vector2i(3,10))
	reset_game()
	player=Vector2i(17,4)
	# Direct encounter with one ending.
	apply_step(Vector2i.UP)
	assert(ended and ended_won)
	reset_game()
	var route: Array=JSON.parse_string(FileAccess.get_file_as_string("res://data/test_route.json"))
	var played := 0
	for d in route:
		apply_step(Vector2i(int(d[0]),int(d[1])))
		played+=1
		if ended: break
	assert(ended and ended_won and played==route.size())
	assert(memory.size()==height())
	assert(has_item("полная поддержка народа"))
	assert(has_item("доспехи") and map_view.player_sprite_kind()=="walk_armored")
	print("FULL ROUTE OK: ", played, " moves, turn ", turn, ", prince ending")
	reset_game()
	print("SMOKE TEST OK: map, normal and armored four-direction walk cycles, permanent armor after smith trade and save/load, staggered 1.75-tile trees, dense mossy pre-Christian cemetery, 1.25-tile wheat fields, three mountain climates and 2x2 mountain massifs, fog radius, memory, save migration, movement, trades, lethal encounter, gate, ending")
	get_tree().quit()
