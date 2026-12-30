# =============================================================================
# BuildingManager.gd — Bina yerleştirme, ekonomi, fabrika tedariki ve şarj istasyonları
# =============================================================================

class_name BuildingManager
extends Node

signal building_placed(building: Building)
signal building_completed(building: Building)
signal building_destroyed(building: Building)
signal resources_changed(player: int)
signal robot_factory_produced(factory: Building, robot_type: String)

var map_system: MapSystem = null
var buildings: Array[Building] = []
var construction_queue: Array[Dictionary] = []
var player_hq: Building = null
var ai_hq: Building     = null

# Oyuncu bazlı Ana Bina (HQ) kaynak stoğu + depolama kapasitesi
const HQ_STORAGE_CAPACITY: int = 64
var player_stockpile: Dictionary    = {0: {}, 1: {}}
var hq_inbound_reserved: Dictionary = {0: 0, 1: 0}

# =============================================================================
# KAYNAK / EKONOMİ YÖNETİMİ
# =============================================================================

func init_starting_resources(player: int, amounts: Dictionary) -> void:
	var stock: Dictionary = {}
	for res_type in amounts:
		var val: int = int(amounts[res_type])
		if val > 0:
			stock[res_type] = val
	player_stockpile[player]    = stock
	hq_inbound_reserved[player] = 0
	emit_signal("resources_changed", player)

func get_hq_stock(player: int) -> Dictionary:
	return player_stockpile.get(player, {})

func get_hq_used_space(player: int) -> int:
	var total := 0
	var stock: Dictionary = player_stockpile.get(player, {})
	for res_type in stock:
		total += max(0, int(stock[res_type]))
	return total

func has_hq_space(player: int) -> bool:
	return (get_hq_used_space(player) + int(hq_inbound_reserved.get(player, 0))) < HQ_STORAGE_CAPACITY

func reserve_hq_inbound(player: int) -> void:
	hq_inbound_reserved[player] = int(hq_inbound_reserved.get(player, 0)) + 1

func release_hq_inbound(player: int) -> void:
	var cur: int = int(hq_inbound_reserved.get(player, 0))
	if cur > 0:
		hq_inbound_reserved[player] = cur - 1

func format_hq_stock(player: int) -> String:
	var stock: Dictionary = player_stockpile.get(player, {})
	var parts: Array = []
	for res_type in GameData.RESOURCES:
		var amt: int = int(stock.get(res_type, 0))
		if amt > 0:
			var code = GameData.RESOURCES[res_type].get("code", "?")
			parts.append("%s:%d" % [code, amt])
	return "Boş" if parts.is_empty() else " ".join(parts)

func add_stockpile(player: int, res_type: String, amount: int) -> void:
	if amount <= 0: return
	if player not in player_stockpile:
		player_stockpile[player] = {}
	player_stockpile[player][res_type] = player_stockpile[player].get(res_type, 0) + amount
	emit_signal("resources_changed", player)

func deliver_to_hq(player: int, res: GameResource) -> void:
	"""Transporter robotun Ana Binaya (HQ) getirdiği kaynağı HQ stoğuna ekler."""
	if res == null or not is_instance_valid(res):
		return
	var rtype: String = res.resource_type
	res.queue_free()
	add_stockpile(player, rtype, 1)

func get_available_resources(player: int) -> Dictionary:
	"""Oyuncunun HQ + Base Station (depo) binalarında bulunan harcanabilir kaynakları."""
	var totals: Dictionary = {}
	var stock: Dictionary = player_stockpile.get(player, {})
	for res_type in stock:
		var val: int = int(stock[res_type])
		if val > 0:
			totals[res_type] = totals.get(res_type, 0) + val

	for b in buildings:
		if not is_instance_valid(b) or b.owner_player != player:
			continue
		if b.is_base_station:
			for slot in b.input_bins:
				if slot != null and is_instance_valid(slot):
					totals[slot.resource_type] = totals.get(slot.resource_type, 0) + 1
	return totals

func find_depot_with_resource(player: int, res_type: String) -> Building:
	"""İstenen kaynağı barındıran depoyu döner: önce HQ, HQ'da yoksa Base Station."""
	var stock: Dictionary = player_stockpile.get(player, {})
	if int(stock.get(res_type, 0)) > 0:
		var hq = get_hq_for_player(player)
		if hq != null:
			return hq
	for b in buildings:
		if not is_instance_valid(b) or b.owner_player != player or not b.is_constructed:
			continue
		if b.is_base_station and b.count_input_of_type(res_type) > 0:
			return b
	return null

