# =============================================================================
# Robot.gd — Robot temel sınıfı
# Build / Drill(Miner) / Transporter / HeavyTransporter / Scout + Pil/Şarj
# =============================================================================

class_name Robot
extends CharacterBody2D

signal task_completed(robot)
signal resource_picked_up(robot, resource)
signal resource_delivered(robot, resource, building)

# --- Veri ---
var robot_type: String     = "transporter"
var robot_data: Dictionary = {}
var owner_player: int      = 0

var speed: float           = 64.0
var capacity: int          = 1
var cargo: GameResource    = null

# --- Pil / Şarj sistemi ---
var battery: float                 = 100.0
const MAX_BATTERY: float           = 100.0
const BATTERY_DRAIN_PER_SEC: float = 1.4
const LOW_BATTERY_THRESHOLD: float = 25.0
const CHARGE_RATE_STATION: float   = 35.0
const CHARGE_RATE_HQ: float        = 8.0

# --- Görev state machine ---
enum State {
	IDLE,
	RETURNING_TO_HQ,
	MOVING_TO_CHARGE,
	CHARGING,
	MOVING_TO_PICKUP,
	PICKING_UP,
	MOVING_TO_DROPOFF,
	DROPPING_OFF,
	MOVING_TO_HQ_FOR_MATERIAL,
	MOVING_TO_DELIVER_MATERIAL,
	MOVING_TO_HQ_FOR_SUPPLY,
	MOVING_TO_DELIVER_SUPPLY,
	MOVING_TO_CONSTRUCT,
	CONSTRUCTING,
	MOVING_TO_MINE_BUILDING,
	MOVING_TO_DEPOSIT,
	MINING,
	RETURNING_TO_MINE_BUILDING,
	WAITING_IN_MINE,
}
var state: State = State.IDLE

var target_building: Building     = null
var target_bin_index: int         = -1
var path: PackedVector2Array      = []
var path_index: int               = 0

# Rezervasyon takip bayrakları (iptal/yıkımda sızıntı olmasın)
var _pickup_reserved: bool           = false
var _delivery_inbound_reserved: bool = false
var _delivery_res_type: String       = ""
var _hq_inbound_reserved: bool       = false

# Şantiye malzeme taşıma
var material_site: Building       = null
var material_res_type: String     = ""
var is_construction_cargo: bool   = false

# Depo (HQ / Base Station) → Fabrika girdi tedariki
var supply_depot: Building        = null
var supply_factory: Building      = null
var supply_res_type: String       = ""
var _supply_reserved: bool        = false

# Drill (Madenci) robot alanları
var workplace_building: Building  = null
var target_deposit_grid: Vector2i = Vector2i(-1, -1)
var _mine_timer: float            = 0.0
var _mine_wait_timer: float       = 0.0
const MINE_DURATION: float        = 2.5
const MINE_SEARCH_RADIUS: int     = 4

# Yol bulunamadı durumu
var is_blocked: bool              = false
var _blocked_retry_timer: float   = 0.0
const BLOCKED_RETRY_INTERVAL: float = 2.0

var map_system: MapSystem             = null
var building_manager: BuildingManager = null

# İnşaat
var construct_elapsed: float      = 0.0

const TILE_SIZE: float            = 32.0

# =============================================================================
func _ready() -> void:
	robot_data = GameData.get_robot(robot_type, true)
	speed      = robot_data.get("speed", 1.0) * TILE_SIZE * 2.0
	z_index    = 10
	queue_redraw()

# =============================================================================
# ÇİZİM
# =============================================================================

