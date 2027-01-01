# =============================================================================
# Building.gd — Bina temel sınıfı
# İnşaat malzeme teslimatı + Maden robotu + Fabrika + Robot Factory + Charging
# =============================================================================

class_name Building
extends Node2D

signal production_completed(building, resource_type: String)
signal robot_produced(factory, robot_type: String)
signal building_destroyed(building)
signal efficiency_changed(building, value: float)

# --- Temel ---
var building_key: String      = ""
var building_data: Dictionary = {}
var owner_player: int         = 0
var grid_position: Vector2i   = Vector2i.ZERO
var is_constructed: bool      = false
var build_progress: float     = 0.0
var is_mine: bool             = false
var is_robot_factory: bool    = false
var is_charging_station: bool = false
var is_base_station: bool     = false

# --- İnşaat ---
var assigned_worker: Robot     = null
var construction_started: bool = false

# İnşaat için HQ'dan taşınması gereken malzemeler
var materials_needed: Dictionary           = {}
var materials_pending_dispatch: Dictionary = {}
var materials_in_transit: Dictionary       = {}
var materials_delivered: Dictionary        = {}

# --- Maden binası durumu ---
var assigned_miner: Robot    = null
var has_nearby_deposit: bool = true

# --- Robot Factory sipariş kuyruğu ---
var robot_orders: Dictionary = {}

# --- Fabrika giriş rezervasyonu (yolda olan malzemeler) ---
var inbound_reserved: Dictionary = {}

var hp: float     = 0.0
var max_hp: float = 0.0

# --- Bin sistemi ---
var input_bins: Array      = []
var output_bins: Array     = []
var output_reserved: Array = []
var max_input_slots: int   = 0
var max_output_slots: int  = 0

# --- Üretim ---
var produces: String           = ""
var inputs_needed: Dictionary  = {}
var production_cycle_ms: float = 3000.0
var time_in_cycle_ms: float    = 0.0

# --- Efficiency ---
var efficiency: float                = 1.0
var _eff_success: int                = 0
var _eff_wait: int                   = 0
var efficiency_history: Array[float] = []

# =============================================================================
func _ready() -> void:
	building_data       = GameData.get_building(building_key)
	is_mine             = building_key in GameData.MINES
	is_robot_factory    = (building_key == "robot_factory")
	is_charging_station = (building_key == "charging_station")
	is_base_station     = (building_key == "storage")
	max_hp              = building_data.get("hp", 5) * 10.0
	hp                  = max_hp
	max_input_slots     = building_data.get("input_slots", 0)
	max_output_slots    = building_data.get("output_slots", 0)
	produces            = building_data.get("produces", "")
	inputs_needed       = building_data.get("inputs", {})
	production_cycle_ms = float(building_data.get("production_cycle_ms", 3000))

	input_bins      = _empty_bins(max_input_slots)
	output_bins     = _empty_bins(max_output_slots)
	output_reserved = []
	for _i in range(max_output_slots):
		output_reserved.append(false)

	if is_robot_factory:
		for rtype in GameData.PRODUCIBLE_ROBOTS:
			robot_orders[rtype] = 0

	z_index = 5
	queue_redraw()

func _empty_bins(size: int) -> Array:
	var a: Array = []
	for i in range(size): a.append(null)
	return a

# =============================================================================
# ROBOT FACTORY SİPARİŞ KUYRUĞU
# =============================================================================

func add_robot_order(robot_type: String, delta_amount: int) -> void:
	if not is_robot_factory:
		return
	var cur: int = int(robot_orders.get(robot_type, 0))
	robot_orders[robot_type] = max(0, cur + delta_amount)
	queue_redraw()

func get_robot_order(robot_type: String) -> int:
	return int(robot_orders.get(robot_type, 0))

func get_total_robot_orders() -> int:
	var total := 0
	for k in robot_orders:
		total += int(robot_orders[k])
	return total

func get_next_robot_order() -> String:
	for rtype in GameData.PRODUCIBLE_ROBOTS:
		if int(robot_orders.get(rtype, 0)) > 0:
			return rtype
	return ""

