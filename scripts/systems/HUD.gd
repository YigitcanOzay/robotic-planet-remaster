# =============================================================================
# HUD.gd — Üst kaynak sayaçları + alt hız/bina butonları + yerleştirme + yıkım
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
var info_panel: PanelContainer = null
var info_label: Label = null
var demolish_btn: Button = null
const ROBOT_SELECT_RADIUS: float = 24.0  # px, dünya koordinatında

# UI referansları
var resource_label: Label
var speed_label: Label
var status_label: Label

# Yerleştirme durumu
var placing_key: String = ""   # "" ise yerleştirme kapalı

# Yol döşeme modu
var road_mode: bool = false
var road_first_point: Vector2i = Vector2i(-1, -1)  # -1,-1 = henüz ilk nokta seçilmedi

# Alt menüde gösterilecek binalar (v0.8.0'da tam kategorili menüye geçilecek)
const PLACEABLE := ["stone_mine", "iron_mine", "power_mine", "fuel_station", "metal_factory", "storage"]

# =============================================================================
func _ready() -> void:
	game_manager = get_parent()
	building_manager = game_manager.get_node_or_null("BuildingManager")
	unit_manager = game_manager.get_node_or_null("UnitManager")
	map_system = game_manager.get_node_or_null("MapSystem")
	camera = game_manager.get_node_or_null("Camera2D")
	_build_ui()

func _process(_delta: float) -> void:
	_update_resource_label()
	_update_info_panel()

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
	resource_label.add_theme_font_size_override("font_size", 22)
	top.add_child(resource_label)

	# --- Ana menüye dönüş butonu (sağ üst) ---
	var menu_btn = Button.new()
	menu_btn.text = "MENÜ"
	menu_btn.position = Vector2(920, 10)
	menu_btn.custom_minimum_size = Vector2(150, 50)
	menu_btn.add_theme_font_size_override("font_size", 20)
	menu_btn.pressed.connect(_on_menu_pressed)
	add_child(menu_btn)

	# --- Durum etiketi (yerleştirme / yol / ekonomi bilgisi) ---
	status_label = Label.new()
	status_label.position = Vector2(10, 70)
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	add_child(status_label)

	# --- Alt panel: hız + zoom butonları ---
	var bottom = HBoxContainer.new()
	bottom.position = Vector2(10, 1750)
	bottom.add_theme_constant_override("separation", 8)
	add_child(bottom)

	# Hız butonları
	_add_button(bottom, "||", func(): game_manager.toggle_pause())
	_add_button(bottom, "x1", func(): game_manager.set_speed(1.0))
	_add_button(bottom, "x2", func(): game_manager.set_speed(2.0))
	_add_button(bottom, "x4", func(): game_manager.set_speed(4.0))

	# Zoom butonları (pinch mouse ile çalışmadığı için yedek kontrol)
	_add_button(bottom, "Z+", func(): _zoom_camera(1.2))
	_add_button(bottom, "Z-", func(): _zoom_camera(1.0 / 1.2))

	speed_label = Label.new()
	speed_label.text = "  x1  "
	speed_label.add_theme_font_size_override("font_size", 22)
	bottom.add_child(speed_label)

	# Hız değişince etiket güncelle
	if game_manager.has_signal("game_speed_changed"):
		game_manager.game_speed_changed.connect(_on_speed_changed)

	# --- Bina butonları (ikinci sıra) ---
	var build_row = HBoxContainer.new()
	build_row.position = Vector2(10, 1820)
	build_row.add_theme_constant_override("separation", 8)
	add_child(build_row)

	for key in PLACEABLE:
		var data = GameData.get_building(key)
		var label_text = data.get("code", "?")
		_add_build_button(build_row, label_text, key)

	# Yol döşeme butonu
	var road_btn = Button.new()
	road_btn.text = "YOL"
	road_btn.custom_minimum_size = Vector2(90, 70)
	road_btn.add_theme_font_size_override("font_size", 24)
	road_btn.pressed.connect(_toggle_road_mode)
	build_row.add_child(road_btn)

	# Seçim/gezinme modu butonu (yol ve yerleştirmeden vazgeçmek için)
	var select_btn = Button.new()
	select_btn.text = "SEÇ"
	select_btn.custom_minimum_size = Vector2(90, 70)
	select_btn.add_theme_font_size_override("font_size", 24)
	select_btn.pressed.connect(_enter_select_mode)
	build_row.add_child(select_btn)

	# --- Bilgi paneli (sağ üstte, menü butonunun altında; seçim yokken gizli) ---
	info_panel = PanelContainer.new()
	info_panel.position = Vector2(680, 75)
	info_panel.custom_minimum_size = Vector2(390, 220)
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
	info_label.add_theme_font_size_override("font_size", 20)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	panel_vbox.add_child(info_label)

	demolish_btn = Button.new()
	demolish_btn.text = "YIK (İade Al)"
	demolish_btn.custom_minimum_size = Vector2(0, 46)
	demolish_btn.add_theme_font_size_override("font_size", 20)
	demolish_btn.visible = false
	demolish_btn.pressed.connect(_on_demolish_pressed)
	panel_vbox.add_child(demolish_btn)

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

