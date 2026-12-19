class_name GarageShopTerminal
extends Area3D

@onready var shop_canvas: CanvasLayer = $ShopCanvas
@onready var scrap_label: Label = $ShopCanvas/CenterContainer/PanelContainer/MarginContainer/VBoxContainer/HeaderBar/ScrapLabel
@onready var close_button: Button = $ShopCanvas/CenterContainer/PanelContainer/MarginContainer/VBoxContainer/HeaderBar/CloseButton
@onready var upgrades_list: VBoxContainer = $ShopCanvas/CenterContainer/PanelContainer/MarginContainer/VBoxContainer/Columns/UpgradesPanel/UpgradesList
@onready var paint_list: HFlowContainer = $ShopCanvas/CenterContainer/PanelContainer/MarginContainer/VBoxContainer/Columns/CosmeticsPanel/PaintFlow
@onready var visor_list: HFlowContainer = $ShopCanvas/CenterContainer/PanelContainer/MarginContainer/VBoxContainer/Columns/CosmeticsPanel/VisorFlow
@onready var terminal_label: Label3D = get_node_or_null("TerminalLabel")


func _ready() -> void:
	shop_canvas.visible = false
	close_button.pressed.connect(close_shop)
	if PlayerProgression != null:
		PlayerProgression.progression_changed.connect(_on_progression_changed)
	_update_terminal_sign()


func _input(event: InputEvent) -> void:
	if not shop_canvas.visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact"):
		close_shop()
		get_viewport().set_input_as_handled()


func open_shop() -> void:
	shop_canvas.visible = true
	if not is_in_group("modal_ui_open"):
		add_to_group("modal_ui_open")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rebuild_shop_ui()


func close_shop() -> void:
	shop_canvas.visible = false
	if is_in_group("modal_ui_open"):
		remove_from_group("modal_ui_open")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_progression_changed() -> void:
	_update_terminal_sign()
	if shop_canvas.visible:
		_rebuild_shop_ui()


func _update_terminal_sign() -> void:
	if terminal_label == null or PlayerProgression == null:
		return
	terminal_label.text = "GARAGE SHOP TERMINAL\n[E] Open Store (%d Scrap)" % PlayerProgression.scrap_credits


func _rebuild_shop_ui() -> void:
	if PlayerProgression == null:
		return

	var credits: int = PlayerProgression.scrap_credits
	scrap_label.text = "SCRAP: %d CR" % credits

	for child in upgrades_list.get_children():
		child.queue_free()
	for child in paint_list.get_children():
		child.queue_free()
	for child in visor_list.get_children():
		child.queue_free()

	for upgrade_id in PlayerProgression.UPGRADE_CATALOG.keys():
		var info: Dictionary = PlayerProgression.UPGRADE_CATALOG[upgrade_id]
		var level: int = PlayerProgression.get_upgrade_level(upgrade_id)
		var max_level: int = int(info["max_level"])
		var cost: int = PlayerProgression.get_upgrade_cost(upgrade_id)

		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var text_col := VBoxContainer.new()
		text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var title_lbl := Label.new()
		title_lbl.text = "%s (Lv.%d/%d)" % [info["title"], level, max_level]
		text_col.add_child(title_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = str(info["desc"])
		desc_lbl.modulate = Color(0.75, 0.8, 0.86, 1.0)
		text_col.add_child(desc_lbl)

		row.add_child(text_col)

		var buy_btn := Button.new()
		buy_btn.custom_minimum_size = Vector2(115, 42)
		if level >= max_level:
			buy_btn.text = "MAXED"
			buy_btn.disabled = true
		else:
			buy_btn.text = "Buy (%d CR)" % cost
			buy_btn.disabled = credits < cost
			buy_btn.pressed.connect(func(): PlayerProgression.request_buy_upgrade.rpc_id(1, upgrade_id))
		row.add_child(buy_btn)
		upgrades_list.add_child(row)

	var local_peer_id := multiplayer.get_unique_id()
	var equipped_paint: int = PlayerProgression.get_peer_paint_index(local_peer_id)
	for i in range(PlayerProgression.PAINT_NAMES.size()):
		var btn := Button.new()
		var unlocked: bool = PlayerProgression.is_paint_unlocked(i)
		var is_equipped: bool = equipped_paint == i
		if is_equipped:
			btn.text = "[Equipped] %s" % PlayerProgression.PAINT_NAMES[i]
			btn.disabled = true
		elif unlocked:
			btn.text = "Equip %s" % PlayerProgression.PAINT_NAMES[i]
		else:
			btn.text = "%s (%d CR)" % [PlayerProgression.PAINT_NAMES[i], PlayerProgression.COSMETIC_COST]
			btn.disabled = credits < PlayerProgression.COSMETIC_COST
		btn.modulate = PlayerProgression.PAINT_COLORS[i].lerp(Color.WHITE, 0.45)
		btn.pressed.connect(func(): PlayerProgression.request_select_cosmetic.rpc_id(1, "paint", i))
		paint_list.add_child(btn)

	var equipped_visor: int = PlayerProgression.get_peer_visor_index(local_peer_id)
	for i in range(PlayerProgression.VISOR_NAMES.size()):
		var btn := Button.new()
		var unlocked: bool = PlayerProgression.is_visor_unlocked(i)
		var is_equipped: bool = equipped_visor == i
		if is_equipped:
			btn.text = "[Equipped] %s" % PlayerProgression.VISOR_NAMES[i]
			btn.disabled = true
		elif unlocked:
			btn.text = "Equip %s" % PlayerProgression.VISOR_NAMES[i]
		else:
			btn.text = "%s (%d CR)" % [PlayerProgression.VISOR_NAMES[i], PlayerProgression.COSMETIC_COST]
			btn.disabled = credits < PlayerProgression.COSMETIC_COST
		btn.modulate = PlayerProgression.VISOR_COLORS[i].lerp(Color.WHITE, 0.45)
		btn.pressed.connect(func(): PlayerProgression.request_select_cosmetic.rpc_id(1, "visor", i))
		visor_list.add_child(btn)
