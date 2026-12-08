extends Resource

@export_enum("mixed", "claude", "deepseek", "gpt", "gemini", "glm", "kimi", "qwen", "mimo", "doubao", "grok") var edition: String = "mixed"

const ROOT := "res://assets/card_art/"
# These cards belonged to DeepSeek in the original mixed collection.
const MIXED_DEEPSEEK_IDS := [
	"CS1_113", "CS2_056", "CS2_057", "CS2_061", "CS2_062", "CS2_063", "CS2_064",
	"CS2_065", "EX1_301", "EX1_302", "EX1_308", "HERO_07", "NEW1_003",
]

func texture(card_id: String) -> Texture2D:
	var collection := edition
	if collection == "mixed":
		if ResourceLoader.exists(ROOT + "companions/" + card_id + ".jpg"):
			collection = "companions"
		else:
			collection = "deepseek" if card_id in MIXED_DEEPSEEK_IDS else "claude"
	var path := "%s%s/%s.jpg" % [ROOT, collection, card_id]
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
