extends Node

signal progression_changed
signal scrap_changed(new_amount: int)

const PAINT_NAMES: Array[String] = [
	"Pit Orange",
	"Cobalt Blue",
	"Toxic Lime",
	"Chrome Gold",
	"Crimson Red",
]

const PAINT_COLORS: Array[Color] = [
	Color(0.9, 0.45, 0.12, 1.0),
	Color(0.2, 0.55, 0.95, 1.0),
	Color(0.25, 0.85, 0.35, 1.0),
	Color(0.94, 0.78, 0.25, 1.0),
	Color(0.88, 0.2, 0.32, 1.0),
]

const VISOR_NAMES: Array[String] = [
	"Cyan Pulse",
	"Amber Optic",
	"Hunter Red",
	"Ion Violet",
]

const VISOR_COLORS: Array[Color] = [
	Color(0.2, 0.92, 1.0, 1.0),
	Color(1.0, 0.75, 0.18, 1.0),
	Color(1.0, 0.22, 0.28, 1.0),
	Color(0.75, 0.35, 1.0, 1.0),
]

const UPGRADE_CATALOG: Dictionary = {
	"pneumatic_torque": {
		"title": "Pneumatic Torque",
		"desc": "+30% Wrench, Welder & Brush speed",
		"max_level": 3,
		"base_cost": 50,
	},
	"high_pressure_nozzle": {
		"title": "High-Pressure Nozzle",
		"desc": "+35% Extinguisher power & knockback",
		"max_level": 3,
		"base_cost": 45,
	},
	"mag_grip_boots": {
		"title": "Mag-Grip Boots",
		"desc": "Higher slip resistance on oil slicks",
		"max_level": 3,
		"base_cost": 40,
	},
	"turbo_solvent": {
		"title": "Turbo Solvent Tank",
		"desc": "+50% faster shop rag washing",
		"max_level": 3,
		"base_cost": 35,
	},
}

const COSMETIC_COST: int = 40

var scrap_credits: int = 120
var upgrades: Dictionary = {
	"pneumatic_torque": 0,
	"high_pressure_nozzle": 0,
	"mag_grip_boots": 0,
	"turbo_solvent": 0,
}
var unlocked_paints: Array = [0]
var unlocked_visors: Array = [0]
var peer_cosmetics: Dictionary = {}


func _ready() -> void:
	set_multiplayer_authority(1)
	if NetworkManager != null:
		NetworkManager.player_connected.connect(_on_player_connected)


func _on_player_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_ensure_peer_cosmetics(peer_id)
		_sync_full_state.rpc_id(peer_id, scrap_credits, upgrades, unlocked_paints, unlocked_visors, peer_cosmetics)


func _ensure_peer_cosmetics(peer_id: int) -> void:
	if not peer_cosmetics.has(peer_id):
		peer_cosmetics[peer_id] = {
			"paint": peer_id % PAINT_COLORS.size(),
			"visor": 0,
		}


func award_scrap(amount: int, reason: String = "") -> void:
	if not multiplayer.is_server() or amount <= 0:
		return
	scrap_credits += amount
	if not reason.is_empty():
		print("[Progression] +%d scrap (%s) -> total %d" % [amount, reason, scrap_credits])
	_broadcast_state()


func get_upgrade_level(upgrade_id: String) -> int:
	return int(upgrades.get(upgrade_id, 0))


func get_upgrade_cost(upgrade_id: String) -> int:
	var info: Dictionary = UPGRADE_CATALOG.get(upgrade_id, {})
	if info.is_empty():
		return 9999
	var level := get_upgrade_level(upgrade_id)
	return int(info["base_cost"]) * (level + 1)


func get_repair_speed_multiplier() -> float:
	return 1.0 + 0.30 * float(get_upgrade_level("pneumatic_torque"))


func get_extinguisher_power_multiplier() -> float:
	return 1.0 + 0.35 * float(get_upgrade_level("high_pressure_nozzle"))