# =============================================================================
# İNŞAAT MALZEME TESLİMATI (HQ → Şantiye)
# =============================================================================

func init_construction_materials(cost: Dictionary) -> void:
	materials_needed           = {}
	materials_pending_dispatch = {}
	materials_in_transit       = {}
	materials_delivered        = {}
	for res_type in cost:
		var amt: int = int(cost[res_type])
		if amt > 0:
			materials_needed[res_type]           = amt
			materials_pending_dispatch[res_type] = amt
			materials_in_transit[res_type]       = 0
			materials_delivered[res_type]        = 0
	queue_redraw()

func get_next_pending_material() -> String:
	for res_type in materials_pending_dispatch:
		if int(materials_pending_dispatch[res_type]) > 0:
			return res_type
	return ""

func reserve_material_dispatch(res_type: String) -> bool:
	var pend: int = int(materials_pending_dispatch.get(res_type, 0))
	if pend <= 0:
		return false
	materials_pending_dispatch[res_type] = pend - 1
	materials_in_transit[res_type] = int(materials_in_transit.get(res_type, 0)) + 1
	return true

func cancel_material_dispatch(res_type: String) -> void:
	var transit: int = int(materials_in_transit.get(res_type, 0))
	if transit > 0:
		materials_in_transit[res_type] = transit - 1
		materials_pending_dispatch[res_type] = int(materials_pending_dispatch.get(res_type, 0)) + 1

func deliver_construction_material(res_type: String) -> void:
	var transit: int = int(materials_in_transit.get(res_type, 0))
	if transit > 0:
		materials_in_transit[res_type] = transit - 1
	materials_delivered[res_type] = int(materials_delivered.get(res_type, 0)) + 1
	queue_redraw()

func all_materials_delivered() -> bool:
	if materials_needed.is_empty():
		return true
	for res_type in materials_needed:
		if int(materials_delivered.get(res_type, 0)) < int(materials_needed[res_type]):
			return false
	return true

func format_material_progress() -> String:
	if materials_needed.is_empty():
		return ""
	var parts: Array = []
	for res_type in materials_needed:
		var code = GameData.RESOURCES.get(res_type, {}).get("code", res_type)
		var deliv: int = int(materials_delivered.get(res_type, 0))
		var need: int  = int(materials_needed[res_type])
		parts.append("%s:%d/%d" % [code, deliv, need])
	return " ".join(parts)

# =============================================================================
# ÇİZİM
# =============================================================================