func _add_build_button(parent: Node, text: String, key: String) -> void:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(72, 70)
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(func(): _start_placing(key))
	parent.add_child(b)

# =============================================================================
# YERLEŞTİRME
# =============================================================================

func _enter_select_mode() -> void:
	"""Nötr mod: yol ve yerleştirmeyi kapat, sadece harita gezinme + seçim aktif."""
	placing_key = ""
	road_mode = false
	road_first_point = Vector2i(-1, -1)
	status_label.text = "Seçim modu: binaya/robota dokun, haritada gez"
	get_viewport().gui_release_focus()

func _start_placing(key: String) -> void:
	road_mode = false  # yol modundaysak kapat
	road_first_point = Vector2i(-1, -1)
	var data = GameData.get_building(key)
	var cost: Dictionary = data.get("cost", {})
	get_viewport().gui_release_focus()

	if building_manager and not building_manager.can_afford(0, cost):
		placing_key = ""
		var missing = building_manager.get_missing_resources(0, cost)
		status_label.text = "Yetersiz kaynak (%s) — Eksik: %s" % [
			data.get("name", key), GameData.format_cost(missing)
		]
		return

	placing_key = key
	status_label.text = "Yerleştir: %s (%s) — haritaya dokun" % [
		data.get("name", key), GameData.format_cost(cost)
	]

# =============================================================================
# YOL DÖŞEME
# =============================================================================

func _toggle_road_mode() -> void:
	road_mode = not road_mode
	placing_key = ""  # yerleştirme modunu kapat
	road_first_point = Vector2i(-1, -1)
	get_viewport().gui_release_focus()
	if road_mode:
		status_label.text = "[YOL] Yol modu: 1. noktaya dokun (kapat: tekrar YOL)"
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
		status_label.text = "[YOL] 1. nokta seçildi %s — 2. noktaya dokun" % str(grid)
	else:
		var road_tiles = map_system.find_road_path(road_first_point, grid)
		if road_tiles.is_empty():
			status_label.text = "[YOL] Yol bulunamadı (engellerle çevrili), tekrar dene"
			road_first_point = Vector2i(-1, -1)
			return
		var laid = 0
		for tile in road_tiles:
			if _lay_road_tile(tile):
				laid += 1
		road_mode = false
		road_first_point = Vector2i(-1, -1)
		status_label.text = "[YOL] %d tile döşendi, yol modu kapandı" % laid
		get_viewport().gui_release_focus()

func _lay_road_tile(grid: Vector2i) -> bool:
	"""Tek bir tile'ı ROAD yapar. Bina/HQ üzerine yazmaz. Döşendiyse true."""
	var t = map_system.get_tile(grid)
	if t == MapSystem.TileType.BUILDING or t == MapSystem.TileType.HQ:
		return false
	map_system.set_tile(grid, MapSystem.TileType.ROAD)
	return true

# =============================================================================
# INPUT YÖNLENDİRME
# =============================================================================

func _is_point_on_ui(screen_pos: Vector2) -> bool:
	# Alt kontrol barları (hız/zoom/bina/yol/seç butonları)
	if screen_pos.y >= 1740.0:
		return true
	# Üst bar (kaynak sayacı + menü butonu)
	if screen_pos.y <= 68.0:
		return true
	# Açık bilgi paneli
	if info_panel != null and info_panel.visible:
		if info_panel.get_global_rect().has_point(screen_pos):
			return true
	return false

func _input(event: InputEvent) -> void:
	var touch_pos := Vector2.ZERO
	var is_tap := false
	if event is InputEventScreenTouch and event.pressed:
		touch_pos = event.position
		is_tap = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		touch_pos = event.position
		is_tap = true

	if not is_tap:
		return

	# Dokunma UI elemanı üzerindeyse haritaya/yerleştirmeye geçirme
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
		status_label.text = "Buraya kurulamaz, başka yere dokun"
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
		status_label.text = "Kuruldu: %s (%s)" % [
			data.get("name", placing_key), GameData.format_cost(cost)
		]
		placing_key = ""
	else:
		status_label.text = "Kurulum başarısız"

