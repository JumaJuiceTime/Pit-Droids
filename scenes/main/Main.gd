extends Node3D

@export var player_scene: PackedScene
@onready var players_container: Node3D = $Players


func _ready() -> void:
	NetworkManager.player_connected.connect(_on_player_connected)
	NetworkManager.player_disconnected.connect(_on_player_disconnected)

	if _has_active_enet_server():
		_spawn_player(1)
		for id in multiplayer.get_peers():
			_spawn_player(id)


func _has_active_enet_server() -> bool:
	return multiplayer.multiplayer_peer is ENetMultiplayerPeer and multiplayer.is_server()


func _on_player_connected(peer_id: int) -> void:
	if _has_active_enet_server():
		_spawn_player(peer_id)


func _on_player_disconnected(peer_id: int) -> void:
	if _has_active_enet_server():
		_despawn_player(peer_id)


func _spawn_player(peer_id: int) -> void:
	if player_scene == null:
		push_warning("Main: player_scene is not assigned.")
		return
	if players_container.has_node(str(peer_id)):
		return

	var player := player_scene.instantiate() as DroidPlayer
	player.name = str(peer_id)
	player.position = Vector3((peer_id % 4) * 2.0 - 3.0, 1.0, 5.5)
	players_container.add_child(player)


func _despawn_player(peer_id: int) -> void:
	var player := players_container.get_node_or_null(str(peer_id))
	if player:
		player.queue_free()
