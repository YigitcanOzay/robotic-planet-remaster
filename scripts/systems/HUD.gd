# =============================================================================
# HUD.gd — Üst kaynak barı + sekmeli Bina Menüsü + Robot Factory Sipariş Paneli
# CanvasLayer node'una bağlanır.
# =============================================================================

extends CanvasLayer

var game_manager: Node = null
var building_manager: BuildingManager = null
var unit_manager: UnitManager = null
var map_system: MapSystem = null
var camera: Camera2D = null

# Seçim durumu
var selected_building: Building = null
var selected_robot: Robot = null
var selected_deposit_tile: Vector2i = Vector2i(-1, -1)
var info_panel: PanelContainer = null
var info_label: Label = null
var demolish_btn: Button = null
var robot_order_box: VBoxContainer = null
var robot_order_count_labels: Dictionary = {}
const ROBOT_SELECT_RADIUS: float = 26.0

# Bina menüsü (sekmeli modal)
var build_menu_panel: PanelContainer = null
var build_menu_grid: GridContainer = null
var tab_buttons: Dictionary = {}
var active_tab_id: String = "resources"

# UI referansları
var resource_label: Label
var speed_label: Label
var status_label: Label
var level_label: Label

# Yerleştirme durumu
var placing_key: String = ""

# Yol döşeme modu (A → B, kullanıcı çıkana kadar açık kalır)
var road_mode: bool = false
var road_first_point: Vector2i = Vector2i(-1, -1)

# Android'de tek dokunuşun hem ScreenTouch hem MouseButton üretmesini engellemek için
var _last_touch_ms: int = -1000

# =============================================================================
func _ready() -> void:
	game_manager     = get_parent()
	building_manager = game_manager.get_node_or_null("BuildingManager")
	unit_manager     = game_manager.get_node_or_null("UnitManager")
	map_system       = game_manager.get_node_or_null("MapSystem")
	camera           = game_manager.get_node_or_null("Camera2D")
	_build_ui()

func _process(_delta: float) -> void:
	_update_resource_label()
	_update_info_panel()

func _get_current_level() -> int:
	if game_manager and "current_level" in game_manager:
		return int(game_manager.current_level)
	return 1

# =============================================================================
# UI OLUŞTUR
# =============================================================================