func get_slip_threshold_bonus() -> float:
	return 1.2 * float(get_upgrade_level("mag_grip_boots"))


func get_slip_duration_multiplier() -> float:
	return maxf(0.4, 1.0 - 0.18 * float(get_upgrade_level("mag_grip_boots")))


func get_solvent_speed_multiplier() -> float:
	return 1.0 + 0.50 * float(get_upgrade_level("turbo_solvent"))


func is_paint_unlocked(index: int) -> bool:
	return index in unlocked_paints


func is_visor_unlocked(index: int) -> bool:
	return index in unlocked_visors


func get_peer_paint_color(peer_id: int) -> Color:
	var entry: Dictionary = peer_cosmetics.get(peer_id, {})
	var idx := int(entry.get("paint", peer_id % PAINT_COLORS.size()))
	idx = clampi(idx, 0, PAINT_COLORS.size() - 1)
	return PAINT_COLORS[idx]


func get_peer_visor_color(peer_id: int) -> Color:
	var entry: Dictionary = peer_cosmetics.get(peer_id, {})
	var idx := int(entry.get("visor", 0))
	idx = clampi(idx, 0, VISOR_COLORS.size() - 1)
	return VISOR_COLORS[idx]


func get_peer_paint_index(peer_id: int) -> int:
	var entry: Dictionary = peer_cosmetics.get(peer_id, {})
	return clampi(int(entry.get("paint", peer_id % PAINT_COLORS.size())), 0, PAINT_COLORS.size() - 1)


func get_peer_visor_index(peer_id: int) -> int:
	var entry: Dictionary = peer_cosmetics.get(peer_id, {})
	return clampi(int(entry.get("visor", 0)), 0, VISOR_COLORS.size() - 1)


@rpc("any_peer", "call_local", "reliable")
func request_buy_upgrade(upgrade_id: String) -> void:
	if not multiplayer.is_server():
		return
	var info: Dictionary = UPGRADE_CATALOG.get(upgrade_id, {})
	if info.is_empty():
		return
	var level := get_upgrade_level(upgrade_id)
	var max_level := int(info["max_level"])
	if level >= max_level:
		return
	var cost := get_upgrade_cost(upgrade_id)
	if scrap_credits < cost:
		return

	scrap_credits -= cost
	upgrades[upgrade_id] = level + 1
	print("[Progression] Purchased %s Lv.%d for %d scrap" % [upgrade_id, level + 1, cost])
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func request_select_cosmetic(kind: String, index: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_ensure_peer_cosmetics(sender_id)

	if kind == "paint":
		if index < 0 or index >= PAINT_COLORS.size():
			return
		if not is_paint_unlocked(index):
			if scrap_credits < COSMETIC_COST:
				return
			scrap_credits -= COSMETIC_COST
			unlocked_paints.append(index)
		peer_cosmetics[sender_id]["paint"] = index
	elif kind == "visor":
		if index < 0 or index >= VISOR_COLORS.size():
			return
		if not is_visor_unlocked(index):
			if scrap_credits < COSMETIC_COST:
				return
			scrap_credits -= COSMETIC_COST
			unlocked_visors.append(index)
		peer_cosmetics[sender_id]["visor"] = index
	else:
		return

	_broadcast_state()


func _broadcast_state() -> void:
	_sync_full_state.rpc(scrap_credits, upgrades, unlocked_paints, unlocked_visors, peer_cosmetics)


@rpc("authority", "call_local", "reliable")
func _sync_full_state(credits: int, synced_upgrades: Dictionary, paints: Array, visors: Array, synced_cosmetics: Dictionary) -> void:
	scrap_credits = credits
	upgrades = synced_upgrades.duplicate(true)
	unlocked_paints = paints.duplicate()
	unlocked_visors = visors.duplicate()
	peer_cosmetics = synced_cosmetics.duplicate(true)
	scrap_changed.emit(scrap_credits)
	progression_changed.emit()
