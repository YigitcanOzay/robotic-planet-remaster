# =============================================================================
# UnitManager.gd — Robot üretimi, görev atama, madenci atama ve HQ dönüşü
# =============================================================================

class_name UnitManager
extends Node

signal robot_spawned(robot: Robot)

var map_system: MapSystem             = null
var building_manager: BuildingManager = null

var robots: Array[Robot] = []
var _task_timer: float   = 0.0
const TASK_INTERVAL: float = 0.5

const WORKER_TYPES: Array[String] = ["build"]

func connect_building_signals() -> void:
	if building_manager and not building_manager.building_placed.is_connected(_on_building_placed):
		building_manager.building_placed.connect(_on_building_placed)
	if building_manager and not building_manager.building_completed.is_connected(_on_building_completed):
		building_manager.building_completed.connect(_on_building_completed)

# =============================================================================
func update(delta: float) -> void:
	for r in robots:
		if is_instance_valid(r):
			r.update(delta)
	_task_timer += delta
	if _task_timer >= TASK_INTERVAL:
		_task_timer = 0.0
		_assign_miners_to_mines()
		_assign_tasks()

func spawn_robot(robot_type: String, world_pos: Vector2, player: int) -> Robot:
	var r              = Robot.new()
	r.robot_type       = robot_type
	r.owner_player     = player
	r.global_position  = world_pos
	r.map_system       = map_system
	r.building_manager = building_manager
	get_parent().add_child(r)
	robots.append(r)
	emit_signal("robot_spawned", r)
	return r

# =============================================================================
# MADEN BİNALARINA MADENCİ (MINING) ROBOT ATAMA
# =============================================================================

func _on_building_completed(building: Building) -> void:
	if building != null and is_instance_valid(building) and building.is_mine:
		_try_dispatch_miner_for_mine(building)

func _assign_miners_to_mines() -> void:
	if building_manager == null or map_system == null:
		return
	for player in [0, 1]:
		var mines = building_manager.get_mines_needing_miner(player)
		for mine in mines:
			_try_dispatch_miner_for_mine(mine)

func _try_dispatch_miner_for_mine(mine: Building) -> void:
	if building_manager == null or map_system == null:
		return
	var hq = building_manager.get_hq_for_player(mine.owner_player)
	if hq == null:
		return
	# Maden HQ'ya yol ile bağlı değilse madenci çıkamaz
	if not map_system.has_road_path(hq.grid_position, mine.grid_position):
		return

	# Önce HQ'da bekleyen boşta bir madenci robot var mı bak
	var idle_miner: Robot = null
	for r in robots:
		if not is_instance_valid(r): continue
		if r.owner_player != mine.owner_player: continue
		if r.robot_type != "miner": continue
		if not r.is_idle(): continue
		idle_miner = r
		break

	# Boşta madenci yoksa HQ'dan yeni bir madenci robot çıkar
	if idle_miner == null:
		idle_miner = spawn_robot("miner", hq.global_position, mine.owner_player)

	idle_miner.assign_mine_building(mine)

# =============================================================================
# GENEL GÖREV ATAMA & ANA BİNAYA DÖNÜŞ
# =============================================================================

func _assign_tasks() -> void:
	if building_manager == null or map_system == null:
		return
	for r in robots:
		if not is_instance_valid(r) or not r.is_idle():
			continue

		var hq = building_manager.get_hq_for_player(r.owner_player)

		# 1) Build robotu: malzemeleri tamamlanmış & yol bağlantılı inşaatlara git
		if r.robot_type in WORKER_TYPES:
			if not _assign_construct_if_needed(r):
				if hq != null and not r.is_at_hq(hq):
					r.return_to_hq(hq)
			continue

		# 2) Madenci robot boşta kaldıysa HQ'ya dönüp beklesin
		if r.robot_type == "miner":
			if hq != null and not r.is_at_hq(hq):
				r.return_to_hq(hq)
			continue

		# 3) Scout (ileriki aşama)
		if r.robot_type == "scout":
			if hq != null and not r.is_at_hq(hq):
				r.return_to_hq(hq)
			continue

		# 4) Transporter / Heavy Transporter
		if r.has_cargo():
			if not _assign_delivery(r):
				if hq != null and not r.is_at_hq(hq):
					r.return_to_hq(hq)
		else:
			# Öncelik A: Şantiye malzeme teslimatı (HQ → Şantiye)
			if _assign_material_delivery(r, hq):
				continue
			# Öncelik B: Maden/fabrika çıktısını topla
			if _assign_pickup(r):
				continue
			# İşi bitti → Ana Binaya (HQ) dönüp bekle
			if hq != null and not r.is_at_hq(hq):
				r.return_to_hq(hq)