func _build_ui() -> void:
	# --- Üst kaynak paneli ---
	var top = PanelContainer.new()
	top.position = Vector2(10, 10)
	top.custom_minimum_size = Vector2(890, 50)
	add_child(top)
	resource_label = Label.new()
	resource_label.text = "Kaynaklar yükleniyor..."
	resource_label.add_theme_font_size_override("font_size", 21)
	top.add_child(resource_label)

	# --- Ana menüye dönüş butonu (sağ üst) ---
	var menu_btn = Button.new()
	menu_btn.text = "MENÜ"
	menu_btn.position = Vector2(920, 10)
	menu_btn.custom_minimum_size = Vector2(150, 50)
	menu_btn.add_theme_font_size_override("font_size", 20)
	menu_btn.pressed.connect(_on_menu_pressed)
	add_child(menu_btn)

	# --- Durum etiketi ---
	status_label = Label.new()
	status_label.position = Vector2(10, 70)
	status_label.custom_minimum_size = Vector2(640, 40)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	status_label.add_theme_font_size_override("font_size", 20)
	status_label.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	add_child(status_label)

	# --- Alt panel 1. sıra: hız + zoom ---
	var bottom = HBoxContainer.new()
	bottom.position = Vector2(10, 1748)
	bottom.add_theme_constant_override("separation", 8)
	add_child(bottom)

	_add_button(bottom, "||", func(): game_manager.toggle_pause())
	_add_button(bottom, "x1", func(): game_manager.set_speed(1.0))
	_add_button(bottom, "x2", func(): game_manager.set_speed(2.0))
	_add_button(bottom, "x4", func(): game_manager.set_speed(4.0))
	_add_button(bottom, "Z+", func(): _zoom_camera(1.2))
	_add_button(bottom, "Z-", func(): _zoom_camera(1.0 / 1.2))

	speed_label = Label.new()
	speed_label.text = "  x1  "
	speed_label.add_theme_font_size_override("font_size", 22)
	bottom.add_child(speed_label)

	if game_manager.has_signal("game_speed_changed"):
		game_manager.game_speed_changed.connect(_on_speed_changed)

	# --- Alt panel 2. sıra: BİNA KUR + YOL + SEÇ ---
	var action_row = HBoxContainer.new()
	action_row.position = Vector2(10, 1820)
	action_row.add_theme_constant_override("separation", 12)
	add_child(action_row)

	var build_menu_btn = Button.new()
	build_menu_btn.text = "BİNA KUR"
	build_menu_btn.custom_minimum_size = Vector2(200, 74)
	build_menu_btn.add_theme_font_size_override("font_size", 24)
	build_menu_btn.pressed.connect(_toggle_build_menu)
	action_row.add_child(build_menu_btn)

	var road_btn = Button.new()
	road_btn.text = "YOL"
	road_btn.custom_minimum_size = Vector2(140, 74)
	road_btn.add_theme_font_size_override("font_size", 24)
	road_btn.pressed.connect(_toggle_road_mode)
	action_row.add_child(road_btn)

	var select_btn = Button.new()
	select_btn.text = "SEÇ"
	select_btn.custom_minimum_size = Vector2(140, 74)
	select_btn.add_theme_font_size_override("font_size", 24)
	select_btn.pressed.connect(_enter_select_mode)
	action_row.add_child(select_btn)

	level_label = Label.new()
	level_label.text = "  Seviye %d" % _get_current_level()
	level_label.add_theme_font_size_override("font_size", 22)
	level_label.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	action_row.add_child(level_label)

	# --- Bilgi paneli (sağ üstte, menü butonunun altında) ---
	info_panel = PanelContainer.new()
	info_panel.position = Vector2(650, 75)
	info_panel.custom_minimum_size = Vector2(420, 220)
	info_panel.visible = false
	add_child(info_panel)

	var panel_vbox = VBoxContainer.new()
	panel_vbox.add_theme_constant_override("separation", 6)
	info_panel.add_child(panel_vbox)

	var close_btn = Button.new()
	close_btn.text = "X Kapat"
	close_btn.custom_minimum_size = Vector2(0, 42)
	close_btn.add_theme_font_size_override("font_size", 20)
	close_btn.pressed.connect(func():
		_clear_selection()
		get_viewport().gui_release_focus()
	)
	panel_vbox.add_child(close_btn)

	info_label = Label.new()
	info_label.text = ""
	info_label.add_theme_font_size_override("font_size", 18)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	panel_vbox.add_child(info_label)

	# --- Robot Factory Üretim Siparişi Kutusu (sadece Robot Factory seçiliyken görünür) ---
	robot_order_box = VBoxContainer.new()
	robot_order_box.add_theme_constant_override("separation", 4)
	robot_order_box.visible = false
	panel_vbox.add_child(robot_order_box)
	_build_robot_order_controls()

	demolish_btn = Button.new()
	demolish_btn.text = "YIK (İade Al)"
	demolish_btn.custom_minimum_size = Vector2(0, 46)
	demolish_btn.add_theme_font_size_override("font_size", 20)
	demolish_btn.visible = false
	demolish_btn.pressed.connect(_on_demolish_pressed)
	panel_vbox.add_child(demolish_btn)

	# --- Sekmeli Bina Menüsü (Modal) ---
	_build_construction_menu()

func _build_robot_order_controls() -> void:
	var header = Label.new()
	header.text = "--- ROBOT SİPARİŞLERİ (1 Ch + 1 M) ---"
	header.add_theme_font_size_override("font_size", 17)
	header.add_theme_color_override("font_color", Color(0.55, 0.90, 1.0))
	robot_order_box.add_child(header)

	var current_lvl: int = _get_current_level()
	for rtype in GameData.PRODUCIBLE_ROBOTS:
		var rdata: Dictionary = GameData.get_robot(rtype)
		var unlock_lvl: int = int(rdata.get("unlock_level", 1))
		var unlocked: bool = unlock_lvl <= current_lvl

		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		robot_order_box.add_child(row)

		var name_lbl = Label.new()
		var rname: String = rdata.get("name", rtype)
		if unlocked:
			name_lbl.text = rname
		else:
			name_lbl.text = "%s (Lv.%d)" % [rname, unlock_lvl]
			name_lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.60))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 17)
		row.add_child(name_lbl)

		var minus_btn = Button.new()
		minus_btn.text = "-"
		minus_btn.custom_minimum_size = Vector2(46, 38)
		minus_btn.disabled = not unlocked
		minus_btn.add_theme_font_size_override("font_size", 20)
		minus_btn.pressed.connect(func(): _change_robot_order(rtype, -1))
		row.add_child(minus_btn)

		var cnt_lbl = Label.new()
		cnt_lbl.text = "0"
		cnt_lbl.custom_minimum_size = Vector2(36, 0)
		cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cnt_lbl.add_theme_font_size_override("font_size", 18)
		row.add_child(cnt_lbl)
		robot_order_count_labels[rtype] = cnt_lbl

		var plus_btn = Button.new()
		plus_btn.text = "+"
		plus_btn.custom_minimum_size = Vector2(46, 38)
		plus_btn.disabled = not unlocked
		plus_btn.add_theme_font_size_override("font_size", 20)
		plus_btn.pressed.connect(func(): _change_robot_order(rtype, 1))
		row.add_child(plus_btn)

