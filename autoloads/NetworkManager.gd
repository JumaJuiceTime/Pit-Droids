extends Node

signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal server_disconnected

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 4

var peer: ENetMultiplayerPeer


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	# Auto-host or auto-join when using Godot's "Customize Run Instances"
	var args := OS.get_cmdline_args()
	if "--host" in args:
		call_deferred("host_game")
	elif "--join" in args:
		await get_tree().create_timer(0.4).timeout
		join_game("127.0.0.1")


func host_game(port: int = DEFAULT_PORT) -> Error:
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		push_error("Failed to host server: %s" % error_string(err))
		return err
	multiplayer.multiplayer_peer = peer
	print("[Network] Hosting on port %d (Peer ID: 1)" % port)
	player_connected.emit(1)
	return OK


func join_game(address: String = "127.0.0.1", port: int = DEFAULT_PORT) -> Error:
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		push_error("Failed to join server: %s" % error_string(err))
		return err
	multiplayer.multiplayer_peer = peer
	print("[Network] Connecting to %s:%d..." % [address, port])
	return OK


func _on_peer_connected(id: int) -> void:
	print("[Network] Peer connected: %d" % id)
	player_connected.emit(id)


func _on_peer_disconnected(id: int) -> void:
	print("[Network] Peer disconnected: %d" % id)
	player_disconnected.emit(id)


func _on_server_disconnected() -> void:
	print("[Network] Disconnected from server.")
	multiplayer.multiplayer_peer = null
	server_disconnected.emit()
