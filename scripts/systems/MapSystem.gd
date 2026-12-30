# =============================================================================
# MapSystem.gd — Grid, doğal maden yatakları, yol ağı ve A* pathfinding
# =============================================================================

class_name MapSystem
extends Node2D

const TILE_SIZE: int = 32

enum TileType { GRASS, FOREST, WATER, HILL, ROCK, ROAD, BUILDING, HQ }

const WALKABLE: Array = [TileType.ROAD]  # yol şartı: robotlar sadece ROAD üzerinde yürür
const ROAD_BLOCKERS: Array = [TileType.FOREST, TileType.WATER, TileType.ROCK, TileType.BUILDING, TileType.HQ]

var map_width:  int = 56
var map_height: int = 56
var rng_seed:   int = 0

var grid:          Array = []
var building_grid: Array = []
var deposit_grid:  Array = []  # "" veya kaynak türü ("stone", "iron", "power", "yellow_crystal")

# Yol döşeme modu için 1. nokta görsel işareti
var road_marker_tile: Vector2i = Vector2i(-1, -1)

signal tile_changed(pos: Vector2i, new_type: int)

# =============================================================================
func initialize(w: int, h: int, seed: int = 0) -> void:
	map_width  = w
	map_height = h
	rng_seed   = seed
	_generate()
	queue_redraw()

func _generate() -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = rng_seed if rng_seed != 0 else randi()
	grid          = []
	building_grid = []
	deposit_grid  = []
	for x in range(map_width):
		grid.append([])
		building_grid.append([])
		deposit_grid.append([])
		for y in range(map_height):
			var t = TileType.GRASS
			var r = rng.randf()
			if   r < 0.09: t = TileType.FOREST
			elif r < 0.14: t = TileType.HILL
			elif r < 0.16: t = TileType.ROCK
			if x == 0 or y == 0 or x == map_width - 1 or y == map_height - 1:
				t = TileType.WATER
			grid[x].append(t)
			building_grid[x].append(null)
			deposit_grid[x].append("")

	# Doğal kaynak yatakları dağıt (harita geneline küçük kümeler hâlinde)
	_generate_deposits(rng)

func _generate_deposits(rng: RandomNumberGenerator) -> void:
	var deposit_counts := {
		"stone":          18,
		"iron":           16,
		"crystal":        14,
		"power":          12,
		"yellow_crystal": 8,
	}
	for res_type in deposit_counts:
		var clusters: int = deposit_counts[res_type]
		for _c in range(clusters):
			var cx = rng.randi_range(3, map_width - 4)
			var cy = rng.randi_range(3, map_height - 4)
			var cluster_size = rng.randi_range(2, 4)
			for _i in range(cluster_size):
				var ox = cx + rng.randi_range(-1, 1)
				var oy = cy + rng.randi_range(-1, 1)
				var pos = Vector2i(ox, oy)
				if _in_bounds(pos) and grid[ox][oy] == TileType.GRASS and deposit_grid[ox][oy] == "":
					deposit_grid[ox][oy] = res_type

	# Küçük doğal su göletleri
	for _p in range(6):
		var px = rng.randi_range(4, map_width - 5)
		var py = rng.randi_range(4, map_height - 5)
		for dx in range(2):
			for dy in range(2):
				var pos = Vector2i(px + dx, py + dy)
				if _in_bounds(pos):
					grid[pos.x][pos.y] = TileType.WATER
					deposit_grid[pos.x][pos.y] = ""

func set_deposit(pos: Vector2i, res_type: String) -> void:
	if not _in_bounds(pos): return
	if res_type == "water":
		grid[pos.x][pos.y] = TileType.WATER
		deposit_grid[pos.x][pos.y] = ""
	else:
		grid[pos.x][pos.y] = TileType.GRASS
		deposit_grid[pos.x][pos.y] = res_type
	queue_redraw()

func get_deposit(pos: Vector2i) -> String:
	if not _in_bounds(pos): return ""
	if grid[pos.x][pos.y] == TileType.WATER:
		return "water"
	if deposit_grid[pos.x][pos.y] != "":
		return deposit_grid[pos.x][pos.y]
	if grid[pos.x][pos.y] == TileType.ROCK:
		return "stone"
	return ""

func find_nearest_deposit(center: Vector2i, res_type: String, radius: int = 4) -> Vector2i:
	"""Verilen merkezin radius kare çevresindeki en yakın uygun kaynak yatağını döner.
	Bulunamazsa Vector2i(-1, -1) döner."""
	var best_pos := Vector2i(-1, -1)
	var best_dist := 999999
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			if dx == 0 and dy == 0:
				continue
			var p := Vector2i(center.x + dx, center.y + dy)
			if not _in_bounds(p):
				continue
			if building_grid[p.x][p.y] != null:
				continue
			if get_deposit(p) == res_type:
				var d = abs(dx) + abs(dy)
				if d < best_dist:
					best_dist = d
					best_pos = p
	return best_pos