func _draw() -> void:
	var body_col := Color(0.85, 0.85, 0.90)  # transporter varsayılan
	match robot_type:
		"build":             body_col = Color(0.95, 0.78, 0.20)  # sarı
		"miner":             body_col = Color(0.95, 0.50, 0.18)  # turuncu (drill)
		"heavy_transporter": body_col = Color(0.55, 0.65, 0.95)  # mavi
		"scout":             body_col = Color(0.40, 0.90, 0.50)  # yeşil

	var pts := PackedVector2Array([
		Vector2(0, -8), Vector2(7, 6), Vector2(-7, 6)
	])
	draw_colored_polygon(pts, body_col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]),
		Color.BLACK, 1.5)

	if cargo != null and is_instance_valid(cargo):
		var col = GameData.resource_color(cargo.resource_type)
		draw_rect(Rect2(-5, -14, 10, 10), col)
		draw_rect(Rect2(-5, -14, 10, 10), Color.BLACK, false, 1.0)

	if battery < 65.0 or state == State.CHARGING:
		var ratio: float = clamp(battery / MAX_BATTERY, 0.0, 1.0)
		var bcol := Color(0.95, 0.25, 0.20)
		if state == State.CHARGING:
			bcol = Color(0.25, 0.92, 0.75)
		elif ratio > 0.30:
			bcol = Color(0.95, 0.80, 0.20)
		draw_rect(Rect2(-7, 8, 14, 3), Color(0.12, 0.12, 0.14))
		draw_rect(Rect2(-7, 8, 14.0 * ratio, 3), bcol)

# =============================================================================
# GÜNCELLEME
# =============================================================================

func update(delta: float) -> void:
	if delta <= 0.0:
		return

	if state in [
		State.RETURNING_TO_HQ, State.MOVING_TO_CHARGE,
		State.MOVING_TO_PICKUP, State.MOVING_TO_DROPOFF,
		State.MOVING_TO_HQ_FOR_MATERIAL, State.MOVING_TO_DELIVER_MATERIAL,
		State.MOVING_TO_HQ_FOR_SUPPLY, State.MOVING_TO_DELIVER_SUPPLY,
		State.MOVING_TO_CONSTRUCT, State.CONSTRUCTING,
		State.MOVING_TO_MINE_BUILDING, State.MOVING_TO_DEPOSIT,
		State.MINING, State.RETURNING_TO_MINE_BUILDING
	]:
		battery = max(0.0, battery - BATTERY_DRAIN_PER_SEC * delta)
		if battery < 65.0:
			queue_redraw()
	elif state == State.IDLE and battery < MAX_BATTERY:
		if building_manager != null:
			var hq = building_manager.get_hq_for_player(owner_player)
			if hq != null and is_at_hq(hq):
				battery = min(MAX_BATTERY, battery + CHARGE_RATE_HQ * delta)
				queue_redraw()

	if robot_type == "miner" and state in [
		State.MOVING_TO_MINE_BUILDING, State.MOVING_TO_DEPOSIT,
		State.MINING, State.RETURNING_TO_MINE_BUILDING, State.WAITING_IN_MINE
	]:
		if workplace_building == null or not is_instance_valid(workplace_building):
			_abort_miner_to_hq()
			return

	match state:
		State.RETURNING_TO_HQ:
			if target_building == null or not is_instance_valid(target_building):
				_reset_to_idle()
				return
			if is_blocked:
				_retry_blocked_path(delta)
			else:
				_move_along_path(delta)

		State.MOVING_TO_CHARGE:
			if target_building == null or not is_instance_valid(target_building) or is_blocked:
				_cancel_and_return_hq()
				return
			_move_along_path(delta)

		State.CHARGING:
			_do_charging(delta)

		State.MOVING_TO_PICKUP, State.MOVING_TO_DROPOFF, State.MOVING_TO_CONSTRUCT:
			if target_building == null or not is_instance_valid(target_building) or is_blocked:
				_cancel_and_return_hq()
				return
			_move_along_path(delta)

		State.MOVING_TO_HQ_FOR_MATERIAL, State.MOVING_TO_DELIVER_MATERIAL:
			if material_site == null or not is_instance_valid(material_site) or material_site.is_constructed:
				_cancel_material_task()
				return
			if target_building == null or not is_instance_valid(target_building) or is_blocked:
				_cancel_material_task()
				return
			_move_along_path(delta)

		State.MOVING_TO_HQ_FOR_SUPPLY, State.MOVING_TO_DELIVER_SUPPLY:
			if supply_factory == null or not is_instance_valid(supply_factory):
				_cancel_supply_task()
				return
			if target_building == null or not is_instance_valid(target_building) or is_blocked:
				_cancel_supply_task()
				return
			_move_along_path(delta)

		State.PICKING_UP:
			_do_pickup()

		State.DROPPING_OFF:
			_do_dropoff()

		State.CONSTRUCTING:
			_do_construct(delta)

		State.MOVING_TO_MINE_BUILDING:
			if is_blocked:
				_abort_miner_to_hq()
				return
			_move_along_path(delta)

		State.MOVING_TO_DEPOSIT:
			_move_along_path(delta)

		State.MINING:
			_do_mining(delta)

		State.RETURNING_TO_MINE_BUILDING:
			_move_along_path(delta)

		State.WAITING_IN_MINE:
			_do_waiting_in_mine(delta)