func _assign_construct_if_needed(worker: Robot) -> bool:
	var waiting = building_manager.get_buildings_awaiting_worker(worker.owner_player)
	if waiting.is_empty():
		return false
	var start_grid = map_system.world_to_grid(worker.global_position)
	var nearest: Building = null
	var best_dist = INF
	for b in waiting:
		if not map_system.has_road_path(start_grid, b.grid_position):
			continue
		var d = b.global_position.distance_to(worker.global_position)
		if d < best_dist:
			best_dist = d
			nearest = b
	if nearest != null:
		return worker.assign_construct_task(nearest)
	return false

func _assign_material_delivery(r: Robot, hq: Building) -> bool:
	if hq == null:
		return false
	var sites = building_manager.get_buildings_needing_materials(r.owner_player)
	if sites.is_empty():
		return false
	var r_grid = map_system.world_to_grid(r.global_position)
	if not r.is_at_hq(hq) and not map_system.has_road_path(r_grid, hq.grid_position):
		return false

	for site in sites:
		if not map_system.has_road_path(hq.grid_position, site.grid_position):
			continue
		var res_type = site.get_next_pending_material()
		if res_type != "":
			if r.assign_material_delivery_task(hq, site, res_type):
				return true
	return false

func _assign_pickup(r: Robot) -> bool:
	var outputs = building_manager.get_buildings_with_output(r.owner_player)
	if outputs.is_empty():
		return false
	var r_grid = map_system.world_to_grid(r.global_position)
	var hq = building_manager.get_hq_for_player(r.owner_player)
	var best_b: Building = null
	var best_bin: int    = -1
	var best_dist        = INF

	for entry in outputs:
		var b: Building = entry["building"]
		var bin: int    = entry["bin"]
		if not map_system.has_road_path(r_grid, b.grid_position):
			continue
		# Maden/fabrika HQ'ya veya en az bir hedefe yolla bağlı olmalı
		if hq != null and not map_system.has_road_path(b.grid_position, hq.grid_position):
			continue
		var d = b.global_position.distance_to(r.global_position)
		if d < best_dist:
			best_dist = d
			best_b    = b
			best_bin  = bin

	if best_b == null or best_bin == -1:
		return false
	return r.assign_pickup_task(best_b, best_bin)

func _assign_delivery(r: Robot) -> bool:
	var ctype = r.get_cargo_type()
	if ctype == "":
		return false
	var r_grid = map_system.world_to_grid(r.global_position)

	# 1) Önce bu kaynağı girdi olarak bekleyen ulaşılabilir bir Fabrika var mı?
	var factories = building_manager.get_buildings_needing_input(ctype)
	var nearest_factory: Building = null
	var best_dist = INF
	for b in factories:
		if b.owner_player != r.owner_player: continue
		if not map_system.has_road_path(r_grid, b.grid_position): continue
		var d = b.global_position.distance_to(r.global_position)
		if d < best_dist:
			best_dist = d
			nearest_factory = b
	if nearest_factory != null:
		return r.assign_delivery_task(nearest_factory)

	# 2) Fabrika yoksa Ana Binaya (HQ) taşı (yollar vasıtasıyla ana stoğa)
	var hq = building_manager.get_hq_for_player(r.owner_player)
	if hq != null and map_system.has_road_path(r_grid, hq.grid_position):
		return r.assign_delivery_task(hq)

	# 3) HQ'ya yol yoksa ulaşılabilir bir Storage'a bırak
	var storages = building_manager.get_storages_with_space(r.owner_player)
	for s in storages:
		if map_system.has_road_path(r_grid, s.grid_position):
			return r.assign_delivery_task(s)

	return false

# =============================================================================
func _on_building_placed(building: Building) -> void:
	if building == null or not is_instance_valid(building):
		return
	if building.is_constructed:
		if building.is_mine:
			_try_dispatch_miner_for_mine(building)
		return
	# Malzeme gerektirmiyorsa hemen worker dene
	if building.all_materials_delivered():
		_try_assign_worker(building)

func _try_assign_worker(building: Building) -> void:
	if map_system == null:
		return
	for r in robots:
		if not is_instance_valid(r): continue
		if r.owner_player != building.owner_player: continue
		if r.robot_type not in WORKER_TYPES: continue
		if not r.is_idle(): continue
		var r_grid = map_system.world_to_grid(r.global_position)
		if map_system.has_road_path(r_grid, building.grid_position):
			if r.assign_construct_task(building):
				return

func get_robots_by_player(player: int) -> Array[Robot]:
	var result: Array[Robot] = []
	for r in robots:
		if is_instance_valid(r) and r.owner_player == player:
			result.append(r)
	return result