func set_road_marker(pos: Vector2i) -> void:
	road_marker_tile = pos
	queue_redraw()

func _draw() -> void:
	var colors := {
		TileType.GRASS:    Color(0.28, 0.52, 0.22),
		TileType.FOREST:   Color(0.10, 0.34, 0.12),
		TileType.WATER:    Color(0.12, 0.34, 0.72),
		TileType.HILL:     Color(0.56, 0.46, 0.28),
		TileType.ROCK:     Color(0.45, 0.45, 0.48),
		TileType.ROAD:     Color(0.24, 0.25, 0.28),
		TileType.BUILDING: Color(0.28, 0.52, 0.22),
		TileType.HQ:       Color(0.28, 0.52, 0.22),
	}
	var font := ThemeDB.fallback_font
	for x in range(map_width):
		for y in range(map_height):
			var t = grid[x][y]
			var rect = Rect2(Vector2(x, y) * TILE_SIZE, Vector2(TILE_SIZE - 1, TILE_SIZE - 1))
			draw_rect(rect, colors.get(t, Color.MAGENTA))

			# Yol üzerinde şerit çizgisi (görünürlük için)
			if t == TileType.ROAD:
				var c = Vector2(x, y) * TILE_SIZE + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
				draw_rect(Rect2(c - Vector2(3, 1.5), Vector2(6, 3)), Color(0.85, 0.75, 0.25, 0.75))

			# Doğal kaynak yataklarını belirgin çiz
			var dep: String = deposit_grid[x][y]
			if dep != "" and t == TileType.GRASS:
				var col = GameData.resource_color(dep)
				var center = Vector2(x, y) * TILE_SIZE + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
				draw_circle(center + Vector2(-5, 3), 5.0, col.darkened(0.2))
				draw_circle(center + Vector2(4, 2), 4.5, col)
				draw_circle(center + Vector2(0, -4), 4.0, col.lightened(0.2))
				var code: String = GameData.RESOURCES.get(dep, {}).get("code", "")
				if code != "":
					draw_string(font, center + Vector2(-4, 4), code,
						HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color.BLACK)

	# Yol modu 1. nokta vurgusu
	if _in_bounds(road_marker_tile):
		var mrect = Rect2(Vector2(road_marker_tile.x, road_marker_tile.y) * TILE_SIZE, Vector2(TILE_SIZE, TILE_SIZE))
		draw_rect(mrect, Color(1.0, 0.9, 0.2, 0.30))
		draw_rect(mrect, Color(1.0, 0.9, 0.2), false, 3.0)

# --- Koordinat ---
func world_to_grid(w: Vector2) -> Vector2i:
	return Vector2i(int(floor(w.x / TILE_SIZE)), int(floor(w.y / TILE_SIZE)))

func grid_to_world(g: Vector2i) -> Vector2:
	return Vector2(g.x * TILE_SIZE + TILE_SIZE * 0.5,
	               g.y * TILE_SIZE + TILE_SIZE * 0.5)

# --- Tile sorgu ---
func get_tile(pos: Vector2i) -> TileType:
	if not _in_bounds(pos): return TileType.WATER
	return grid[pos.x][pos.y] as TileType

func is_walkable(pos: Vector2i) -> bool:
	return get_tile(pos) in WALKABLE

func get_speed_multiplier(pos: Vector2i) -> float:
	match get_tile(pos):
		TileType.ROAD: return 1.0
		_: return 0.75

func is_buildable(pos: Vector2i) -> bool:
	"""Bina sadece düz çimen (GRASS) üzerine ve kaynak yatağı olmayan boş karoya kurulabilir.
	Orman (ağaç), tepe (engebe), kaya, su, yol veya mevcut bina üzerine kurulamaz."""
	if not _in_bounds(pos): return false
	if get_tile(pos) != TileType.GRASS: return false
	if deposit_grid[pos.x][pos.y] != "": return false
	if building_grid[pos.x][pos.y] != null: return false
	return true

func is_touching_road_or_hq(pos: Vector2i) -> bool:
	"""Karo doğrudan ROAD/HQ üzerinde mi veya 4 komşusundan biri ROAD/HQ mu?"""
	if not _in_bounds(pos): return false
	var t = get_tile(pos)
	if t == TileType.ROAD or t == TileType.HQ:
		return true
	for nb in _neighbors(pos):
		if not _in_bounds(nb): continue
		var nt = get_tile(nb)
		if nt == TileType.ROAD or nt == TileType.HQ:
			return true
	return false

func find_nearest_road_tile(from_pos: Vector2i, max_radius: int = 8) -> Vector2i:
	"""Yol dışında kalan bir robotun (örn. maden yatağından dönen) en yakın yol karesini bulması için."""
	if is_walkable(from_pos):
		return from_pos
	var best := Vector2i(-1, -1)
	var best_dist := 999999
	for dx in range(-max_radius, max_radius + 1):
		for dy in range(-max_radius, max_radius + 1):
			var p := Vector2i(from_pos.x + dx, from_pos.y + dy)
			if not _in_bounds(p): continue
			if is_walkable(p):
				var d = abs(dx) + abs(dy)
				if d < best_dist:
					best_dist = d
					best = p
	return best

