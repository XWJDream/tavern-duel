extends SceneTree
## One-shot default-data export, never part of game startup or resource import.
## Replaces the authored catalog with the script defaults; run only when updating
## the shipped baseline: godot --headless --path . --script res://tools/serialize_card_catalog.gd
const Catalog = preload("res://scripts/cards/card_catalog.gd")
const OUTPUT = "res://resources/cards/classic_catalog.tres"

func _initialize():
	var catalog=Catalog.new()
	var fields:Array[String]=[]
	var text="[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n"
	text+="[ext_resource type=\"Script\" path=\"res://scripts/cards/card_catalog.gd\" id=\"catalog\"]\n\n"
	text+="[resource]\nscript = ExtResource(\"catalog\")\n"
	# ResourceSaver omits values equal to script defaults. Write native Godot
	# Variant syntax explicitly so the data is visible and reviewable in .tres.
	for property in catalog.get_property_list():
		if not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE):continue
		fields.append(property.name)
		text+=str(property.name)+" = "+_variant_text(catalog.get(property.name))+"\n"
	var file=FileAccess.open(OUTPUT,FileAccess.WRITE)
	if file==null:
		push_error("Cannot write card catalog: "+error_string(FileAccess.get_open_error()))
		quit(1)
		return
	file.store_string(text)
	file.close()
	var stored:Resource=ResourceLoader.load(OUTPUT,"",ResourceLoader.CACHE_MODE_IGNORE)
	if stored==null:
		push_error("Serialized card catalog cannot be read")
		quit(1)
		return
	for field in fields:
		if var_to_bytes(stored.get(field))!=var_to_bytes(catalog.get(field)):
			push_error("Card catalog serialization changed "+field)
			quit(1)
			return
	print("CARD_CATALOG_SERIALIZATION_PASS exact native Variants fields=",fields.size())
	quit()

func _variant_text(value:Variant)->String:
	# Native var_to_str preserves scalar precision but sorts dictionary keys.
	# Preserve the authored order too: definition iteration drives card warmup.
	if value is Dictionary:
		var prefix=""
		if value.is_typed():
			var native=var_to_str(value)
			prefix=native.substr(0,native.find("(")+1)
		var entries:PackedStringArray=[]
		for key in value:
			entries.append(var_to_str(key)+": "+_variant_text(value[key]))
		return prefix+"{\n"+",\n".join(entries)+"\n}"+(")" if not prefix.is_empty() else "")
	if value is Array:
		var prefix=""
		if value.is_typed():
			var native=var_to_str(value)
			prefix=native.substr(0,native.find("(")+1)
		var entries:PackedStringArray=[]
		for item in value:entries.append(_variant_text(item))
		return prefix+"["+", ".join(entries)+"]"+(")" if not prefix.is_empty() else "")
	return var_to_str(value)
