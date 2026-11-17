extends RefCounted
## Render the live board canvas before the original 3D actors so their
## materials blend directly with it in the existing spatial render target.

const BOARD_BACKGROUND = preload("res://shaders/native_spatial_board_background.gdshader")
const BACKGROUND_LAYER := -1

static func requested() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility" \
		and OS.get_cmdline_user_args().has("--single-spatial-composite")

static func install(viewport: SubViewport, board: Texture2D) -> bool:
	var environment := viewport.find_world_3d().environment
	if environment == null or board == null:
		return false

	var material := ShaderMaterial.new()
	material.shader = BOARD_BACKGROUND
	var backdrop := TextureRect.new()
	backdrop.name = "LiveBoardBeforeActors"
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	backdrop.texture = board
	backdrop.material = material

	var layer := CanvasLayer.new()
	layer.name = "SpatialBoardBackground"
	layer.layer = BACKGROUND_LAYER
	viewport.add_child(layer)
	layer.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	environment.background_mode = Environment.BG_CANVAS
	environment.background_canvas_max_layer = BACKGROUND_LAYER
	viewport.transparent_bg = false
	return true
