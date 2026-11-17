extends RefCounted
## Match presentation groups. Actor motion, status information and rule timing
## use their own paths regardless of which effects are rendered.

enum Group {
	COMBAT = 1 << 0,
	SUMMON = 1 << 1,
	INTERFACE = 1 << 2,
	ENDGAME = 1 << 3,
	ENVIRONMENT = 1 << 4,
	STATUS = 1 << 5,
	DEATH = 1 << 6,
}

const GROUPS := {
	"combat": Group.COMBAT,
	"summon": Group.SUMMON,
	"interface": Group.INTERFACE,
	"endgame": Group.ENDGAME,
	"environment": Group.ENVIRONMENT,
	"status": Group.STATUS,
	"death": Group.DEATH,
}
const ALL := Group.COMBAT | Group.SUMMON | Group.INTERFACE | Group.ENDGAME | Group.ENVIRONMENT | Group.STATUS | Group.DEATH
const ANDROID_DEFAULT := 0
static var _mask := ALL
static var _android_120 := false

static func configure(requested: String = "") -> bool:
	match requested:
		"":
			_mask = ANDROID_DEFAULT if OS.has_feature("android") else ALL
		"full":
			_mask = ALL
		"none":
			_mask = 0
		_:
			var selected := 0
			for name in requested.split(","):
				if not GROUPS.has(name):return false
				selected |= int(GROUPS[name])
			_mask = selected
	return true

static func enabled(group: Group) -> bool:
	return (_mask & group) != 0

static func android_reduced() -> bool:
	return OS.has_feature("android") and _mask != ALL

static func set_android_120(active: bool) -> void:
	_android_120 = active

static func android_120() -> bool:
	return _android_120

static func profile() -> String:
	if _mask == ALL:return "full"
	if _mask == 0:return "none"
	var names := PackedStringArray()
	for name in GROUPS:
		if (_mask & int(GROUPS[name])) != 0:names.append(name)
	return ",".join(names)