func _change_robot_order(robot_type: String, delta_amount: int) -> void:
	get_viewport().gui_release_focus()
	if selected_building == null or not is_instance_valid(selected_building):
		return
	if not selected_building.is_robot_factory or not selected_building.is_constructed:
		return
	selected_building.add_robot_order(robot_type, delta_amount)

func _build_construction_menu() -> void:
	build_menu_panel = PanelContainer.new()
	build_menu_panel.position = Vector2(40, 200)
	build_menu_panel.custom_minimum_size = Vector2(1000, 1420)
	build_menu_panel.visible = false
	add_child(build_menu_panel)

	var root_vbox = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 14)
	build_menu_panel.add_child(root_vbox)

	var header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root_vbox.add_child(header)

	var title = Label.new()
	title.text = "İNŞA EDİLECEK BİNAYI SEÇ (Seviye %d)" % _get_current_level()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 26)
	header.add_child(title)

	var close_menu_btn = Button.new()
	close_menu_btn.text = "X Kapat"
	close_menu_btn.custom_minimum_size = Vector2(140, 56)
	close_menu_btn.add_theme_font_size_override("font_size", 22)
	close_menu_btn.pressed.connect(func():
		build_menu_panel.visible = false
		get_viewport().gui_release_focus()
	)
	header.add_child(close_menu_btn)

	var tabs_hbox = HBoxContainer.new()
	tabs_hbox.add_theme_constant_override("separation", 10)
	root_vbox.add_child(tabs_hbox)

	for tab in GameData.BUILDING_TABS:
		var tab_id: String = tab["id"]
		var tab_btn = Button.new()
		tab_btn.text = tab["title"]
		tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_btn.custom_minimum_size = Vector2(0, 62)
		tab_btn.add_theme_font_size_override("font_size", 24)
		tab_btn.pressed.connect(func(): _select_build_tab(tab_id))
		tabs_hbox.add_child(tab_btn)
		tab_buttons[tab_id] = tab_btn

	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(960, 1200)
	root_vbox.add_child(scroll)

	build_menu_grid = GridContainer.new()
	build_menu_grid.columns = 2
	build_menu_grid.add_theme_constant_override("h_separation", 14)
	build_menu_grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(build_menu_grid)

func _toggle_build_menu() -> void:
	get_viewport().gui_release_focus()
	if build_menu_panel.visible:
		build_menu_panel.visible = false
		return
	road_mode = false
	road_first_point = Vector2i(-1, -1)
	if map_system:
		map_system.set_road_marker(Vector2i(-1, -1))
	placing_key = ""
	_select_build_tab(active_tab_id)
	build_menu_panel.visible = true

func _select_build_tab(tab_id: String) -> void:
	active_tab_id = tab_id
	get_viewport().gui_release_focus()

	for tid in tab_buttons:
		var btn: Button = tab_buttons[tid]
		btn.modulate = Color(1.0, 1.0, 1.0) if tid == tab_id else Color(0.65, 0.65, 0.72)

	for child in build_menu_grid.get_children():
		child.queue_free()

	var current_lvl: int = _get_current_level()
	var selected_tab: Dictionary = {}
	for t in GameData.BUILDING_TABS:
		if t["id"] == tab_id:
			selected_tab = t
			break
	if selected_tab.is_empty():
		return

	for key in selected_tab["keys"]:
		var data: Dictionary = GameData.get_building(key)
		if data.is_empty():
			continue
		_add_building_menu_card(key, data, current_lvl)