func _retry_blocked_path(delta: float) -> void:
	velocity = Vector2.ZERO
	_blocked_retry_timer += delta
	if _blocked_retry_timer >= BLOCKED_RETRY_INTERVAL:
		_blocked_retry_timer = 0.0
		if target_building != null and is_instance_valid(target_building):
			move_to_via_roads(target_building.global_position)
		else:
			_reset_to_idle()

func _move_along_path(delta: float) -> void:
	if path.is_empty() or path_index >= path.size():
		_on_arrived()
		return
	var target: Vector2 = path[path_index]
	var to_target: Vector2 = target - global_position
	var dist: float = to_target.length()
	var speed_mult := 1.0
	if map_system != null:
		speed_mult = map_system.get_speed_multiplier(map_system.world_to_grid(global_position))
	if battery <= 1.0:
		speed_mult *= 0.45
	var step: float = speed * speed_mult * delta
	if dist <= max(step, 2.0):
		global_position = target
		path_index += 1
		if path_index >= path.size():
			_on_arrived()
	else:
		global_position += (to_target / dist) * step

func _on_arrived() -> void:
	velocity = Vector2.ZERO
	match state:
		State.RETURNING_TO_HQ:
			_on_arrived_at_hq()
		State.MOVING_TO_CHARGE:
			state = State.CHARGING
			queue_redraw()
		State.MOVING_TO_PICKUP:
			state = State.PICKING_UP
		State.MOVING_TO_DROPOFF:
			state = State.DROPPING_OFF
		State.MOVING_TO_CONSTRUCT:
			state = State.CONSTRUCTING
		State.MOVING_TO_HQ_FOR_MATERIAL:
			_pickup_material_at_hq()
		State.MOVING_TO_DELIVER_MATERIAL:
			_deliver_material_to_site()
		State.MOVING_TO_HQ_FOR_SUPPLY:
			_pickup_supply_at_depot()
		State.MOVING_TO_DELIVER_SUPPLY:
			_deliver_supply_to_factory()
		State.MOVING_TO_MINE_BUILDING:
			_start_next_mine_cycle()
		State.MOVING_TO_DEPOSIT:
			_mine_timer = 0.0
			state = State.MINING
		State.RETURNING_TO_MINE_BUILDING:
			_deposit_mined_ore()

# =============================================================================
# ŞARJ SİSTEMİ
# =============================================================================

func needs_charging() -> bool:
	return battery <= LOW_BATTERY_THRESHOLD

func assign_charge_task(station: Building) -> bool:
	if station == null or not is_instance_valid(station):
		return false
	if not move_to_via_roads(station.global_position):
		return false
	target_building = station
	state = State.MOVING_TO_CHARGE
	return true

func _do_charging(delta: float) -> void:
	var rate: float = CHARGE_RATE_STATION
	if target_building != null and is_instance_valid(target_building):
		if target_building.building_key == "hq":
			rate = CHARGE_RATE_HQ
	battery = min(MAX_BATTERY, battery + rate * delta)
	queue_redraw()
	if battery >= MAX_BATTERY:
		target_building = null
		if robot_type == "miner" and workplace_building != null and is_instance_valid(workplace_building):
			if move_to_via_roads(workplace_building.global_position):
				target_building = workplace_building
				state = State.MOVING_TO_MINE_BUILDING
				return
		state = State.IDLE
		emit_signal("task_completed", self)

# =============================================================================
# YOL BULMA
# =============================================================================