func _draw() -> void:
	var half := 14.0
	var body_color: Color = GameData.building_color(building_key)
	var font := ThemeDB.fallback_font
	var code: String = building_data.get("code", "?")

	if not is_constructed and not all_materials_delivered():
		draw_rect(Rect2(-half, -half, half * 2, half * 2), Color(0.12, 0.12, 0.15))
		draw_rect(Rect2(-half, -half, half * 2, half * 2), Color(0.95, 0.35, 0.15), false, 1.5)
		var corners := [
			Vector2(-half + 3, -half + 3),
			Vector2(half - 3, -half + 3),
			Vector2(-half + 3, half - 3),
			Vector2(half - 3, half - 3),
		]
		for c in corners:
			draw_circle(c, 2.5, Color(0.95, 0.30, 0.15))
		var text_size := font.get_string_size(code, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
		draw_string(font, Vector2(-text_size.x * 0.5, text_size.y * 0.35), code,
			HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.75, 0.75, 0.80))
		var total_need := 0
		var total_deliv := 0
		for k in materials_needed:
			total_need += int(materials_needed[k])
			total_deliv += int(materials_delivered.get(k, 0))
		var ratio: float = 0.0 if total_need <= 0 else clamp(float(total_deliv) / float(total_need), 0.0, 1.0)
		var bar_w := half * 2
		draw_rect(Rect2(-half, half + 2, bar_w, 4), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-half, half + 2, bar_w * ratio, 4), Color(0.95, 0.75, 0.20))
		return

	if not is_constructed:
		body_color = body_color.darkened(0.45)

	draw_rect(Rect2(-half, -half, half * 2, half * 2), body_color)
	var border_col := Color.BLACK
	if is_constructed and is_mine and not has_nearby_deposit:
		border_col = Color(0.95, 0.65, 0.10)
	elif is_constructed and is_charging_station:
		border_col = Color(0.25, 0.95, 0.85)
	draw_rect(Rect2(-half, -half, half * 2, half * 2), border_col, false, 2.0)

	var font_size := 13 if code.length() >= 2 else 15
	var text_size := font.get_string_size(code, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	draw_string(font, Vector2(-text_size.x * 0.5, text_size.y * 0.35), code,
		HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color.WHITE)

	if not is_constructed:
		var bar_w := half * 2
		draw_rect(Rect2(-half, half + 2, bar_w, 4), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-half, half + 2, bar_w * build_progress, 4), Color(0.3, 0.9, 0.3))
	else:
		# Output bin noktaları
		if produces != "" and produces != "robot" and produces != "tech":
			var filled := _count_output_filled()
			for i in range(min(filled, 8)):
				draw_circle(Vector2(-half + 3 + i * 3.5, -half - 4), 1.7,
					GameData.resource_color(produces))
		# Robot Factory üretim çubuğu / girdi uyarısı
		if is_robot_factory:
			if get_total_robot_orders() > 0:
				if _has_inputs():
					var p: float = clamp(time_in_cycle_ms / max(production_cycle_ms, 1.0), 0.0, 1.0)
					draw_rect(Rect2(-half, half + 2, half * 2, 3), Color(0.2, 0.2, 0.2))
					draw_rect(Rect2(-half, half + 2, half * 2 * p, 3), Color(0.25, 0.85, 0.95))
				else:
					draw_circle(Vector2(half - 2, -half + 2), 4.0, Color(0.95, 0.30, 0.20))
		# Maden yakınında kaynak yoksa uyarı
		if is_mine and not has_nearby_deposit:
			draw_circle(Vector2(half - 2, -half + 2), 4.5, Color(0.95, 0.60, 0.10))
		# Charging Station yeşil enerji noktası
		if is_charging_station:
			draw_circle(Vector2(0, -half - 4), 2.5, Color(0.25, 0.95, 0.85))

func _count_output_filled() -> int:
	var n := 0
	for s in output_bins:
		if s != null and is_instance_valid(s): n += 1
	return n

func count_output_filled() -> int:
	return _count_output_filled()

func count_input_filled() -> int:
	var n := 0
	for s in input_bins:
		if s != null and is_instance_valid(s): n += 1
	return n

func count_input_of_type(res_type: String) -> int:
	var n := 0
	for s in input_bins:
		if s != null and is_instance_valid(s) and s.resource_type == res_type:
			n += 1
	return n

func get_per_input_cap() -> int:
	if inputs_needed.is_empty():
		return max_input_slots
	return max(1, int(max_input_slots / inputs_needed.size()))

func get_effective_input_cap() -> int:
	"""Robot Factory yalnızca aktif sipariş sayısı kadar girdi çeker (boşta HQ Metal'ini tüketmez)."""
	var cap: int = get_per_input_cap()
	if is_robot_factory:
		return min(cap, get_total_robot_orders())
	return cap

func format_recipe() -> String:
	if inputs_needed.is_empty():
		return ""
	var in_parts: Array = []
	for res_type in inputs_needed:
		var code = GameData.RESOURCES.get(res_type, {}).get("code", res_type)
		in_parts.append("%d%s" % [int(inputs_needed[res_type]), code])
	var out_str: String = "Robot" if is_robot_factory else GameData.RESOURCES.get(produces, {}).get("code", produces)
	return "%s -> 1%s" % [" + ".join(in_parts), out_str]

func reserve_inbound(res_type: String) -> void:
	inbound_reserved[res_type] = int(inbound_reserved.get(res_type, 0)) + 1

func release_inbound(res_type: String) -> void:
	var cur: int = int(inbound_reserved.get(res_type, 0))
	if cur > 0:
		inbound_reserved[res_type] = cur - 1