func _add_building_menu_card(key: String, data: Dictionary, current_lvl: int) -> void:
	var unlock_lvl: int = int(data.get("unlock_level", 1))
	var unlocked: bool = unlock_lvl <= current_lvl
	var cost: Dictionary = data.get("cost", {})
	var affordable: bool = true
	if building_manager != null:
		affordable = building_manager.can_afford(0, cost)

	var card = Button.new()
	card.custom_minimum_size = Vector2(465, 165)
	card.disabled = not unlocked
	card.alignment = HORIZONTAL_ALIGNMENT_LEFT

	var code: String = data.get("code", "?")
	var b_name: String = data.get("name", key)
	var cost_txt: String = GameData.format_cost(cost)
	var detail_txt: String = ""
	var produces: String = data.get("produces", "")
	var inputs: Dictionary = data.get("inputs", {})
	if key == "robot_factory":
		detail_txt = "1 Ch + 1 M -> Robot üretir"
	elif key == "charging_station":
		detail_txt = "Robot pilini hızlı şarj eder"
	elif not inputs.is_empty():
		var in_parts: Array = []
		for k in inputs:
			in_parts.append(GameData.RESOURCES.get(k, {}).get("code", k))
		var out_code = GameData.RESOURCES.get(produces, {}).get("code", produces)
		detail_txt = "%s -> %s (%s)" % ["+".join(in_parts), out_code, produces]
	elif produces == "tech":
		detail_txt = "Teknoloji araştırması"
	elif produces != "":
		detail_txt = "Drill Robot madeni: %s" % produces
	else:
		detail_txt = "Kaynak deposu (%d slot)" % int(data.get("input_slots", 0))

	if not unlocked:
		card.text = "[%s] %s\nKİLİTLİ — Seviye %d\nMaliyet: %s" % [code, b_name, unlock_lvl, cost_txt]
		card.modulate = Color(0.55, 0.55, 0.60)
	elif not affordable:
		card.text = "[%s] %s\n%s\nMaliyet: %s (Yetersiz)" % [code, b_name, detail_txt, cost_txt]
		card.modulate = Color(1.0, 0.72, 0.72)
		card.pressed.connect(func():
			build_menu_panel.visible = false
			_start_placing(key)
		)
	else:
		card.text = "[%s] %s\n%s\nMaliyet: %s" % [code, b_name, detail_txt, cost_txt]
		card.pressed.connect(func():
			build_menu_panel.visible = false
			_start_placing(key)
		)

	card.add_theme_font_size_override("font_size", 19)
	build_menu_grid.add_child(card)

# =============================================================================
func _on_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")

func _zoom_camera(factor: float) -> void:
	if camera and camera.has_method("zoom_by"):
		camera.zoom_by(factor)
	get_viewport().gui_release_focus()

func _add_button(parent: Node, text: String, callback: Callable) -> void:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(72, 60)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(func():
		callback.call()
		get_viewport().gui_release_focus()
	)
	parent.add_child(b)

# =============================================================================
# YERLEŞTİRME
# =============================================================================

func _enter_select_mode() -> void:
	placing_key = ""
	road_mode = false
	road_first_point = Vector2i(-1, -1)
	if map_system:
		map_system.set_road_marker(Vector2i(-1, -1))
	build_menu_panel.visible = false
	status_label.text = "Seçim modu: binaya/robota dokun, haritada gez"
	get_viewport().gui_release_focus()

func _start_placing(key: String) -> void:
	road_mode = false
	road_first_point = Vector2i(-1, -1)
	if map_system:
		map_system.set_road_marker(Vector2i(-1, -1))
	var data = GameData.get_building(key)
	var cost: Dictionary = data.get("cost", {})
	get_viewport().gui_release_focus()

	if int(data.get("unlock_level", 1)) > _get_current_level():
		placing_key = ""
		status_label.text = "%s henüz kilitli (Seviye %d)" % [data.get("name", key), int(data.get("unlock_level", 1))]
		return

	if building_manager and not building_manager.can_afford(0, cost):
		placing_key = ""
		var missing = building_manager.get_missing_resources(0, cost)
		status_label.text = "Yetersiz kaynak (%s) — Eksik: %s" % [
			data.get("name", key), GameData.format_cost(missing)
		]
		return

	placing_key = key
	status_label.text = "Yerleştir: %s (%s) — boş çimene dokun (iptal: SEÇ)" % [
		data.get("name", key), GameData.format_cost(cost)
	]

# =============================================================================
# YOL DÖŞEME (A → B, ana yol ağına bağlı, çıkılana kadar açık kalır)
# =============================================================================

func _toggle_road_mode() -> void:
	road_mode = not road_mode
	placing_key = ""
	build_menu_panel.visible = false
	road_first_point = Vector2i(-1, -1)
	if map_system:
		map_system.set_road_marker(Vector2i(-1, -1))
	get_viewport().gui_release_focus()
	if road_mode:
		status_label.text = "[YOL] A noktasına dokun (mevcut yola/HQ'ya bağlı olmalı)"
	else:
		status_label.text = "Yol modu kapalı"