func move_to(world_pos: Vector2) -> bool:
	if map_system == null:
		path       = PackedVector2Array([global_position, world_pos])
		path_index = 0
		is_blocked = false
		return true

	var start_grid = map_system.world_to_grid(global_position)
	var goal_grid  = map_system.world_to_grid(world_pos)
	var found_path = map_system.find_path(start_grid, goal_grid)

	if found_path.is_empty():
		is_blocked = true
		path       = PackedVector2Array()
		path_index = 0
		return false

	is_blocked = false
	path       = found_path
	path_index = 0
	return true

func move_to_via_roads(world_pos: Vector2) -> bool:
	if move_to(world_pos):
		return true
	if map_system == null:
		return false

	var start_grid = map_system.world_to_grid(global_position)
	var goal_grid  = map_system.world_to_grid(world_pos)
	var near_road  = map_system.find_nearest_road_tile(start_grid, 8)
	if near_road == Vector2i(-1, -1):
		return false

	var road_path = map_system.find_path(near_road, goal_grid)
	if road_path.is_empty():
		return false

	var combined := PackedVector2Array()
	combined.append(global_position)
	for pt in road_path:
		combined.append(pt)
	is_blocked = false
	path       = combined
	path_index = 0
	return true

func move_direct_to(world_pos: Vector2) -> void:
	is_blocked = false
	path       = PackedVector2Array([world_pos])
	path_index = 0

# =============================================================================
# ANA BİNAYA (HQ) DÖNÜŞ & REZERVASYON TEMİZLEME
# =============================================================================

func is_at_building(b: Building) -> bool:
	if b == null or not is_instance_valid(b) or map_system == null:
		return false
	return map_system.world_to_grid(global_position) == b.grid_position

func is_at_hq(hq: Building) -> bool:
	return is_at_building(hq)

func return_to_hq(hq: Building) -> void:
	if hq == null or not is_instance_valid(hq):
		_reset_to_idle()
		return
	if is_at_hq(hq):
		_on_arrived_at_hq()
		return
	target_building  = hq
	target_bin_index = -1
	state            = State.RETURNING_TO_HQ
	move_to_via_roads(hq.global_position)

func _on_arrived_at_hq() -> void:
	# Yalnızca inşaat kargosu veya HQ'da yer varsa teslim et; HQ doluysa elde tut (Base Station'a gitsin!)
	if cargo != null and is_instance_valid(cargo):
		if is_construction_cargo:
			cargo.queue_free()
			cargo = null
		elif building_manager != null and building_manager.has_hq_space(owner_player):
			building_manager.deliver_to_hq(owner_player, cargo)
			cargo = null
	is_construction_cargo = false
	_reset_to_idle()
	queue_redraw()

func _release_all_reservations() -> void:
	if _pickup_reserved and target_building != null and is_instance_valid(target_building):
		target_building.release_output_bin(target_bin_index)
	_pickup_reserved = false

	if _delivery_inbound_reserved and target_building != null and is_instance_valid(target_building):
		target_building.release_inbound(_delivery_res_type)
	_delivery_inbound_reserved = false
	_delivery_res_type = ""

	if _hq_inbound_reserved and building_manager != null:
		building_manager.release_hq_inbound(owner_player)
	_hq_inbound_reserved = false

	if _supply_reserved and supply_factory != null and is_instance_valid(supply_factory):
		supply_factory.release_inbound(supply_res_type)
	_supply_reserved = false

func _reset_to_idle() -> void:
	_release_all_reservations()
	if target_building != null and is_instance_valid(target_building):
		if target_building.assigned_worker == self:
			target_building.assigned_worker = null
	supply_depot      = null
	supply_factory    = null
	supply_res_type   = ""
	target_building   = null
	target_bin_index  = -1
	material_site     = null
	material_res_type = ""
	path              = PackedVector2Array()
	path_index        = 0
	is_blocked        = false
	construct_elapsed = 0.0
	velocity          = Vector2.ZERO
	state             = State.IDLE

func _cancel_and_return_hq() -> void:
	_reset_to_idle()
	if building_manager != null:
		var hq = building_manager.get_hq_for_player(owner_player)
		if hq != null and not is_at_hq(hq):
			return_to_hq(hq)

# =============================================================================
# TAŞIMA / ŞANTİYE MALZEMESİ / FABRİKA TEDARİKİ / İNŞAAT
# =============================================================================

