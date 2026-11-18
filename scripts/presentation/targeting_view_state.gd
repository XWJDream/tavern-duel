extends Resource
const Cue = preload("res://scripts/presentation/targeting_cue.gd")
## Final targeting presentation facts. No match, rules or live targets are retained.
@export var enabled := false
@export var elapsed := 0.0
@export var aim: Cue = Cue.new()
@export var rejections: Array[Cue] = []