func _handle_road_tap(screen_pos: Vector2) -> void:
	if camera == null or map_system == null:
		return
	var world = camera.position + (screen_pos - get_viewport().get_visible_rect().size * 0.5) / camera.zoom
	var grid = map_system.world_to_grid(world)

	if not map_system._in_bounds(grid):
		status_label.text = "[YOL] Harita dışı, tekrar dokun"
		return

	if road_first_point == Vector2i(-1, -1):
		road_first_point = grid
		map_system.set_road_marker(grid)
		status_label.text = "[YOL] A seçildi %s — şimdi B noktasına dokun" % str(grid)
		return

	var a_connected: bool = map_system.is_touching_road_or_hq(road_first_point)
	var b_connected: bool = map_system.is_touching_road_or_hq(grid)
	if not a_connected and not b_connected:
		status_label.text = "[YOL] Ana yol ağına bağlı değil! Mevcut yoldan/HQ'dan başla veya oraya bağla."
		road_first_point = Vector2i(-1, -1)
		map_system.set_road_marker(Vector2i(-1, -1))
		return

	var road_tiles = map_system.find_road_path(road_first_point, grid)
	if road_tiles.is_empty():
		status_label.text = "[YOL] Yol bulunamadı (engellerle çevrili), yeni A noktası seç"
		road_first_point = Vector2i(-1, -1)
		map_system.set_road_marker(Vector2i(-1, -1))
		return

	var laid = 0
	for tile in road_tiles:
		if _lay_road_tile(tile):
			laid += 1

	road_first_point = Vector2i(-1, -1)
	map_system.set_road_marker(Vector2i(-1, -1))
	status_label.text = "[YOL] %d kare döşendi — yeni A noktası seç (çıkış: SEÇ/YOL)" % laid
	get_viewport().gui_release_focus()

func _lay_road_tile(grid: Vector2i) -> bool:
	var t = map_system.get_tile(grid)
	if t in [MapSystem.TileType.BUILDING, MapSystem.TileType.HQ, MapSystem.TileType.WATER, MapSystem.TileType.FOREST, MapSystem.TileType.ROCK]:
		return false
	if map_system.deposit_grid[grid.x][grid.y] != "":
		return false
	if t == MapSystem.TileType.ROAD:
		return false
	map_system.set_tile(grid, MapSystem.TileType.ROAD)
	return true

# =============================================================================
# INPUT YÖNLENDİRME (Android çift dokunuş korumalı)
# =============================================================================

func _is_point_on_ui(screen_pos: Vector2) -> bool:
	if build_menu_panel != null and build_menu_panel.visible:
		return true
	if screen_pos.y >= 1740.0:
		return true
	if screen_pos.y <= 68.0:
		return true
	if info_panel != null and info_panel.visible:
		if info_panel.get_global_rect().has_point(screen_pos):
			return true
	return false

func _input(event: InputEvent) -> void:
	var touch_pos := Vector2.ZERO
	var is_tap := false

	if event is InputEventScreenTouch and event.pressed:
		_last_touch_ms = Time.get_ticks_msec()
		touch_pos = event.position
		is_tap = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_ms < 250:
			return
		touch_pos = event.position
		is_tap = true

	if not is_tap:
		return

	if _is_point_on_ui(touch_pos):
		return

	if road_mode:
		_handle_road_tap(touch_pos)
		get_viewport().set_input_as_handled()
		return

	if placing_key != "":
		_try_place_at_screen(touch_pos)
		get_viewport().set_input_as_handled()
		return

	_try_select_at_screen(touch_pos)

func _try_place_at_screen(screen_pos: Vector2) -> void:
	if camera == null or map_system == null or building_manager == null:
		return
	var world = camera.position + (screen_pos - get_viewport().get_visible_rect().size * 0.5) / camera.zoom
	var grid = map_system.world_to_grid(world)

	if not building_manager.can_place(placing_key, grid):
		status_label.text = "Buraya kurulamaz (orman/engebe/maden yatağı/yol üstü), boş çimene dokun"
		return

	var data = GameData.get_building(placing_key)
	var cost: Dictionary = data.get("cost", {})
	if not building_manager.can_afford(0, cost):
		var missing = building_manager.get_missing_resources(0, cost)
		status_label.text = "Yetersiz kaynak! Eksik: %s" % GameData.format_cost(missing)
		placing_key = ""
		return

	var placed = building_manager.place_building(placing_key, grid, 0, true)
	if placed != null:
		var msg := "Şantiye kuruldu: %s (%s)" % [data.get("name", placing_key), GameData.format_cost(cost)]
		if not building_manager.is_connected_to_hq(placed):
			msg += " — Yol bağla!"
		elif placed.is_mine and not placed.has_nearby_deposit:
			msg += " (Uyarı: yakında uygun maden yok!)"
		status_label.text = msg
		placing_key = ""
	else:
		status_label.text = "Kurulum başarısız"