# =============================================================================
# SEÇİM & YIKIM (bina / robot bilgi paneli)
# =============================================================================

func _try_select_at_screen(screen_pos: Vector2) -> void:
	if camera == null or map_system == null:
		return
	var world = camera.position + (screen_pos - get_viewport().get_visible_rect().size * 0.5) / camera.zoom

	# Önce bina var mı diye bak (grid-hizalı)
	var grid = map_system.world_to_grid(world)
	var b = map_system.get_building_at(grid)
	if b != null:
		_select_building(b)
		return

	# Bina yoksa en yakın robotu ara (serbest pozisyon)
	var nearest = _find_nearest_robot(world)
	if nearest != null:
		_select_robot(nearest)
		return

	# Hiçbiri değilse seçimi temizle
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
	selected_building = b
	selected_robot = null
	info_panel.visible = true
	if demolish_btn != null:
		demolish_btn.visible = (b.owner_player == 0 and b.building_key != "hq")

func _select_robot(r: Robot) -> void:
	selected_robot = r
	selected_building = null
	info_panel.visible = true
	if demolish_btn != null:
		demolish_btn.visible = false

func _clear_selection() -> void:
	selected_building = null
	selected_robot = null
	info_panel.visible = false
	if demolish_btn != null:
		demolish_btn.visible = false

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

func _format_building_info(b: Building) -> String:
	var lines: Array = []
	lines.append("[Bina] %s" % b.building_data.get("name", b.building_key))
	lines.append("HP: %.0f / %.0f" % [b.hp, b.max_hp])
	lines.append("Durum: %s" % _building_status_text(b))
	if b.produces != "":
		lines.append("Üretim: %s" % b.produces)
		lines.append("Verimlilik: %d%%" % int(b.efficiency * 100))
		lines.append("Çıkış bin: %d / %d dolu" % [b.count_output_filled(), b.max_output_slots])
	elif b.max_input_slots > 0:
		lines.append("Depo bin: %d / %d dolu" % [b.count_input_filled(), b.max_input_slots])
	if not b.inputs_needed.is_empty():
		lines.append("Girdi bin: %d / %d dolu" % [b.count_input_filled(), b.max_input_slots])
		var needs: Array = []
		for k in b.inputs_needed:
			needs.append(k)
		lines.append("Gereken: %s" % ", ".join(needs))
	var cost: Dictionary = b.building_data.get("cost", {})
	if not cost.is_empty():
		lines.append("Maliyet: %s" % GameData.format_cost(cost))
	return "\n".join(lines)

func _format_robot_info(r: Robot) -> String:
	var lines: Array = []
	var type_name = r.robot_data.get("name", r.robot_type)
	lines.append("[Robot] %s" % type_name)
	if r.is_blocked:
		lines.append("Durum: Yol yok, bekliyor")
	else:
		lines.append("Durum: %s" % _robot_state_text(r.state))
	if r.robot_type != "build":
		if r.has_cargo():
			lines.append("Taşıyor: %s" % r.get_cargo_type())
		else:
			lines.append("Taşıyor: (boş)")
	return "\n".join(lines)

func _building_status_text(b: Building) -> String:
	if b.is_constructed:
		return "Aktif"
	if b.construction_started:
		return "İnşa ediliyor (%d%%)" % int(b.build_progress * 100)
	return "İşçi bekleniyor"

func _robot_state_text(state: int) -> String:
	match state:
		Robot.State.IDLE: return "Boşta"
		Robot.State.MOVING_TO_PICKUP: return "Kaynağa gidiyor"
		Robot.State.PICKING_UP: return "Kaynak alıyor"
		Robot.State.MOVING_TO_DROPOFF: return "Teslimata gidiyor"
		Robot.State.DROPPING_OFF: return "Teslim ediyor"
		Robot.State.MOVING_TO_CONSTRUCT: return "İnşaat alanına gidiyor"
		Robot.State.CONSTRUCTING: return "İnşa ediyor"
		_: return "?"

# =============================================================================
# GÜNCELLEME
# =============================================================================

func _update_resource_label() -> void:
	if building_manager == null:
		return
	var totals = building_manager.count_resources(0)
	if totals.is_empty():
		resource_label.text = "Kaynak yok"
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
