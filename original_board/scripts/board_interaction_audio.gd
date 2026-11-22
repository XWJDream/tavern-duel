extends RefCounted

static func stop_players(players: Array) -> void:
 for entry in players:
  var player = entry.player if typeof(entry) == TYPE_DICTIONARY else entry
  if is_instance_valid(player):
   player.stop()
   player.queue_free()
 players.clear()
