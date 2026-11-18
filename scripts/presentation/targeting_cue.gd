extends Resource
## One ordered arrow/marker pair, prepared from interaction or rejection facts.
enum Marker { NONE, RETICLE, PROHIBITED }
@export var arrow_visible := false
@export var origin := Vector2.ZERO
@export var endpoint := Vector2.ZERO
@export var arrow_alpha := 1.0
@export var invalid := false
@export var locked := false
@export_enum("None", "Reticle", "Prohibited") var marker_kind: int = Marker.NONE
@export var marker_position := Vector2.ZERO
@export var marker_alpha := 1.0
@export var marker_scale := 1.0
