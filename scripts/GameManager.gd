# =============================================================================
# GameManager.gd — Ana koordinatör
# Sahnenin root node'u bu scripti alır.
# =============================================================================

extends Node

signal game_started
signal game_paused
signal game_resumed
signal game_speed_changed(multiplier: float)
signal player_won
signal player_lost

@export var map_width:     int = 56
@export var map_height:    int = 56
@export var map_seed:      int = 0
@export var current_level: int = 1

var map_system:       MapSystem       = null
var building_manager: BuildingManager = null
var unit_manager:     UnitManager     = null

enum GameState { LOADING, PLAYING, PAUSED, WON, LOST }
var state: GameState = GameState.LOADING

var speed_multiplier: float = 1.0
const SPEED_OPTIONS: Array[float] = [0.0, 1.0, 2.0, 4.0]
var speed_index: int = 1

var game_time: float = 0.0

# =============================================================================
func _ready() -> void:
	_find_systems()
	_init_map()
	_spawn_starters()
	state = GameState.PLAYING
	emit_signal("game_started")
	print("Robotic Planet Remaster — v%s başladı" % GameData.VERSION)

func _find_systems() -> void:
	map_system       = get_node_or_null("MapSystem")
	building_manager = get_node_or_null("BuildingManager")
	unit_manager     = get_node_or_null("UnitManager")

	if building_manager and map_system:
		building_manager.map_system = map_system
	if unit_manager and building_manager:
		unit_manager.building_manager = building_manager
		unit_manager.connect_building_signals()
	if unit_manager and map_system:
		unit_manager.map_system = map_system

func _init_map() -> void:
	if map_system == null: return
	map_system.initialize(map_width, map_height, map_seed)

	# Başlangıç üs bölgesini temiz düz çimen yap (engeller başlangıcı boğmasın)
	for x in range(4, 13):
		for y in range(3, 11):
			map_system.set_tile(Vector2i(x, y), MapSystem.TileType.GRASS)

	# AI HQ alanını temizle
	var ai_hq_pos = Vector2i(map_width - 6, map_height - 6)
	map_system.set_tile(ai_hq_pos, MapSystem.TileType.GRASS)

	# HQ'ları yerleştir
	building_manager.place_building("hq", Vector2i(5, 5), 0)
	building_manager.place_building("hq", ai_hq_pos, 1)

	# Başlangıç kaynak stoğu (HQ'da)
	building_manager.init_starting_resources(0, GameData.STARTING_RESOURCES)
	building_manager.init_starting_resources(1, GameData.STARTING_RESOURCES)

	# Kesintisiz ana yol omurgası (HQ'dan başlayarak hiçbir bina tarafından bölünmez)
	_lay_road_line(Vector2i(6, 5), Vector2i(11, 5))   # HQ doğu ana yol
	_lay_road_line(Vector2i(8, 5), Vector2i(8, 9))    # güney kolu

	# Başlangıç doğal kaynak yatakları (oyuncunun tüm zinciri kurabilmesi için)
	map_system.set_deposit(Vector2i(6, 3), "stone")
	map_system.set_deposit(Vector2i(7, 3), "stone")
	map_system.set_deposit(Vector2i(10, 3), "iron")
	map_system.set_deposit(Vector2i(11, 3), "iron")
	map_system.set_deposit(Vector2i(12, 4), "crystal")
	map_system.set_deposit(Vector2i(13, 4), "crystal")
	map_system.set_deposit(Vector2i(6, 9), "power")
	map_system.set_deposit(Vector2i(6, 10), "power")
	map_system.set_deposit(Vector2i(12, 8), "water")
	map_system.set_deposit(Vector2i(12, 9), "water")
	map_system.set_deposit(Vector2i(13, 8), "water")
	map_system.set_deposit(Vector2i(13, 9), "water")

	# Başlangıç binaları (yolun hemen KENARINDA — yolu asla kesmez!)
	_place_starter("stone_mine", Vector2i(7, 4))   # (7,5) yoluna bitişik, taş yatağının yanında
	_place_starter("iron_mine",  Vector2i(10, 4))  # (10,5) yoluna bitişik, demir yatağının yanında
	_place_starter("storage",    Vector2i(11, 6))  # (11,5) yoluna bitişik Base Station (Depo)

	# Kamera sınırlarını harita boyutuna göre ayarla
	var cam = get_node_or_null("Camera2D")
	if cam and cam.has_method("set_map_bounds"):
		cam.set_map_bounds(map_width * MapSystem.TILE_SIZE, map_height * MapSystem.TILE_SIZE)

	# Kamerayı başlangıç üssüne getir
	if cam:
		cam.position = map_system.grid_to_world(Vector2i(8, 7))