func _in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < map_width and pos.y >= 0 and pos.y < map_height

# --- Tile değiştir ---
func set_tile(pos: Vector2i, t: TileType) -> void:
	if not _in_bounds(pos): return
	grid[pos.x][pos.y] = t
	if t == TileType.ROAD or t == TileType.BUILDING or t == TileType.HQ:
		deposit_grid[pos.x][pos.y] = ""
	emit_signal("tile_changed", pos, t)
	queue_redraw()

func place_building_tiles(pos: Vector2i, building: Building) -> void:
	var t := TileType.HQ if building.building_key == "hq" else TileType.BUILDING
	set_tile(pos, t)
	building_grid[pos.x][pos.y] = building

func remove_building_tiles(pos: Vector2i) -> void:
	set_tile(pos, TileType.GRASS)
	building_grid[pos.x][pos.y] = null

func get_building_at(pos: Vector2i) -> Building:
	if not _in_bounds(pos): return null
	return building_grid[pos.x][pos.y]

# --- A* (Robot yol ağı hareketi) ---
func find_path(start: Vector2i, goal: Vector2i) -> PackedVector2Array:
	if start == goal:
		return PackedVector2Array([grid_to_world(start)])

	var open_set := [start]
	var came_from := {}
	var g := {start: 0}
	var f := {start: _h(start, goal)}

	while not open_set.is_empty():
		var cur: Vector2i = _lowest_f(open_set, f)
		if cur == goal:
			return _reconstruct(came_from, cur)
		open_set.erase(cur)
		for nb in _neighbors(cur):
			# Hedefin kendisi bina/HQ olsa bile ulaşmaya izin ver.
			# Ara duraklar sadece ROAD olmak zorunda.
			if nb != goal and not is_walkable(nb): continue
			var tg: int = g.get(cur, 9999) + 1
			if tg < g.get(nb, 9999):
				came_from[nb] = cur
				g[nb] = tg
				f[nb] = tg + _h(nb, goal)
				if nb not in open_set: open_set.append(nb)

	return PackedVector2Array()

func has_road_path(start: Vector2i, goal: Vector2i) -> bool:
	return not find_path(start, goal).is_empty()

func _h(a: Vector2i, b: Vector2i) -> int:
	return abs(a.x - b.x) + abs(a.y - b.y)

func _lowest_f(open_set: Array, f: Dictionary) -> Vector2i:
	var best: Vector2i = open_set[0]
	for n in open_set:
		if f.get(n, 9999) < f.get(best, 9999): best = n
	return best

func _neighbors(p: Vector2i) -> Array:
	return [Vector2i(p.x + 1, p.y), Vector2i(p.x - 1, p.y),
	        Vector2i(p.x, p.y + 1), Vector2i(p.x, p.y - 1)]

func _reconstruct(came_from: Dictionary, cur: Vector2i) -> PackedVector2Array:
	var path: Array[Vector2i] = [cur]
	while cur in came_from:
		cur = came_from[cur]
		path.push_front(cur)
	var result := PackedVector2Array()
	for p in path: result.append(grid_to_world(p))
	return result

# =============================================================================
# YOL DÖŞEME PATHFINDING (robot hareketinden AYRI)
# Doğal engelleri (orman/su/kaya) ve mevcut binaları etrafından dolaşır.
# =============================================================================

func find_road_path(start: Vector2i, goal: Vector2i) -> Array:
	"""İki nokta arası, engelleri ve binaları etrafından dolaşan tile listesi döner."""
	if start == goal:
		return [start]
	if not _in_bounds(start) or not _in_bounds(goal):
		return []

	var open_set := [start]
	var came_from := {}
	var g := {start: 0}
	var f := {start: _h(start, goal)}

	while not open_set.is_empty():
		var cur: Vector2i = _lowest_f(open_set, f)
		if cur == goal:
			return _reconstruct_grid(came_from, cur)
		open_set.erase(cur)
		for nb in _neighbors(cur):
			if not _in_bounds(nb): continue
			# Hedef hariç, engel ve bina karolarından geçme (yolu bölmemek için)
			if nb != goal and get_tile(nb) in ROAD_BLOCKERS: continue
			# Kaynak yataklarının üzerinden geçme (maden yatağını yok etmemek için)
			if nb != goal and deposit_grid[nb.x][nb.y] != "": continue
			var tg: int = g.get(cur, 9999) + 1
			if tg < g.get(nb, 9999):
				came_from[nb] = cur
				g[nb] = tg
				f[nb] = tg + _h(nb, goal)
				if nb not in open_set: open_set.append(nb)

	return []

func _reconstruct_grid(came_from: Dictionary, cur: Vector2i) -> Array:
	var path: Array[Vector2i] = [cur]
	while cur in came_from:
		cur = came_from[cur]
		path.push_front(cur)
	return path
