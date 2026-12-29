# =============================================================================
# Building.gd — Bina temel sınıfı
# İnşaat malzeme teslimatı + Maden robotu çıktısı + Fabrika üretim döngüsü
# =============================================================================

class_name Building
extends Node2D

signal production_completed(building, resource_type: String)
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

# --- İnşaat ---
var assigned_worker: Robot    = null   # inşaatı yapan build robotu
var construction_started: bool = false # build robot vardığında true olur

# İnşaat için HQ'dan taşınması gereken malzemeler
var materials_needed: Dictionary           = {}
var materials_pending_dispatch: Dictionary = {}
var materials_in_transit: Dictionary       = {}
var materials_delivered: Dictionary        = {}

# --- Maden binası durumu ---
var assigned_miner: Robot     = null   # bu madende çalışan madenci robot
var has_nearby_deposit: bool  = true   # yakında uygun kaynak yatağı var mı?

var hp: float     = 0.0
var max_hp: float = 0.0

# --- Bin sistemi ---
var input_bins: Array  = []
var output_bins: Array = []
var max_input_slots: int  = 0
var max_output_slots: int = 0

# --- Üretim ---
var produces: String          = ""
var inputs_needed: Dictionary = {}
var production_cycle_ms: float = 3000.0
var time_in_cycle_ms: float    = 0.0

# --- Efficiency ---
var efficiency: float           = 1.0
var _eff_success: int           = 0
var _eff_wait: int              = 0
var efficiency_history: Array[float] = []

# =============================================================================
func _ready() -> void:
	building_data       = GameData.get_building(building_key)
	is_mine             = building_key in GameData.MINES
	max_hp              = building_data.get("hp", 5) * 10.0
	hp                  = max_hp
	max_input_slots     = building_data.get("input_slots", 0)
	max_output_slots    = building_data.get("output_slots", 0)
	produces            = building_data.get("produces", "")
	inputs_needed       = building_data.get("inputs", {})
	production_cycle_ms = float(building_data.get("production_cycle_ms", 3000))

	input_bins  = _empty_bins(max_input_slots)
	output_bins = _empty_bins(max_output_slots)

	z_index = 5  # zeminin üstünde
	queue_redraw()

func _empty_bins(size: int) -> Array:
	var a: Array = []
	for i in range(size): a.append(null)
	return a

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
# ÇİZİM (kod-sprite: şantiye / bina gövdesi / durum göstergeleri)
# =============================================================================

func _draw() -> void:
	var half := 14.0
	var body_color: Color = GameData.building_color(building_key)
	var font := ThemeDB.fallback_font
	var code: String = building_data.get("code", "?")

	if not is_constructed and not all_materials_delivered():
		# Şantiye alanı: koyu zemin + 4 köşede kırmızı/turuncu inşaat konisi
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
		var text_size := font.get_string_size(code, HORIZONTAL_ALIGNMENT_CENTER, -1, 13)
		draw_string(font, Vector2(-text_size.x * 0.5, text_size.y * 0.35), code,
			HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0.75, 0.75, 0.80))
		# Teslim edilen malzeme ilerleme çubuğu (sarı)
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

	# İnşaat aşamasındaysa soluk göster
	if not is_constructed:
		body_color = body_color.darkened(0.45)

	# Bina gövdesi
	draw_rect(Rect2(-half, -half, half * 2, half * 2), body_color)
	var border_col := Color.BLACK
	if is_constructed and is_mine and not has_nearby_deposit:
		border_col = Color(0.95, 0.65, 0.10)  # yakında uygun maden yok uyarısı
	draw_rect(Rect2(-half, -half, half * 2, half * 2), border_col, false, 2.0)

	# Kod harfi
	var font_size := 15
	var text_size := font.get_string_size(code, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	draw_string(font, Vector2(-text_size.x * 0.5, text_size.y * 0.35), code,
		HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color.WHITE)

	# İnşaat ilerleme çubuğu
	if not is_constructed:
		var bar_w := half * 2
		draw_rect(Rect2(-half, half + 2, bar_w, 4), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-half, half + 2, bar_w * build_progress, 4), Color(0.3, 0.9, 0.3))
	else:
		# Output bin dolu sayısı (küçük renkli noktalar)
		var filled := _count_output_filled()
		for i in range(min(filled, 8)):
			draw_circle(Vector2(-half + 3 + i * 3.5, -half - 4), 1.7,
				GameData.resource_color(produces))
		# Maden yakınında kaynak yoksa köşede uyarı işareti
		if is_mine and not has_nearby_deposit:
			draw_circle(Vector2(half - 2, -half + 2), 4.5, Color(0.95, 0.60, 0.10))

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

# =============================================================================
# GÜNCELLEME (GameManager çağırır)
# =============================================================================

func update(delta_ms: float) -> void:
	if not is_constructed or produces == "" or produces == "tech":
		return
	# Maden binaları artık kendi kendine değil, Madenci (Mining) Robot tarafından doldurulur!
	if is_mine:
		return
	time_in_cycle_ms += delta_ms
	if time_in_cycle_ms >= production_cycle_ms:
		time_in_cycle_ms = 0.0
		_attempt_production()

# =============================================================================
# ÜRETİM (Fabrikalar + Madenci Robot Çıktısı)
# =============================================================================

func has_output_space() -> bool:
	return not _output_full()

func receive_mined_resource(res: GameResource) -> bool:
	"""Madenci robotun kazıp getirdiği kaynağı maden binasının çıkış deposuna koyar."""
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
		var found = 0
		for s in input_bins:
			if s != null and is_instance_valid(s) and s.resource_type == rtype:
				found += 1
		if found < need: return false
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
# BİN YÖNETİMİ (Robot'lar çağırır)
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
			return i
	return -1

func remove_from_output_bin(index: int) -> GameResource:
	if index < 0 or index >= output_bins.size(): return null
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
		if output_bins[i] != null and is_instance_valid(output_bins[i]):
			return i
	return -1

func has_input_space(_res_type: String) -> bool:
	for s in input_bins:
		if s == null or not is_instance_valid(s): return true
	return false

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