func get_needed_inbound_resource(available_pool: Dictionary) -> String:
	"""Fabrikanın en az dolmuş girdi türünü dengeli seçer (Robot Factory sipariş yoksa 0 çeker)."""
	if inputs_needed.is_empty() or not is_constructed:
		return ""
	var cap: int = get_effective_input_cap()
	if cap <= 0:
		return ""
	var best_type: String = ""
	var best_count: int = 999999
	for res_type in inputs_needed:
		if int(available_pool.get(res_type, 0)) <= 0:
			continue
		var total_have: int = count_input_of_type(res_type) + int(inbound_reserved.get(res_type, 0))
		if total_have >= cap:
			continue
		if total_have < best_count:
			best_count = total_have
			best_type  = res_type
	return best_type

func format_input_breakdown() -> String:
	var parts: Array = []
	if not inputs_needed.is_empty():
		var cap: int = get_per_input_cap()
		for res_type in inputs_needed:
			var code = GameData.RESOURCES.get(res_type, {}).get("code", res_type)
			parts.append("%s:%d/%d" % [code, count_input_of_type(res_type), cap])
		return " ".join(parts)
	if is_base_station:
		var counts: Dictionary = {}
		for s in input_bins:
			if s != null and is_instance_valid(s):
				counts[s.resource_type] = int(counts.get(s.resource_type, 0)) + 1
		for res_type in counts:
			var code = GameData.RESOURCES.get(res_type, {}).get("code", res_type)
			parts.append("%s:%d" % [code, counts[res_type]])
		return "Boş" if parts.is_empty() else " ".join(parts)
	return ""

# =============================================================================
# GÜNCELLEME (GameManager çağırır)
# =============================================================================

func update(delta_ms: float) -> void:
	if not is_constructed or produces == "" or produces == "tech":
		return
	if is_mine:
		return
	if is_robot_factory:
		if get_total_robot_orders() <= 0 or not _has_inputs():
			time_in_cycle_ms = 0.0
			queue_redraw()
			return
		time_in_cycle_ms += delta_ms
		queue_redraw()
		if time_in_cycle_ms >= production_cycle_ms:
			time_in_cycle_ms = 0.0
			_attempt_production()
		return

	time_in_cycle_ms += delta_ms
	if time_in_cycle_ms >= production_cycle_ms:
		time_in_cycle_ms = 0.0
		_attempt_production()

# =============================================================================
# ÜRETİM (Fabrikalar + Robot Factory + Drill Robot Çıktısı)
# =============================================================================

func has_output_space() -> bool:
	return not _output_full()

func receive_mined_resource(res: GameResource) -> bool:
	if _output_full() or res == null:
		return false
	if res.get_parent() != self:
		if res.get_parent() != null:
			res.get_parent().remove_child(res)
		add_child(res)
	var idx = _add_to_output(res)
	if idx == -1:
		return false
	res.place_in_bin(self, idx)
	_eff_success += 1
	_update_efficiency()
	queue_redraw()
	emit_signal("production_completed", self, res.resource_type)
	return true

func _attempt_production() -> void:
	# --- Robot Factory ---
	if is_robot_factory:
		var next_robot: String = get_next_robot_order()
		if next_robot == "":
			return
		if not _has_inputs():
			_eff_wait += 1
			_update_efficiency()
			return
		_consume_inputs()
		robot_orders[next_robot] = max(0, int(robot_orders.get(next_robot, 0)) - 1)
		_eff_success += 1
		_update_efficiency()
		queue_redraw()
		emit_signal("robot_produced", self, next_robot)
		return

	# --- Standart Fabrika ---
	if _output_full():
		_eff_wait += 1
		_update_efficiency()
		return
	if not inputs_needed.is_empty():
		if not _has_inputs():
			_eff_wait += 1
			_update_efficiency()
			return
		_consume_inputs()

	var res = GameResource.new()
	res.resource_type = produces
	add_child(res)
	var idx = _add_to_output(res)
	res.place_in_bin(self, idx)

	_eff_success += 1
	_update_efficiency()
	queue_redraw()
	emit_signal("production_completed", self, produces)

func _output_full() -> bool:
	for s in output_bins:
		if s == null or not is_instance_valid(s): return false
	return true

func _has_inputs() -> bool:
	for rtype in inputs_needed:
		var need = inputs_needed[rtype]
		if count_input_of_type(rtype) < need:
			return false
	return true

