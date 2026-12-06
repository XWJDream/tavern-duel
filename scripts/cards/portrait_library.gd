extends RefCounted
## Indexed portraits preserve the compatibility art slots. Repeated source IDs
## share immutable raw/cropped textures; callers may change their own slot lists.
const Catalog = preload("res://scripts/cards/card_catalog.gd")
const CardArt = preload("res://scripts/card_art.gd")
const CircleMask = preload("res://scripts/portrait_circle_mask.gd")
var portraits: Array[Texture2D] = []
var raw_portraits: Array[Texture2D] = []
var missing_portrait_indices: Array[int] = []
var _by_source: Dictionary = {}

func load_catalog(catalog: Catalog, artwork: CardArt = null) -> void:
	load_slots(catalog.get_portrait_ids(), catalog.portrait_root, artwork)

func load_slots(ids: Array[String], portrait_root: String, artwork: CardArt = null) -> void:
	portraits.clear()
	raw_portraits.clear()
	missing_portrait_indices.clear()
	var edition := artwork.edition if artwork != null else ""
	for source_id in ids:
		var base_path := portrait_root.path_join(source_id)
		var key := [base_path, edition]
		if not _by_source.has(key):
			var selected := artwork.texture(source_id) if artwork != null else null
			_by_source[key] = _load_source(base_path, selected)
		var source: Dictionary = _by_source[key]
		if source.missing:
			missing_portrait_indices.append(raw_portraits.size())
			push_warning("Missing original portrait: " + source_id)
		raw_portraits.append(source.raw)
		portraits.append(source.cropped)

func clear_cache() -> void:
	_by_source.clear()

func _load_source(base_path: String, selected: Texture2D) -> Dictionary:
	var texture := selected
	if texture == null:
		var path := base_path + ".png"
		if not ResourceLoader.exists(path):
			path = base_path + ".webp"
		if ResourceLoader.exists(path):
			texture = load(path) as Texture2D
	var missing := texture == null
	var cell: Image
	if missing:
		cell = Image.create(256, 256, false, Image.FORMAT_RGBA8)
		cell.fill(Color("302739"))
	else:
		cell = texture.get_image()
	cell.convert(Image.FORMAT_RGBA8)
	var raw := selected if selected != null else ImageTexture.create_from_image(cell.duplicate())
	CircleMask.apply(cell)
	return {"raw": raw, "cropped": ImageTexture.create_from_image(cell), "missing": missing}
