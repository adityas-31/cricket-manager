class_name Settings
extends RefCounted
## The player's own preferences, kept apart from careers in user://settings.cfg: sound volume
## and which screens' guides have been read.

static var path := "user://settings.cfg"
static var _file: ConfigFile = null


static func _config() -> ConfigFile:
	if _file == null:
		_file = ConfigFile.new()
		_file.load(path)  # nothing there the first time: the defaults below apply
	return _file


static func fetch(key: String, default_value: Variant) -> Variant:
	return _config().get_value("settings", key, default_value)


static func store(key: String, value: Variant) -> void:
	_config().set_value("settings", key, value)
	_config().save(path)


static func guide_seen(screen: String) -> bool:
	return screen in fetch("guides_seen", [])


static func mark_guide(screen: String) -> void:
	var seen: Array = fetch("guides_seen", []).duplicate()
	if not screen in seen:
		seen.append(screen)
		store("guides_seen", seen)


static func reset_guides() -> void:
	store("guides_seen", [])


## Forgets what's in memory, so tests can point path somewhere else.
static func reload() -> void:
	_file = null
