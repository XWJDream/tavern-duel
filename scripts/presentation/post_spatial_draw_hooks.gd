extends RefCounted
## Temporary actor/card compatibility boundaries supplied for one draw pass.
## Every hook receives the active CanvasItem; unit_status and card additionally
## receive opaque dictionaries, and card receives its prepared draw index.
var unit_status: Callable
var staged_cards: Callable
var card: Callable
var hover_type_label: Callable
var targeting: Callable
var flow_ui: Callable