func _consume_inputs() -> void:
	for rtype in inputs_needed:
		var remaining = inputs_needed[rtype]
		for i in range(input_bins.size()):
			if remaining <= 0: break
			if input_bins[i] != null and is_instance_valid(input_bins[i]) and input_bins[i].resource_type == rtype:
				input_bins[i].queue_free()
				input_bins[i] = null
				remaining -= 1

func _add_to_output(res: GameResource) -> int:
	for i in range(output_bins.size()):
		if output_bins[i] == null or not is_instance_valid(output_bins[i]):
			output_bins[i] = res
			return i
	return -1

# =============================================================================
# BİN YÖNETİMİ
# =============================================================================

func add_to_input_bin(res: GameResource) -> int:
	for i in range(input_bins.size()):
		if input_bins[i] == null or not is_instance_valid(input_bins[i]):
			if res.get_parent() != self:
				if res.get_parent() != null:
					res.get_parent().remove_child(res)
				add_child(res)
			input_bins[i] = res
			res.delivered_to_bin(self, i)
			_eff_success += 1
			_update_efficiency()
			queue_redraw()
			return i
	return -1

func reserve_output_bin(index: int) -> bool:
	if index < 0 or index >= output_bins.size():
		return false
	if output_bins[index] == null or not is_instance_valid(output_bins[index]):
		return false
	if output_reserved[index]:
		return false
	output_reserved[index] = true
	return true

func release_output_bin(index: int) -> void:
	if index >= 0 and index < output_reserved.size():
		output_reserved[index] = false

func remove_from_output_bin(index: int) -> GameResource:
	if index < 0 or index >= output_bins.size(): return null
	output_reserved[index] = false
	var res = output_bins[index]
	if res != null and is_instance_valid(res):
		output_bins[index] = null
		res.pick_up_by_robot()
		queue_redraw()
		return res
	output_bins[index] = null
	return null

func get_available_output() -> int:
	for i in range(output_bins.size()):
		if output_bins[i] != null and is_instance_valid(output_bins[i]) and not output_reserved[i]:
			return i
	return -1

func count_unreserved_output() -> int:
	var n := 0
	for i in range(output_bins.size()):
		if output_bins[i] != null and is_instance_valid(output_bins[i]) and not output_reserved[i]:
			n += 1
	return n

func get_total_inbound_reserved() -> int:
	var total := 0
	for k in inbound_reserved:
		total += int(inbound_reserved[k])
	return total

func has_input_space(res_type: String) -> bool:
	var free_slots: int = max_input_slots - count_input_filled() - get_total_inbound_reserved()
	if free_slots <= 0:
		return false
	if is_base_station or inputs_needed.is_empty():
		return true
	if res_type != "" and res_type in inputs_needed:
		var cap: int = get_effective_input_cap()
		if cap <= 0:
			return false
		var total_have: int = count_input_of_type(res_type) + int(inbound_reserved.get(res_type, 0))
		return total_have < cap
	return true

# =============================================================================
# VERİMLİLİK
# =============================================================================

func _update_efficiency() -> void:
	var total = _eff_success + _eff_wait
	efficiency = 1.0 if total == 0 else float(_eff_success) / float(total)
	efficiency_history.push_front(efficiency)
	if efficiency_history.size() > 50: efficiency_history.pop_back()
	_eff_success = 0
	_eff_wait    = 0
	emit_signal("efficiency_changed", self, efficiency)

# =============================================================================
# HASAR / TAMİR / İNŞAAT
# =============================================================================

func take_damage(amount: float) -> void:
	hp = max(0.0, hp - amount)
	if hp <= 0.0:
		emit_signal("building_destroyed", self)
		queue_free()

func repair(amount: float) -> void:
	hp = min(max_hp, hp + amount)

func complete_construction() -> void:
	is_constructed = true
	build_progress = 1.0
	materials_needed.clear()
	materials_pending_dispatch.clear()
	materials_in_transit.clear()
	materials_delivered.clear()
	queue_redraw()

func update_build_progress(p: float) -> void:
	build_progress = clamp(p, 0.0, 1.0)
	queue_redraw()