# =============================================================================
# SEÇİM & YIKIM
# =============================================================================

func _try_select_at_screen(screen_pos: Vector2) -> void:
	if camera == null or map_system == null:
		return
	var world = camera.position + (screen_pos - get_viewport().get_visible_rect().size * 0.5) / camera.zoom

	var grid = map_system.world_to_grid(world)
	var b = map_system.get_building_at(grid)
	if b != null:
		_select_building(b)
		return

	var nearest = _find_nearest_robot(world)
	if nearest != null:
		_select_robot(nearest)
		return

	if map_system.get_deposit(grid) != "":
		_select_deposit(grid)
		return

	_clear_selection()

func _find_nearest_robot(world_pos: Vector2) -> Robot:
	if unit_manager == null:
		return null
	var best: Robot = null
	var best_dist = ROBOT_SELECT_RADIUS
	for r in unit_manager.robots:
		if not is_instance_valid(r):
			continue
		var d = r.global_position.distance_to(world_pos)
		if d < best_dist:
			best_dist = d
			best = r
	return best

func _select_building(b: Building) -> void:
	selected_building     = b
	selected_robot        = null
	selected_deposit_tile = Vector2i(-1, -1)
	info_panel.visible    = true
	if demolish_btn != null:
		demolish_btn.visible = (b.owner_player == 0 and b.building_key != "hq")
	if robot_order_box != null:
		robot_order_box.visible = (b.owner_player == 0 and b.is_robot_factory and b.is_constructed)

func _select_robot(r: Robot) -> void:
	selected_robot        = r
	selected_building     = null
	selected_deposit_tile = Vector2i(-1, -1)
	info_panel.visible    = true
	if demolish_btn != null:
		demolish_btn.visible = false
	if robot_order_box != null:
		robot_order_box.visible = false

func _select_deposit(grid: Vector2i) -> void:
	selected_deposit_tile = grid
	selected_building     = null
	selected_robot        = null
	info_panel.visible    = true
	if demolish_btn != null:
		demolish_btn.visible = false
	if robot_order_box != null:
		robot_order_box.visible = false

func _clear_selection() -> void:
	selected_building     = null
	selected_robot        = null
	selected_deposit_tile = Vector2i(-1, -1)
	info_panel.visible    = false
	if demolish_btn != null:
		demolish_btn.visible = false
	if robot_order_box != null:
		robot_order_box.visible = false

func _on_demolish_pressed() -> void:
	if selected_building == null or not is_instance_valid(selected_building):
		_clear_selection()
		return
	if building_manager == null:
		return
	var b_name: String = selected_building.building_data.get("name", selected_building.building_key)
	var refund: Dictionary = building_manager.demolish_building(selected_building)
	_clear_selection()
	get_viewport().gui_release_focus()
	if refund.is_empty():
		status_label.text = "Yıkıldı: %s" % b_name
	else:
		status_label.text = "Yıkıldı: %s (İade: %s)" % [b_name, GameData.format_cost(refund)]

func _update_info_panel() -> void:
	if selected_building != null:
		if not is_instance_valid(selected_building):
			_clear_selection()
			return
		info_label.text = _format_building_info(selected_building)
		if robot_order_box != null:
			var show_orders: bool = (selected_building.owner_player == 0 and selected_building.is_robot_factory and selected_building.is_constructed)
			robot_order_box.visible = show_orders
			if show_orders:
				for rtype in robot_order_count_labels:
					var lbl: Label = robot_order_count_labels[rtype]
					lbl.text = str(selected_building.get_robot_order(rtype))
		if demolish_btn != null and demolish_btn.visible:
			var pct: int = int(round(float(selected_building.building_data.get("destruction_return", 0.33)) * 100.0))
			if not selected_building.is_constructed and not selected_building.construction_started:
				pct = 100
			demolish_btn.text = "YIK (%%%d İade)" % pct
	elif selected_robot != null:
		if not is_instance_valid(selected_robot):
			_clear_selection()
			return
		info_label.text = _format_robot_info(selected_robot)
	elif selected_deposit_tile != Vector2i(-1, -1):
		if map_system == null or map_system.get_deposit(selected_deposit_tile) == "":
			_clear_selection()
			return
		info_label.text = _format_deposit_info(selected_deposit_tile)

