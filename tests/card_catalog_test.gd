extends SceneTree
## Captured from the pre-extraction game.gd implementations, before delegation.
## Full-definition/slot hashes catch missing fields and shifted compatibility art.
const Catalog = preload("res://scripts/cards/card_catalog.gd")
const PRACTICE_HASH = "cc84f2ba2c9748cf78a0d34fa85b4a89e2d2d81f37314c0c1741e85a590287cc"
const REFERENCE_HASH = "ca74ff40d79941687fd011063e592215968f66a99fc64690f6ca8872c318d493"
const UI_PATH_HASH = "5765eb22ab9ab257864d2a26350e93cd58704d828b4189808917ae1662998709"
const PORTRAIT_HASH = "8bab30f0ac91cc792cf11e6edae3296a359e429f8258f6cea5eb42d58ae60c8f"

func _initialize():
	var catalog=Catalog.new()
	var stored:Catalog=load("res://resources/cards/classic_catalog.tres")
	assert(JSON.stringify(stored.build_definitions()).sha256_text()==PRACTICE_HASH,"Serialized practice data preserves the legacy baseline")
	assert(JSON.stringify(stored.build_definitions(true)).sha256_text()==REFERENCE_HASH,"Serialized reference data preserves the legacy baseline")
	assert(JSON.stringify(stored.get_portrait_ids()).sha256_text()==PORTRAIT_HASH,"Serialized portrait slots preserve the legacy baseline")
	assert(JSON.stringify(stored.ui_paths).sha256_text()==UI_PATH_HASH,"Serialized UI paths preserve the legacy baseline")
	for property in catalog.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			assert(var_to_bytes(stored.get(property.name))==var_to_bytes(catalog.get(property.name)),"Serialized field preserves exact Variants and order: "+property.name)
	for field in ["practice_definitions","reference_definitions","portrait_ids","ui_paths"]:
		assert(stored.get_property_list().any(func(property):return property.name==field and property.usage & PROPERTY_USAGE_EDITOR),"Inspector exposes "+field)
	var practice=catalog.build_definitions()
	var reference=catalog.build_definitions(true)
	assert(practice.size()==11 and JSON.stringify(practice).sha256_text()==PRACTICE_HASH,"Practice definitions preserve all original values")
	assert(reference.size()==21 and JSON.stringify(reference).sha256_text()==REFERENCE_HASH,"Reference definitions preserve all original values")
	var ids=catalog.get_portrait_ids()
	assert(ids.size()==58 and JSON.stringify(ids).sha256_text()==PORTRAIT_HASH,"Portrait art indexes preserve all slots and duplicates")
	for definition in reference.values():
		assert(int(definition.art)>=0 and int(definition.art)<ids.size())
	assert(ids[2]==ids[8] and ids[3]==ids[9] and ids[4]==ids[14] and ids[6]==ids[16])
	assert(ids[56]=="HERO_07" and ids[57]=="CS2_056")
	# Returned match dictionaries and editable catalog instances must never share
	# mutable card dictionaries, nested description arrays or portrait slot lists.
	practice.CS2_189.cost=99
	practice.CS2_189.desc[0]="changed"
	reference.GAME_005.desc[0]="changed"
	ids[0]="changed"
	assert(JSON.stringify(catalog.build_definitions()).sha256_text()==PRACTICE_HASH)
	assert(JSON.stringify(catalog.build_definitions(true)).sha256_text()==REFERENCE_HASH)
	assert(JSON.stringify(catalog.get_portrait_ids()).sha256_text()==PORTRAIT_HASH)
	var another=Catalog.new()
	catalog.practice_definitions.CS2_189.desc[0]="catalog edit"
	catalog.reference_definitions.GAME_005.cost=8
	catalog.portrait_ids[0]="custom"
	catalog.ui_paths["hero_frame"]="custom"
	assert(JSON.stringify(another.build_definitions()).sha256_text()==PRACTICE_HASH)
	assert(JSON.stringify(another.build_definitions(true)).sha256_text()==REFERENCE_HASH)
	assert(JSON.stringify(another.get_portrait_ids()).sha256_text()==PORTRAIT_HASH)
	assert(another.ui_paths["hero_frame"]=="res://assets/original_classic_v14/hero_frame.png")
	# The normal-mode merge remains a separate operation owned by match flow.
	var normal=another.build_definitions()
	normal.merge(load("res://scripts/classic_flow_cards.gd").additional_definitions(),true)
	assert(normal.CS2_189.desc==["战吼：造成1点伤害。"])
	assert(another.build_definitions().CS2_189.desc==["战吼：造成1点伤害。","可选择其他角色。"])
	assert(JSON.stringify(another.ui_paths).sha256_text()==UI_PATH_HASH,"UI keys and original resource paths remain unchanged")
	var ui=another.load_ui()
	for key in another.ui_paths:
		if key in another.optional_ui_keys and not ResourceLoader.exists(another.ui_paths[key]):
			assert(not ui.has(key))
		else:
			assert(ui[key] is Texture2D and ui[key].resource_path==another.ui_paths[key],"Authored UI binding "+key)
	var sculpted=another.load_sculpted_textures()
	assert(sculpted.frame.resource_path==another.sculpted_frame_path)
	assert(sculpted.shield.resource_path==another.sculpted_shield_path)
	for index in sculpted.glows.size():
		assert(sculpted.glows[index].resource_path==another.sculpted_glow_paths[index])
	print("CARD_CATALOG_PASS full legacy definitions, 58 art slots, fresh match dictionaries and independent editable resources")
	quit()