func assign_pickup_task(from_building: Building, bin_index: int) -> bool:
	if not from_building.reserve_output_bin(bin_index):
		return false
	if not move_to(from_building.global_position):
		from_building.release_output_bin(bin_index)
		return false
	target_building  = from_building
	target_bin_index = bin_index
	_pickup_reserved = true
	state            = State.MOVING_TO_PICKUP
	return true

func assign_delivery_task(to_building: Building) -> bool:
	if not move_to_via_roads(to_building.global_position):
		return false
	target_building = to_building
	if to_building.building_key == "hq":
		if building_manager != null:
			building_manager.reserve_hq_inbound(owner_player)
			_hq_inbound_reserved = true
	else:
		var ctype: String = get_cargo_type()
		if ctype != "":
			to_building.reserve_inbound(ctype)
			_delivery_inbound_reserved = true
			_delivery_res_type = ctype
	state = State.MOVING_TO_DROPOFF
	return true

func assign_material_delivery_task(hq: Building, site: Building, res_type: String) -> bool:
	if not site.reserve_material_dispatch(res_type):
		return false
	material_site     = site
	material_res_type = res_type
	target_building   = hq
	if is_at_hq(hq):
		_pickup_material_at_hq()
		return true
	if not move_to_via_roads(hq.global_position):
		site.cancel_material_dispatch(res_type)
		material_site     = null
		material_res_type = ""
		target_building   = null
		return false
	state = State.MOVING_TO_HQ_FOR_MATERIAL
	return true

func _pickup_material_at_hq() -> void:
	if material_site == null or not is_instance_valid(material_site) or material_site.is_constructed:
		_cancel_material_task()
		return
	var res = GameResource.new()
	res.resource_type = material_res_type
	add_child(res)
	res.visible = false
	cargo = res
	is_construction_cargo = true
	queue_redraw()

	target_building = material_site
	if not move_to(material_site.global_position):
		_cancel_material_task()
		return
	state = State.MOVING_TO_DELIVER_MATERIAL

func _deliver_material_to_site() -> void:
	if material_site != null and is_instance_valid(material_site) and not material_site.is_constructed:
		material_site.deliver_construction_material(material_res_type)
	if cargo != null and is_instance_valid(cargo):
		cargo.queue_free()
	cargo                 = null
	is_construction_cargo = false
	material_site         = null
	material_res_type     = ""
	target_building       = null
	state                 = State.IDLE
	queue_redraw()
	emit_signal("task_completed", self)

func _cancel_material_task() -> void:
	if material_site != null and is_instance_valid(material_site) and not material_site.is_constructed:
		material_site.cancel_material_dispatch(material_res_type)
	if cargo != null and is_instance_valid(cargo):
		cargo.queue_free()
	cargo                 = null
	is_construction_cargo = false
	material_site         = null
	material_res_type     = ""
	_cancel_and_return_hq()
	queue_redraw()

# --- HQ / Base Station → Fabrika Girdi Tedariki ---

func assign_factory_supply_task(depot: Building, factory: Building, res_type: String) -> bool:
	factory.reserve_inbound(res_type)
	supply_depot     = depot
	supply_factory   = factory
	supply_res_type  = res_type
	_supply_reserved = true
	target_building  = depot
	if is_at_building(depot):
		_pickup_supply_at_depot()
		return true
	if not move_to_via_roads(depot.global_position):
		factory.release_inbound(res_type)
		_supply_reserved = false
		supply_depot     = null
		supply_factory   = null
		supply_res_type  = ""
		target_building  = null
		return false
	state = State.MOVING_TO_HQ_FOR_SUPPLY
	return true

func _pickup_supply_at_depot() -> void:
	if supply_factory == null or not is_instance_valid(supply_factory) or building_manager == null:
		_cancel_supply_task()
		return
	if not building_manager.withdraw_one_from_depot(owner_player, supply_depot, supply_res_type):
		_cancel_supply_task()
		return
	var res = GameResource.new()
	res.resource_type = supply_res_type
	add_child(res)
	res.visible = false
	cargo = res
	is_construction_cargo = false
	queue_redraw()

	target_building = supply_factory
	if not move_to(supply_factory.global_position):
		_cancel_supply_task()
		return
	state = State.MOVING_TO_DELIVER_SUPPLY