func _format_deposit_info(grid: Vector2i) -> String:
	var res_type: String = map_system.get_deposit(grid)
	var amt: int = map_system.get_deposit_amount(grid)
	var rname: String = GameData.RESOURCES.get(res_type, {}).get("name", res_type)
	var code: String  = GameData.RESOURCES.get(res_type, {}).get("code", "?")
	var lines: Array = []
	lines.append("[Maden Yatağı] %s (%s)" % [rname, code])
	lines.append("Kalan Rezerv: %d birim" % amt)
	lines.append("Tükenince yeni kaynağa maden kur.")
	return "\n".join(lines)

func _format_building_info(b: Building) -> String:
	var lines: Array = []
	lines.append("[Bina] %s" % b.building_data.get("name", b.building_key))
	lines.append("HP: %.0f / %.0f" % [b.hp, b.max_hp])
	lines.append("Durum: %s" % _building_status_text(b))

	if not b.is_constructed and not b.all_materials_delivered():
		lines.append("Malzeme: %s" % b.format_material_progress())

	if b.building_key == "hq":
		if building_manager != null:
			var used: int = building_manager.get_hq_used_space(b.owner_player)
			var cap: int  = BuildingManager.HQ_STORAGE_CAPACITY
			lines.append("--- HQ DEPO (%d / %d) ---" % [used, cap])
			lines.append(building_manager.format_hq_stock(b.owner_player))
			if used >= cap:
				lines.append("(HQ dolu -> Base Station kullanılıyor)")
		if unit_manager != null:
			var fleet = unit_manager.get_fleet_summary(b.owner_player)
			lines.append("--- ROBOT FİLOSU ---")
			for rtype in GameData.PRODUCIBLE_ROBOTS:
				if rtype in fleet:
					var rname = GameData.get_robot(rtype).get("name", rtype)
					var info = fleet[rtype]
					lines.append("%s: %d (boşta: %d)" % [rname, info["total"], info["idle"]])
	elif b.is_robot_factory and b.is_constructed:
		lines.append("Inbound: %s" % b.format_input_breakdown())
		lines.append("Kuyrukta sipariş: %d" % b.get_total_robot_orders())
	elif b.is_base_station and b.is_constructed:
		lines.append("--- BASE DEPO (%d / %d) ---" % [b.count_input_filled(), b.max_input_slots])
		lines.append(b.format_input_breakdown())
		if building_manager != null and building_manager.has_hq_space(b.owner_player):
			lines.append("(HQ dolunca taşanlar buraya gelir)")
	else:
		if b.produces != "" and b.produces != "robot":
			lines.append("Üretim: %s" % b.produces)
			if b.is_constructed:
				lines.append("Çıkış bin: %d / %d dolu" % [b.count_output_filled(), b.max_output_slots])
		if not b.inputs_needed.is_empty():
			lines.append("Reçete: %s" % b.format_recipe())
			lines.append("Inbound: %s" % b.format_input_breakdown())

	var cost: Dictionary = b.building_data.get("cost", {})
	if not cost.is_empty():
		lines.append("Maliyet: %s" % GameData.format_cost(cost))
	return "\n".join(lines)

func _format_robot_info(r: Robot) -> String:
	var lines: Array = []
	var type_name = r.robot_data.get("name", r.robot_type)
	lines.append("[Robot] %s" % type_name)
	lines.append("Şarj: %d%%" % int(round(r.battery)))
	if r.is_blocked:
		lines.append("Durum: Yol yok, bekliyor")
	else:
		lines.append("Durum: %s" % _robot_state_text(r.state))
	if r.has_cargo():
		lines.append("Taşıyor: %s" % r.get_cargo_type())
	elif r.robot_type in ["transporter", "heavy_transporter", "miner"]:
		lines.append("Taşıyor: (boş)")
	return "\n".join(lines)

