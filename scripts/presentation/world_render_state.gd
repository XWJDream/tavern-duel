extends Resource
const DrawResources = preload("res://scripts/presentation/draw_resources.gd")
const Hand = preload("res://scripts/presentation/world_hand_view.gd")
const Hero = preload("res://scripts/presentation/world_hero_view.gd")
const Mana = preload("res://scripts/presentation/world_mana_view.gd")
const Deck = preload("res://scripts/presentation/world_deck_view.gd")
const DropZone = preload("res://scripts/presentation/world_drop_zone_view.gd")
## The world pass consumes final presentation facts, without a match or rule host.
@export var resources: DrawResources = DrawResources.new()
@export var shake_offset := Vector2.ZERO
@export var opponent_hand: Hand = Hand.new()
## Ordered back-to-front by the adapter (opponent, then friendly).
@export var heroes: Array[Hero] = []
@export var mana: Mana = Mana.new()
## Preserve the previous friendly-then-opponent deck order.
@export var decks: Array[Deck] = []
@export var drop_zone: DropZone = DropZone.new()
@export var has_spatial_layer := false
## Temporary actor compatibility payloads. The renderer never reads their keys.
var settled_units: Array[Dictionary] = []
var animating_units: Array[Dictionary] = []