func withdraw_one_from_depot(player: int, depot: Building, res_type: String) -> bool:
	"""Belirli bir depodan (HQ veya Base Station) 1 birim kaynak çeker."""
	if depot != null and is_instance_valid(depot):
		if depot.building_key == "hq":
			var stock: Dictionary = player_stockpile.get(player, {})
			if int(stock.get(res_type, 0)) > 0:
				stock[res_type] = int(stock[res_type]) - 1
				if stock[res_type] <= 0:
					stock.erase(res_type)
				emit_signal("resources_changed", player)
				return true
		elif depot.is_base_station:
			for i in range(depot.input_bins.size()):
				var slot = depot.input_bins[i]
				if slot != null and is_instance_valid(slot) and slot.resource_type == res_type:
					slot.queue_free()
					depot.input_bins[i] = null
					depot.queue_redraw()
					emit_signal("resources_changed", player)
					return true
	return withdraw_one_from_hq_or_base(player, res_type)

func can_afford(player: int, cost: Dictionary) -> bool:
	if cost.is_empty(): return true
	var avail = get_available_resources(player)
	for res_type in cost:
		if avail.get(res_type, 0) < int(cost[res_type]):
			return false
	return true

func get_missing_resources(player: int, cost: Dictionary) -> Dictionary:
	var missing: Dictionary = {}
	var avail = get_available_resources(player)
	for res_type in cost:
		var need: int = int(cost[res_type])
		var have: int = int(avail.get(res_type, 0))
		if have < need:
			missing[res_type] = need - have
	return missing

func spend_resources(player: int, cost: Dictionary) -> bool:
	if not can_afford(player, cost):
		return false
	if cost.is_empty():
		return true

	for res_type in cost:
		var remaining: int = int(cost[res_type])
		if remaining <= 0:
			continue

		# 1) Önce HQ stoğundan ayır
		if player in player_stockpile:
			var stock: Dictionary = player_stockpile[player]
			var have: int = int(stock.get(res_type, 0))
			var take: int = min(have, remaining)
			if take > 0:
				stock[res_type] = have - take
				if stock[res_type] <= 0:
					stock.erase(res_type)
				remaining -= take

		# 2) Kalanı Base Station (depo) bin'lerinden al
		for b in buildings:
			if remaining <= 0: break
			if not is_instance_valid(b) or b.owner_player != player: continue
			if not b.is_base_station: continue
			var changed := false
			for i in range(b.input_bins.size()):
				if remaining <= 0: break
				var slot = b.input_bins[i]
				if slot != null and is_instance_valid(slot) and slot.resource_type == res_type:
					slot.queue_free()
					b.input_bins[i] = null
					remaining -= 1
					changed = true
			if changed:
				b.queue_redraw()

	emit_signal("resources_changed", player)
	return true

func withdraw_one_from_hq_or_base(player: int, res_type: String) -> bool:
	return spend_resources(player, {res_type: 1})

# =============================================================================
func can_place(building_key: String, grid_pos: Vector2i) -> bool:
	if map_system == null: return false
	if GameData.get_building(building_key).is_empty(): return false
	if not map_system.is_buildable(grid_pos): return false
	if map_system.get_building_at(grid_pos) != null: return false
	return true

func place_building(building_key: String, grid_pos: Vector2i, player: int, charge_cost: bool = false) -> Building:
	if not can_place(building_key, grid_pos): return null

	var data = GameData.get_building(building_key)
	var cost: Dictionary = data.get("cost", {})
	if charge_cost:
		if not spend_resources(player, cost):
			return null

	var b              = Building.new()
	b.building_key     = building_key
	b.owner_player     = player
	b.grid_position    = grid_pos
	b.is_constructed   = false

	get_parent().add_child(b)
	b.global_position = map_system.grid_to_world(grid_pos)
	buildings.append(b)
	map_system.place_building_tiles(grid_pos, b)

	if charge_cost and not cost.is_empty():
		b.init_construction_materials(cost)

	if b.is_mine and map_system != null:
		var dep = map_system.find_nearest_deposit(grid_pos, b.produces, 4)
		b.has_nearby_deposit = (dep != Vector2i(-1, -1))
		b.queue_redraw()

	if building_key == "hq":
		if player == 0: player_hq = b
		else:           ai_hq     = b

	construction_queue.append({
		"building":   b,
		"build_time": data.get("build_time_s", 10.0),
		"elapsed":    0.0,
	})

	b.building_destroyed.connect(_on_building_destroyed)
	if b.is_robot_factory:
		b.robot_produced.connect(_on_robot_factory_produced)
	emit_signal("building_placed", b)
	return b

func _on_robot_factory_produced(factory: Building, robot_type: String) -> void:
	emit_signal("robot_factory_produced", factory, robot_type)