func _building_status_text(b: Building) -> String:
	if not b.is_constructed:
		if building_manager != null and not building_manager.is_connected_to_hq(b):
			return "Yol bağlantısı bekleniyor"
		if not b.all_materials_delivered():
			return "HQ'dan malzeme taşınıyor"
		if b.construction_started:
			return "İnşa ediliyor (%d%%)" % int(b.build_progress * 100)
		return "Build Robot bekleniyor"

	if b.building_key == "hq":
		if building_manager != null and not building_manager.has_hq_space(b.owner_player):
			return "Ana Üs (Depo Dolu)"
		return "Ana Üs (Aktif)"
	if b.is_charging_station:
		return "Aktif (Hızlı robot şarjı)"
	if b.is_base_station:
		return "Aktif (Ek kaynak deposu)"
	if b.is_robot_factory:
		if b.get_total_robot_orders() <= 0:
			return "Hazır (Aşağıdan sipariş ekle)"
		if not b._has_inputs():
			return "Microchip + Metal bekleniyor"
		var pct: int = int(clamp(b.time_in_cycle_ms / max(b.production_cycle_ms, 1.0), 0.0, 1.0) * 100.0)
		return "Robot üretiliyor (%d%%)" % pct
	if b.is_mine:
		if building_manager != null and not building_manager.is_connected_to_hq(b):
			return "Yol bağlantısı yok"
		if not b.has_nearby_deposit:
			return "Maden yok/tükendi! Yıkınca Drill Robot HQ'ya döner"
		if b.assigned_miner == null or not is_instance_valid(b.assigned_miner):
			return "Boşta Drill Robot yok (Robot Factory ile üret!)"
		return "Aktif (Drill Robot çalışıyor)"
	if not b.inputs_needed.is_empty():
		if not b._has_inputs():
			var missing_in: Array = []
			for rtype in b.inputs_needed:
				if b.count_input_of_type(rtype) < int(b.inputs_needed[rtype]):
					missing_in.append(GameData.RESOURCES.get(rtype, {}).get("code", rtype))
			return "Girdi bekleniyor: %s" % ", ".join(missing_in)
		if b.count_output_filled() >= b.max_output_slots:
			return "Çıkış dolu (Taşıyıcı bekleniyor)"
		return "Üretiyor"
	return "Aktif"

func _robot_state_text(state: int) -> String:
	match state:
		Robot.State.IDLE:                       return "Ana binada bekliyor"
		Robot.State.RETURNING_TO_HQ:            return "Ana binaya dönüyor"
		Robot.State.MOVING_TO_CHARGE:           return "Şarj istasyonuna gidiyor"
		Robot.State.CHARGING:                   return "Şarj oluyor"
		Robot.State.MOVING_TO_PICKUP:           return "Kaynağa gidiyor"
		Robot.State.PICKING_UP:                 return "Kaynak alıyor"
		Robot.State.MOVING_TO_DROPOFF:          return "Depoya/fabrikaya taşıyor"
		Robot.State.DROPPING_OFF:               return "Teslim ediyor"
		Robot.State.MOVING_TO_HQ_FOR_MATERIAL:  return "HQ'dan inşaat malzemesi almaya gidiyor"
		Robot.State.MOVING_TO_DELIVER_MATERIAL: return "Şantiyeye malzeme taşıyor"
		Robot.State.MOVING_TO_HQ_FOR_SUPPLY:    return "Depodan fabrika girdisi almaya gidiyor"
		Robot.State.MOVING_TO_DELIVER_SUPPLY:   return "Fabrikaya hammadde taşıyor"
		Robot.State.MOVING_TO_CONSTRUCT:        return "Şantiyeye gidiyor"
		Robot.State.CONSTRUCTING:               return "İnşa ediyor"
		Robot.State.MOVING_TO_MINE_BUILDING:    return "Maden istasyonuna gidiyor"
		Robot.State.MOVING_TO_DEPOSIT:          return "Maden yatağına gidiyor"
		Robot.State.MINING:                     return "Maden kazıyor"
		Robot.State.RETURNING_TO_MINE_BUILDING: return "Madeni istasyona götürüyor"
		Robot.State.WAITING_IN_MINE:            return "Maden istasyonunda bekliyor"
		_: return "?"

# =============================================================================
# GÜNCELLEME
# =============================================================================

func _update_resource_label() -> void:
	if building_manager == null:
		return
	var totals = building_manager.count_resources(0)
	if totals.is_empty():
		resource_label.text = "HQ Stoğu boş"
		return
	var parts: Array = []
	for res_type in GameData.RESOURCES:
		if res_type in totals and totals[res_type] > 0:
			var code = GameData.RESOURCES[res_type].get("code", "?")
			parts.append("%s:%d" % [code, totals[res_type]])
	resource_label.text = "  ".join(parts)

func _on_speed_changed(mult: float) -> void:
	if mult <= 0.0:
		speed_label.text = "  DUR  "
	else:
		speed_label.text = "  x%d  " % int(mult)