func _deliver_supply_to_factory() -> void:
	if _supply_reserved and supply_factory != null and is_instance_valid(supply_factory):
		supply_factory.release_inbound(supply_res_type)
	_supply_reserved = false

	if supply_factory != null and is_instance_valid(supply_factory) and cargo != null and is_instance_valid(cargo):
		var slot = supply_factory.add_to_input_bin(cargo)
		if slot != -1:
			emit_signal("resource_delivered", self, cargo, supply_factory)
			cargo = null
	supply_depot    = null
	supply_factory  = null
	supply_res_type = ""
	target_building = null
	state           = State.IDLE
	queue_redraw()
	emit_signal("task_completed", self)

func _cancel_supply_task() -> void:
	if _supply_reserved and supply_factory != null and is_instance_valid(supply_factory):
		supply_factory.release_inbound(supply_res_type)
	_supply_reserved = false
	supply_depot     = null
	supply_factory   = null
	supply_res_type  = ""
	_cancel_and_return_hq()
	queue_redraw()

func assign_construct_task(building: Building) -> bool:
	if not move_to_via_roads(building.global_position):
		return false
	target_building          = building
	building.assigned_worker = self
	construct_elapsed        = 0.0
	state                    = State.MOVING_TO_CONSTRUCT
	return true

func _do_pickup() -> void:
	_pickup_reserved = false
	if target_building == null or not is_instance_valid(target_building):
		_cancel_and_return_hq()
		return
	var res = target_building.remove_from_output_bin(target_bin_index)
	if res == null:
		_reset_to_idle()
		emit_signal("task_completed", self)
		return
	cargo = res
	is_construction_cargo = false
	if res.get_parent() != self:
		if res.get_parent() != null:
			res.get_parent().remove_child(res)
		add_child(res)
	res.visible = false
	queue_redraw()
	emit_signal("resource_picked_up", self, res)
	target_building  = null
	target_bin_index = -1
	state            = State.IDLE

func _do_dropoff() -> void:
	if _hq_inbound_reserved and building_manager != null:
		building_manager.release_hq_inbound(owner_player)
	_hq_inbound_reserved = false

	if _delivery_inbound_reserved and target_building != null and is_instance_valid(target_building):
		target_building.release_inbound(_delivery_res_type)
	_delivery_inbound_reserved = false
	_delivery_res_type = ""

	if target_building == null or not is_instance_valid(target_building) or cargo == null or not is_instance_valid(cargo):
		if cargo != null and not is_instance_valid(cargo):
			cargo = null
		_cancel_and_return_hq()
		return

	if target_building.building_key == "hq":
		var delivered_res = cargo
		var dest_b = target_building
		cargo = null
		if building_manager != null:
			building_manager.deliver_to_hq(owner_player, delivered_res)
		else:
			delivered_res.queue_free()
		emit_signal("resource_delivered", self, delivered_res, dest_b)
		target_building  = null
		target_bin_index = -1
		state            = State.IDLE
		queue_redraw()
		emit_signal("task_completed", self)
		return

	var result = target_building.add_to_input_bin(cargo)
	if result == -1:
		target_building  = null
		target_bin_index = -1
		state            = State.IDLE
		emit_signal("task_completed", self)
		return
	emit_signal("resource_delivered", self, cargo, target_building)
	cargo            = null
	target_building  = null
	target_bin_index = -1
	state            = State.IDLE
	queue_redraw()
	emit_signal("task_completed", self)

func _do_construct(delta: float) -> void:
	if target_building == null or not is_instance_valid(target_building):
		_cancel_and_return_hq()
		return
	if target_building.is_constructed:
		_finish_construct()
		return
	target_building.construction_started = true
	construct_elapsed += delta

func _finish_construct() -> void:
	if target_building != null and is_instance_valid(target_building):
		if target_building.assigned_worker == self:
			target_building.assigned_worker = null
	target_building   = null
	construct_elapsed = 0.0
	state             = State.IDLE
	emit_signal("task_completed", self)

