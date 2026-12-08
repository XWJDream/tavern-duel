extends SceneTree
const Catalog=preload("res://scripts/cards/card_catalog.gd")
const PortraitLibrary=preload("res://scripts/cards/portrait_library.gd")
const CircleMask=preload("res://scripts/portrait_circle_mask.gd")
const CardArt = preload("res://scripts/card_art.gd")

func _initialize():
	var catalog=Catalog.new()
	var library=PortraitLibrary.new()
	library.load_catalog(catalog)
	var ids=catalog.get_portrait_ids()
	assert(library.portraits.size()==58 and library.raw_portraits.size()==58)
	assert(library.missing_portrait_indices.is_empty(),"Packaged original art is available")
	var by_id:Dictionary={}
	for index in ids.size():
		if by_id.has(ids[index]):
			var previous:int=by_id[ids[index]]
			assert(library.raw_portraits[index]==library.raw_portraits[previous],"Duplicate art slots share raw texture")
			assert(library.portraits[index]==library.portraits[previous],"Duplicate art slots share cropped texture")
		else:
			by_id[ids[index]]=index
	# Independent baseline: decode the original PNG/WebP and run the old scalar
	# mask; compare every pixel for one hero, a repeated minion and a spell.
	for index in [0,8,16,56]:
		var path=catalog.portrait_root.path_join(ids[index])+".png"
		if not ResourceLoader.exists(path):path=catalog.portrait_root.path_join(ids[index])+".webp"
		var expected:Image=(load(path) as Texture2D).get_image()
		expected.convert(Image.FORMAT_RGBA8)
		var raw:Image=library.raw_portraits[index].get_image()
		assert(raw.get_data()==expected.get_data(),"Raw original pixels are preserved")
		CircleMask.legacy(expected)
		var cropped:Image=library.portraits[index].get_image()
		assert(cropped.get_data()==expected.get_data(),"Cropped pixels match original scalar arithmetic")
	var first=library.raw_portraits[0]
	library.load_catalog(catalog)
	assert(library.raw_portraits[0]==first,"Reload reuses immutable textures")
	var old_list=library.raw_portraits.duplicate()
	old_list[0]=null
	assert(library.raw_portraits[0]==first,"Caller-owned slot list does not mutate the cache")
	var missing_ids:Array[String]=["__missing_portrait_fixture__","__missing_portrait_fixture__"]
	library.load_slots(missing_ids,catalog.portrait_root)
	assert(library.missing_portrait_indices==[0,1],"Every missing art slot is reported")
	assert(library.raw_portraits[0]==library.raw_portraits[1] and library.portraits[0]==library.portraits[1])
	assert(library.raw_portraits[0].get_image().get_pixel(0,0).a==1.0)
	assert(library.portraits[0].get_image().get_pixel(0,0).a==0.0)
	assert(first.get_image().get_size()!=Vector2i.ZERO,"Previously loaded art remains valid across a new catalog")
	var artwork: CardArt = preload("res://assets/card_art/collection.tres").duplicate()
	var first_by_edition: Dictionary = {}
	for edition in ["mixed", "claude", "deepseek", "gpt", "gemini", "glm", "kimi", "qwen", "mimo", "doubao", "grok"]:
		artwork.edition = edition
		library.load_catalog(catalog, artwork)
		assert(library.raw_portraits.size() == 58 and library.missing_portrait_indices.is_empty())
		var paths: Dictionary = {}
		for index in ids.size():
			var selected := artwork.texture(ids[index])
			assert(selected != null and library.raw_portraits[index] == selected)
			if edition != "mixed":
				assert(selected.resource_path == "res://assets/card_art/%s/%s.jpg" % [edition, ids[index]])
			paths[selected.resource_path] = true
		assert(paths.size() == 54)
		assert(library.raw_portraits[2] == library.raw_portraits[8] and library.portraits[2] == library.portraits[8])
		assert(library.portraits[0].get_image().get_pixel(0, 0).a == 0.0)
		first_by_edition[edition] = library.raw_portraits[0]
	assert(first_by_edition.claude != first_by_edition.deepseek and first_by_edition.gpt != first_by_edition.gemini)
	artwork.edition = "mixed"
	library.load_catalog(catalog, artwork)
	assert(library.raw_portraits[0] == first_by_edition.mixed)
	print("PORTRAIT_LIBRARY_PASS 58 slots, 54 portraits in all eleven editions, immutable cache and original pixel/fallback checks")
	quit()