func demolish_building(building: Building) -> Dictionary:
	if building == null or not is_instance_valid(building):
		return {}
	if building.building_key == "hq":
		return {}

	var refund: Dictionary = {}
	var cost: Dictionary = building.building_data.get("cost", {})
	var rate: float = float(building.building_data.get("destruction_return", 0.33))
	if not building.is_constructed and not building.construction_started:
		rate = 1.0

	for res_type in cost:
		var amt: int = int(round(float(cost[res_type]) * rate))
		if amt > 0:
			refund[res_type] = amt
			add_stockpile(building.owner_player, res_type, amt)

	var to_remove: Array = []
	for entry in construction_queue:
		if entry["building"] == building:
			to_remove.append(entry)
	for e in to_remove:
		construction_queue.erase(e)

	building.assigned_worker = null
	building.assigned_miner  = null
	building.take_damage(building.hp + 1.0)
	return refund

# =============================================================================
func update(delta: float) -> void:
	_update_construction(delta)
	_update_production(delta)

func _update_construction(delta: float) -> void:
	var done: Array = []
	for entry in construction_queue:
		var b: Building = entry["building"]
		if not is_instance_valid(b):
			done.append(entry)
			continue
		if b.is_constructed:
			done.append(entry)
			continue
		if entry["build_time"] <= 0.0:
			b.complete_construction()
			done.append(entry)
			emit_signal("building_completed", b)
			continue
		if not b.all_materials_delivered():
			continue
		if not b.construction_started:
			continue
		entry["elapsed"] += delta
		var progress = entry["elapsed"] / entry["build_time"]
		b.update_build_progress(progress)
		if progress >= 1.0:
			b.complete_construction()
			b.assigned_worker = null
			done.append(entry)
			emit_signal("building_completed", b)
	for e in done: construction_queue.erase(e)

func _update_production(delta: float) -> void:
	var delta_ms = delta * 1000.0
	for b in buildings:
		if is_instance_valid(b) and b.is_constructed:
			b.update(delta_ms)

# =============================================================================
# SORGULAR
# =============================================================================

func get_player_hq() -> Building:
	return player_hq if is_instance_valid(player_hq) else null

func get_ai_hq() -> Building:
	return ai_hq if is_instance_valid(ai_hq) else null

func get_hq_for_player(player: int) -> Building:
	return get_player_hq() if player == 0 else get_ai_hq()

func get_buildings_needing_materials(player: int) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or b.is_constructed: continue
		if b.get_next_pending_material() != "":
			result.append(b)
	return result

func get_buildings_awaiting_worker(player: int) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player: continue
		if b.is_constructed: continue
		if not b.all_materials_delivered(): continue
		if b.construction_started: continue
		if b.assigned_worker != null and is_instance_valid(b.assigned_worker): continue
		result.append(b)
	return result

func get_mines_needing_miner(player: int) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or not b.is_constructed: continue
		if not b.is_mine: continue
		if b.assigned_miner != null and is_instance_valid(b.assigned_miner): continue
		result.append(b)
	return result

func get_factories_needing_supply(player: int) -> Array[Building]:
	"""HQ/Depo stoğundan girdi bekleyen tamamlanmış fabrikalar."""
	var result: Array[Building] = []
	var avail = get_available_resources(player)
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or not b.is_constructed: continue
		if b.inputs_needed.is_empty(): continue
		if b.get_needed_inbound_resource(avail) != "":
			result.append(b)
	return result

func get_nearest_charging_station(pos: Vector2, player: int, from_grid: Vector2i) -> Building:
	"""En yakın yol-bağlantılı Charging Station'ı döner."""
	if map_system == null:
		return null
	var best: Building = null
	var best_dist = INF
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or not b.is_constructed: continue
		if not b.is_charging_station: continue
		if not map_system.has_road_path(from_grid, b.grid_position): continue
		var d = b.global_position.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best = b
	return best

func get_buildings_producing(resource_type: String) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if is_instance_valid(b) and b.is_constructed and b.produces == resource_type:
			result.append(b)
	return result

func get_buildings_needing_input(resource_type: String) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b) or not b.is_constructed:
			continue
		var needs = resource_type in b.inputs_needed
		if needs and b.has_input_space(resource_type):
			result.append(b)
	return result

func get_storages_with_space(player: int) -> Array[Building]:
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b) or not b.is_constructed: continue
		if b.owner_player != player: continue
		if b.is_base_station and b.has_input_space(""):
			result.append(b)
	return result

func get_buildings_with_output(player: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or not b.is_constructed: continue
		var idx = b.get_available_output()
		if idx != -1:
			result.append({"building": b, "bin": idx})
	return result

func is_connected_to_hq(building: Building) -> bool:
	if map_system == null or building == null or not is_instance_valid(building):
		return false
	var hq = get_hq_for_player(building.owner_player)
	if hq == null:
		return false
	if building == hq:
		return true
	return map_system.has_road_path(hq.grid_position, building.grid_position)

func _on_building_destroyed(building: Building) -> void:
	buildings.erase(building)
	if building == player_hq: player_hq = null
	if building == ai_hq:     ai_hq     = null
	map_system.remove_building_tiles(building.grid_position)
	emit_signal("building_destroyed", building)

func count_resources(player: int) -> Dictionary:
	return get_available_resources(player)
