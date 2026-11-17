@tool
extends Node3D
## Editable board geometry. Runtime controllers bind to the source IDs on nodes.
const Definition = preload("res://original_board/scripts/board_definition.gd")
@export var definition: Definition
@export_node_path("Node3D") var geometry_path := NodePath("Geometry")
@export_node_path("Node3D") var camera_rig_path := NodePath("Cameras")
@export_node_path("Camera3D") var camera_path := NodePath("Cameras/Camera3D")
@export_node_path("DirectionalLight3D") var light_path: NodePath
