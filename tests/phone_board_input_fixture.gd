extends "res://scripts/game.gd"

var target_queries := 0

func target_at(pos: Vector2, side: int) -> Dictionary:
	target_queries += 1
	return super.target_at(pos, side)
