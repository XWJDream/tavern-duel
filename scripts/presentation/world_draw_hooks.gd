extends RefCounted
## Explicit compatibility boundaries; the renderer does not retain these callbacks.
## Each callback receives the active CanvasItem. unit additionally receives an
## opaque actor dictionary prepared by the adapter.
var turn_ui: Callable
var staged_ground_shadows: Callable
var unit: Callable
var hand_underlay: Callable
var post_spatial: Callable
