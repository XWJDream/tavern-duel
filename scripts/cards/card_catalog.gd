@tool
extends Resource
## Classic practice/reference data and presentation resource bindings.
## Normal decks remain in classic_flow_cards.gd and merge only at begin_normal.
const FlowCards = preload("res://scripts/classic_flow_cards.gd")
const GOLD = Color("caa56a")
const BASE_PORTRAIT_IDS: Array[String] = ["HERO_08","HERO_01","CS2_179","CS2_189","CS2_120","CS2_029","CS2_023","CS2_024","CS2_179","CS2_189","EX1_015","EX1_556","CS2_124","CS2_182","CS2_120","skele21","CS2_023","HERO_09","HERO_05","CS1h_001","DS1h_292","CS2_034","CS2_102","CS1_112","EX1_396","CS1_129","GAME_005","CS2_236","EX1_561","EX1_531","CS2_125","CS1_113","NEW1_034","CS2_172","CS2_200","CS2_186"]
const PRACTICE_DEFINITIONS = {
	"CS2_179": {"name":"森金持盾卫士","cost":4,"atk":3,"hp":5,"art":8,"kind":"minion","keyword":"嘲讽","desc":["嘲讽"],"color":Color("749b94")},
	"CS2_189": {"name":"精灵弓箭手","cost":1,"atk":1,"hp":1,"art":9,"kind":"minion","keyword":"战吼","battlecry":"damage1","desc":["战吼：造成1点伤害。","可选择其他角色。"],"color":Color("92b272")},
	"EX1_015": {"name":"工程师学徒","cost":2,"atk":1,"hp":1,"art":10,"kind":"minion","keyword":"战吼","battlecry":"draw1","desc":["战吼：抽一张牌。"],"color":Color("d38eac")},
	"EX1_556": {"name":"麦田傀儡","cost":3,"atk":2,"hp":3,"art":11,"kind":"minion","keyword":"亡语","deathrattle":"skele21","desc":["亡语：召唤一个2/1的","损坏的傀儡。"],"color":Color("be995b")},
	"CS2_124": {"name":"狼骑兵","cost":3,"atk":3,"hp":1,"art":12,"kind":"minion","keyword":"冲锋","desc":["冲锋"],"color":Color("8ea4ac")},
	"CS2_182": {"name":"冰风雪人","cost":4,"atk":4,"hp":5,"art":13,"kind":"minion","keyword":"","desc":[],"color":Color("a8c9d7")},
	"CS2_120": {"name":"淡水鳄","race":"BEAST","race_name":"野兽","cost":2,"atk":2,"hp":3,"art":14,"kind":"minion","keyword":"","desc":[],"color":Color("73965d")},
	"skele21": {"name":"损坏的傀儡","cost":1,"atk":2,"hp":1,"art":15,"kind":"minion","keyword":"","token":true,"desc":[],"color":Color("ad865b")},
	"CS2_024": {"name":"寒冰箭","cost":2,"atk":0,"hp":0,"art":7,"kind":"spell","damage":3,"keyword":"冻结","desc":["造成3点伤害，并使","目标冻结。"],"color":Color("6aaedc")},
	"CS2_029": {"name":"火球术","cost":4,"atk":0,"hp":0,"art":5,"kind":"spell","damage":6,"keyword":"","desc":["造成6点伤害。"],"color":Color("e8894b")},
	"CS2_023": {"name":"奥术智慧","cost":3,"atk":0,"hp":0,"art":16,"kind":"spell","damage":0,"keyword":"","desc":["抽两张牌。"],"color":Color("9c79ce")}
}
const REFERENCE_DEFINITIONS = {
	"CS1_112":{"name":"Holy Nova","cost":5,"atk":0,"hp":0,"art":23,"kind":"spell","keyword":"","desc":["Deal 2 damage to all enemies.","Restore 2 Health to all friends."],"color":GOLD,"frame":"frame-spell-priest"},
	"EX1_396":{"name":"Mogu'shan Warden","cost":4,"atk":1,"hp":7,"art":24,"kind":"minion","keyword":"嘲讽","desc":["Taunt"],"color":GOLD},
	"CS1_129":{"name":"Inner Fire","cost":1,"atk":0,"hp":0,"art":25,"kind":"spell","keyword":"","desc":["Change a minion's Attack","to be equal to its Health."],"color":GOLD,"frame":"frame-spell-priest"},
	"GAME_005":{"name":"The Coin","cost":0,"atk":0,"hp":0,"art":26,"kind":"spell","keyword":"","desc":["Gain 1 Mana Crystal","this turn only."],"color":GOLD,"frame":"frame-spell-neutral"},
	"CS2_236":{"name":"Divine Spirit","cost":2,"atk":0,"hp":0,"art":27,"kind":"spell","keyword":"","desc":["Double a minion's Health."],"color":GOLD,"frame":"frame-spell-priest"},
	"EX1_561":{"name":"Alexstrasza","cost":9,"atk":8,"hp":8,"art":28,"kind":"minion","keyword":"","desc":["Battlecry: Set a hero's","remaining Health to 15."],"color":GOLD,"race_name":"Dragon"},
	"EX1_531":{"name":"Scavenging Hyena","cost":2,"atk":2,"hp":2,"art":29,"kind":"minion","keyword":"","desc":["Whenever a friendly Beast","dies, gain +2/+1."],"color":GOLD,"race_name":"Beast","frame":"frame-minion-hunter"},
	"CS2_125":{"name":"Ironfur Grizzly","cost":3,"atk":3,"hp":3,"art":30,"kind":"minion","keyword":"嘲讽","desc":["Taunt"],"color":GOLD,"race_name":"Beast"},
	"CS1_113":{"name":"Mind Control","cost":8,"atk":0,"hp":0,"art":31,"kind":"spell","keyword":"","desc":["Take control of an","enemy minion."],"color":GOLD,"frame":"frame-spell-priest"},
	"NEW1_034":{"name":"Huffer","cost":3,"atk":4,"hp":2,"art":32,"kind":"minion","keyword":"冲锋","desc":["Charge"],"color":GOLD,"race_name":"Beast","token":true}
}

