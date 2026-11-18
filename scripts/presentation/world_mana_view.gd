extends Resource
const Gem = preload("res://scripts/presentation/world_mana_gem.gd")
@export var visible := false
@export var friendly_text := ""
@export var opposing_text := ""
@export var crystals: Array[Gem] = []