func _place_starter(key: String, pos: Vector2i) -> void:
	map_system.set_tile(pos, MapSystem.TileType.GRASS)
	var b = building_manager.place_building(key, pos, 0, false)
	if b != null:
		b.complete_construction()

func _lay_road_line(from: Vector2i, to: Vector2i) -> void:
	if from.x == to.x:
		var y0 = min(from.y, to.y)
		var y1 = max(from.y, to.y)
		for y in range(y0, y1 + 1):
			_set_road_tile(Vector2i(from.x, y))
	elif from.y == to.y:
		var x0 = min(from.x, to.x)
		var x1 = max(from.x, to.x)
		for x in range(x0, x1 + 1):
			_set_road_tile(Vector2i(x, from.y))
	else:
		push_warning("_lay_road_line: sadece düz çizgi destekler (from=%s to=%s)" % [from, to])

func _set_road_tile(pos: Vector2i) -> void:
	var t = map_system.get_tile(pos)
	if t == MapSystem.TileType.BUILDING or t == MapSystem.TileType.HQ:
		return
	map_system.set_tile(pos, MapSystem.TileType.ROAD)

func _spawn_starters() -> void:
	if unit_manager == null or map_system == null: return
	# Seviyeye göre HQ başlangıç robot filosu (fazlası yalnızca Robot Factory ile üretilir)
	var hq_world = map_system.grid_to_world(Vector2i(5, 5))
	var fleet: Dictionary = GameData.get_starting_fleet(current_level)
	for rtype in fleet:
		var count: int = int(fleet[rtype])
		for _i in range(count):
			unit_manager.spawn_robot(rtype, hq_world, 0)

# =============================================================================
func _process(delta: float) -> void:
	if state != GameState.PLAYING: return
	var scaled = delta * speed_multiplier
	game_time += scaled
	if building_manager: building_manager.update(scaled)
	if unit_manager:     unit_manager.update(scaled)
	_check_win()

func _check_win() -> void:
	if building_manager == null: return
	if building_manager.get_player_hq() == null: _end(false)
	elif building_manager.get_ai_hq()   == null: _end(true)

func _end(won: bool) -> void:
	if state in [GameState.WON, GameState.LOST]: return
	state = GameState.WON if won else GameState.LOST
	emit_signal("player_won" if won else "player_lost")

# =============================================================================
# HIZ KONTROLÜ
# =============================================================================

func toggle_pause() -> void:
	if state == GameState.PLAYING:
		state = GameState.PAUSED
		speed_multiplier = 0.0
		emit_signal("game_paused")
		emit_signal("game_speed_changed", 0.0)
	elif state == GameState.PAUSED:
		state = GameState.PLAYING
		speed_multiplier = SPEED_OPTIONS[speed_index]
		emit_signal("game_resumed")
		emit_signal("game_speed_changed", speed_multiplier)

func cycle_speed() -> void:
	if state == GameState.PAUSED: return
	speed_index = (speed_index % (SPEED_OPTIONS.size() - 1)) + 1
	speed_multiplier = SPEED_OPTIONS[speed_index]
	emit_signal("game_speed_changed", speed_multiplier)

func set_speed(m: float) -> void:
	if m <= 0.0:
		if state == GameState.PLAYING:
			toggle_pause()
		return
	var idx := SPEED_OPTIONS.find(m)
	if idx > 0:
		speed_index = idx
	if state == GameState.PAUSED:
		state = GameState.PLAYING
		emit_signal("game_resumed")
	speed_multiplier = m
	emit_signal("game_speed_changed", m)

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed): return
	match event.keycode:
		KEY_SPACE: toggle_pause()
		KEY_1:     set_speed(1.0)
		KEY_2:     set_speed(2.0)
		KEY_4:     set_speed(4.0)
