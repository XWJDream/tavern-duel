extends "res://scripts/game.gd"

var cost_scans := 0

func _sync_native_card_costs():
	cost_scans += 1
	super._sync_native_card_costs()