@export_group("Card definitions")
@export var practice_definitions: Dictionary = PRACTICE_DEFINITIONS.duplicate(true)
@export var reference_definitions: Dictionary = REFERENCE_DEFINITIONS.duplicate(true)
@export_group("Portraits")
@export_dir var portrait_root := "res://assets/original_classic_v13/art"
@export var portrait_ids: Array[String] = _default_portrait_ids()
@export_group("Classic UI")
@export var ui_paths: Dictionary[String, String] = {
	"frame-minion-neutral": "res://assets/original_classic_v13/ui/frame-minion-neutral.png",
	"frame-spell-mage": "res://assets/original_classic_v13/ui/frame-spell-mage.png",
	"name-banner-minion": "res://assets/original_classic_v13/ui/name-banner-minion.png",
	"name-banner-spell": "res://assets/original_classic_v13/ui/name-banner-spell.png",
	"cost-mana": "res://assets/original_classic_v13/ui/cost-mana.png",
	"attack-minion": "res://assets/original_classic_v13/ui/attack-minion.png",
	"health": "res://assets/original_classic_v13/ui/health.png",
	"armor": "res://assets/original_classic_v13/ui/armor.png",
	"race-banner": "res://assets/original_classic_v13/ui/race-banner.png",
	"frame-spell-priest": "res://assets/original_classic_v13/ui/frame-spell-priest.png",
	"frame-spell-neutral": "res://assets/original_classic_v13/ui/frame-spell-neutral.png",
	"frame-minion-hunter": "res://assets/original_classic_v13/ui/frame-minion-hunter.png",
	"rarity-minion-common": "res://assets/original_classic_v13/ui/rarity-minion-common.png",
	"elite-minion": "res://assets/original_classic_v13/ui/elite-minion.png",
	"inplay_minion": "res://assets/original_classic_v14/inplay_minion.png",
	"inplay_minion_taunt": "res://assets/original_classic_v14/inplay_minion_taunt.png",
	"inplay_minion_hide_stats": "res://assets/original_classic_v14/inplay_minion_hide_stats.png",
	"hero_frame": "res://assets/original_classic_v14/hero_frame.png",
	"hero_power": "res://assets/original_classic_v14/hero_power.png",
	"hero_power_exhausted": "res://assets/original_classic_v14/hero_power_exhausted.png",
	"mana_crystal": "res://assets/original_classic_v14/mana_crystal.png",
	"secret_hunter": "res://assets/original_classic_v14/secret_hunter.png",
	"hearthstone-cursor": "res://assets/original_classic_v14/hearthstone-cursor.png",
	"hearthstone-click": "res://assets/original_classic_v14/hearthstone-click.png",
	"hearthstone-grab": "res://assets/original_classic_v14/hearthstone-grab.png",
	"reference-history-137s": "res://assets/original_classic_v14/reference-history-137s.png",
	"frame-minion-mage": "res://assets/original_classic_v13/ui/frame-minion-mage.png",
	"frame-minion-warlock": "res://assets/original_classic_v13/ui/frame-minion-warlock.png",
	"frame-spell-warlock": "res://assets/original_classic_v13/ui/frame-spell-warlock.png",
	"cardback": "res://assets/original_classic_v13/cardback_classic.png",
}
@export var optional_ui_keys: Array[String] = ["frame-minion-mage", "frame-minion-warlock", "frame-spell-warlock"]
@export_file("*.png", "*.webp") var sculpted_frame_path := "res://assets/sculpted_oval_v10.png"
@export_file("*.png", "*.webp") var sculpted_shield_path := "res://assets/sculpted_shield_v10.png"
@export var sculpted_glow_paths: Array[String] = ["res://assets/sculpted_normal_glow_v10.png", "res://assets/sculpted_taunt_glow_v10.png"]

static func _default_portrait_ids() -> Array[String]:
	var result: Array[String] = BASE_PORTRAIT_IDS.duplicate()
	result.append_array(FlowCards.extra_portrait_ids())
	return result

func get_portrait_ids() -> Array[String]:
	return portrait_ids.duplicate()

func build_definitions(reference_fixture: bool = false) -> Dictionary:
	var result := practice_definitions.duplicate(true)
	if reference_fixture:
		result.merge(reference_definitions.duplicate(true))
	for card_id in result:
		result[card_id].card_id = card_id
	return result

func load_ui() -> Dictionary:
	var result: Dictionary = {}
	for key in ui_paths:
		var path: String = ui_paths[key]
		if key in optional_ui_keys and not ResourceLoader.exists(path):
			continue
		result[key] = load(path) as Texture2D
	return result

func load_sculpted_textures() -> Dictionary:
	var glows: Array[Texture2D] = []
	for path in sculpted_glow_paths:
		glows.append(load(path) as Texture2D)
	return {"frame": load(sculpted_frame_path) as Texture2D,
		"shield": load(sculpted_shield_path) as Texture2D, "glows": glows}
