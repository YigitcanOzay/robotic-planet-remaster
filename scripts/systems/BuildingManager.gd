# =============================================================================
# BuildingManager.gd — Bina yerleştirme ve inşaat yönetimi
# =============================================================================

class_name BuildingManager
extends Node

signal building_placed(building: Building)
signal building_completed(building: Building)
signal building_destroyed(building: Building)
signal resources_changed(player: int)

var map_system: MapSystem = null
var buildings: Array[Building] = []
var construction_queue: Array[Dictionary] = []
var player_hq: Building = null
var ai_hq: Building     = null

# Oyuncu bazlı HQ / rezerv kaynak stoğu (başlangıç kaynakları + yıkım iadeleri)
var player_stockpile: Dictionary = {0: {}, 1: {}}

# =============================================================================
# KAYNAK / EKONOMİ YÖNETİMİ
# =============================================================================

func init_starting_resources(player: int, amounts: Dictionary) -> void:
	var stock: Dictionary = {}
	for res_type in amounts:
		var val: int = int(amounts[res_type])
		if val > 0:
			stock[res_type] = val
	player_stockpile[player] = stock
	emit_signal("resources_changed", player)

func add_stockpile(player: int, res_type: String, amount: int) -> void:
	if amount <= 0: return
	if player not in player_stockpile:
		player_stockpile[player] = {}
	player_stockpile[player][res_type] = player_stockpile[player].get(res_type, 0) + amount
	emit_signal("resources_changed", player)

func get_available_resources(player: int) -> Dictionary:
	"""Oyuncunun inşa/üretim için harcayabileceği toplam kaynaklar:
	HQ stoğu + Depo (storage) bin'leri + Üretici binaların output bin'leri."""
	var totals: Dictionary = {}
	var stock: Dictionary = player_stockpile.get(player, {})
	for res_type in stock:
		var val: int = int(stock[res_type])
		if val > 0:
			totals[res_type] = totals.get(res_type, 0) + val

	for b in buildings:
		if not is_instance_valid(b) or b.owner_player != player:
			continue
		for slot in b.output_bins:
			if slot != null and is_instance_valid(slot):
				totals[slot.resource_type] = totals.get(slot.resource_type, 0) + 1
		var is_storage: bool = b.produces == "" and b.max_input_slots > 0
		if is_storage:
			for slot in b.input_bins:
				if slot != null and is_instance_valid(slot):
					totals[slot.resource_type] = totals.get(slot.resource_type, 0) + 1
	return totals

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

		# 1) Önce Storage bin'lerinden harca
		for b in buildings:
			if remaining <= 0: break
			if not is_instance_valid(b) or b.owner_player != player: continue
			if not (b.produces == "" and b.max_input_slots > 0): continue
			for i in range(b.input_bins.size()):
				if remaining <= 0: break
				var slot = b.input_bins[i]
				if slot != null and is_instance_valid(slot) and slot.resource_type == res_type:
					slot.queue_free()
					b.input_bins[i] = null
					remaining -= 1
			b.queue_redraw()

		# 2) Sonra HQ rezerv stoğundan harca
		if remaining > 0 and player in player_stockpile:
			var stock: Dictionary = player_stockpile[player]
			var have: int = int(stock.get(res_type, 0))
			var take: int = min(have, remaining)
			if take > 0:
				stock[res_type] = have - take
				if stock[res_type] <= 0:
					stock.erase(res_type)
				remaining -= take

		# 3) Kalanı üretici binaların output bin'lerinden harca
		for b in buildings:
			if remaining <= 0: break
			if not is_instance_valid(b) or b.owner_player != player: continue
			var changed := false
			for i in range(b.output_bins.size()):
				if remaining <= 0: break
				var slot = b.output_bins[i]
				if slot != null and is_instance_valid(slot) and slot.resource_type == res_type:
					slot.queue_free()
					b.output_bins[i] = null
					remaining -= 1
					changed = true
			if changed:
				b.queue_redraw()

	emit_signal("resources_changed", player)
	return true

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
	if charge_cost:
		var cost: Dictionary = data.get("cost", {})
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

	if building_key == "hq":
		if player == 0: player_hq = b
		else:           ai_hq     = b

	construction_queue.append({
		"building":   b,
		"build_time": data.get("build_time_s", 10.0),
		"elapsed":    0.0,
	})

	b.building_destroyed.connect(_on_building_destroyed)
	emit_signal("building_placed", b)
	return b

func demolish_building(building: Building) -> Dictionary:
	"""Binayı yıkar ve orijinal kurallara göre kaynak iadesi yapar:
	İnşaat hiç başlamadıysa %100, başladı/tamamlandıysa %33 (özel yapılar %20)."""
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

	# İnşaat kuyruğundaysa çıkar
	var to_remove: Array = []
	for entry in construction_queue:
		if entry["building"] == building:
			to_remove.append(entry)
	for e in to_remove:
		construction_queue.erase(e)

	building.assigned_worker = null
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
		# Zaten tamamlanmışsa (örn. başlangıç binası) kuyruktan çıkar
		if b.is_constructed:
			done.append(entry)
			continue
		# Sıfır inşa süreli bina (HQ) → anında tamamla, worker beklemez
		if entry["build_time"] <= 0.0:
			b.complete_construction()
			done.append(entry)
			emit_signal("building_completed", b)
			continue
		# Worker henüz inşaat alanına varmadıysa süre işlemez — "beklemede"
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
func get_player_hq() -> Building:
	return player_hq if is_instance_valid(player_hq) else null

func get_ai_hq() -> Building:
	return ai_hq if is_instance_valid(ai_hq) else null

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
		# Fabrika: bu kaynağı girdi olarak istiyor
		var needs = resource_type in b.inputs_needed
		# Depo: üretmez ama input slotu var → her kaynağı kabul eder
		var is_storage = b.produces == "" and b.max_input_slots > 0
		if (needs or is_storage) and b.has_input_space(resource_type):
			result.append(b)
	return result

func get_buildings_awaiting_worker(player: int) -> Array[Building]:
	"""İnşaatı tamamlanmamış ve şu an atanmış bir worker'ı olmayan binalar."""
	var result: Array[Building] = []
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player: continue
		if b.is_constructed: continue
		if b.construction_started: continue
		if b.assigned_worker != null and is_instance_valid(b.assigned_worker): continue
		result.append(b)
	return result

func get_nearest_with_output(pos: Vector2, player: int) -> Dictionary:
	var best_dist = INF
	var best_b: Building = null
	var best_bin: int    = -1
	for b in buildings:
		if not is_instance_valid(b): continue
		if b.owner_player != player or not b.is_constructed: continue
		var idx = b.get_available_output()
		if idx == -1: continue
		var d = b.global_position.distance_to(pos)
		if d < best_dist:
			best_dist = d; best_b = b; best_bin = idx
	return {"building": best_b, "bin": best_bin}

func _on_building_destroyed(building: Building) -> void:
	buildings.erase(building)
	if building == player_hq: player_hq = null
	if building == ai_hq:     ai_hq     = null
	map_system.remove_building_tiles(building.grid_position)
	emit_signal("building_destroyed", building)

# =============================================================================
# HUD için: bir oyuncunun harcanabilir kaynak sayımı
# =============================================================================

func count_resources(player: int) -> Dictionary:
	return get_available_resources(player)