# =============================================================================
# DRILL (MADENCİ) ROBOT DÖNGÜSÜ (Tükenen kaynak yatakları)
# =============================================================================

func assign_mine_building(mine: Building) -> bool:
	if not move_to_via_roads(mine.global_position):
		return false
	workplace_building  = mine
	mine.assigned_miner = self
	target_building     = mine
	state               = State.MOVING_TO_MINE_BUILDING
	return true

func _start_next_mine_cycle() -> void:
	if workplace_building == null or not is_instance_valid(workplace_building):
		_abort_miner_to_hq()
		return

	if needs_charging() and building_manager != null and map_system != null:
		var from_grid = map_system.world_to_grid(global_position)
		var charger = building_manager.get_nearest_charging_station(global_position, owner_player, from_grid)
		if charger != null and assign_charge_task(charger):
			return
		var hq = building_manager.get_hq_for_player(owner_player)
		if hq != null and assign_charge_task(hq):
			return

	if map_system == null:
		state = State.WAITING_IN_MINE
		return

	var dep := map_system.find_nearest_deposit(
		workplace_building.grid_position, workplace_building.produces, MINE_SEARCH_RADIUS
	)
	if dep == Vector2i(-1, -1):
		workplace_building.has_nearby_deposit = false
		workplace_building.queue_redraw()
		_mine_wait_timer = 0.0
		state = State.WAITING_IN_MINE
		return

	workplace_building.has_nearby_deposit = true
	workplace_building.queue_redraw()

	if not workplace_building.has_output_space():
		_mine_wait_timer = 0.0
		state = State.WAITING_IN_MINE
		return

	target_deposit_grid = dep
	move_direct_to(map_system.grid_to_world(dep))
	state = State.MOVING_TO_DEPOSIT

func _do_mining(delta: float) -> void:
	_mine_timer += delta
	if _mine_timer < MINE_DURATION:
		return
	_mine_timer = 0.0

	if workplace_building == null or not is_instance_valid(workplace_building):
		_abort_miner_to_hq()
		return

	# Kaynak yatağından 1 birim kaz (rezerv azalır, 0 olunca tükenir)
	var harvested: String = ""
	if map_system != null:
		harvested = map_system.harvest_deposit(target_deposit_grid)
	if harvested == "":
		# Bu kare az önce tükenmiş — maden binasına dönüp yakın başka kare ara
		move_direct_to(workplace_building.global_position)
		state = State.RETURNING_TO_MINE_BUILDING
		return

	var res = GameResource.new()
	res.resource_type = harvested
	add_child(res)
	res.visible = false
	cargo = res
	is_construction_cargo = false
	queue_redraw()

	move_direct_to(workplace_building.global_position)
	state = State.RETURNING_TO_MINE_BUILDING

func _deposit_mined_ore() -> void:
	if workplace_building == null or not is_instance_valid(workplace_building):
		_abort_miner_to_hq()
		return
	if cargo != null and is_instance_valid(cargo):
		if workplace_building.receive_mined_resource(cargo):
			cargo = null
			queue_redraw()
		else:
			_mine_wait_timer = 0.0
			state = State.WAITING_IN_MINE
			return
	_start_next_mine_cycle()

func _do_waiting_in_mine(delta: float) -> void:
	_mine_wait_timer += delta
	if _mine_wait_timer < 1.5:
		return
	_mine_wait_timer = 0.0
	if cargo != null and is_instance_valid(cargo):
		_deposit_mined_ore()
		return
	_start_next_mine_cycle()

func _abort_miner_to_hq() -> void:
	if workplace_building != null and is_instance_valid(workplace_building):
		if workplace_building.assigned_miner == self:
			workplace_building.assigned_miner = null
	workplace_building  = null
	target_deposit_grid = Vector2i(-1, -1)
	if cargo != null and is_instance_valid(cargo):
		cargo.queue_free()
	cargo = null
	queue_redraw()
	_cancel_and_return_hq()

# =============================================================================
func is_idle() -> bool:     return state == State.IDLE
func has_cargo() -> bool:   return cargo != null and is_instance_valid(cargo)
func get_cargo_type() -> String: return "" if not has_cargo() else cargo.resource_type
