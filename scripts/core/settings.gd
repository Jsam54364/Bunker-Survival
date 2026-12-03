extends Node
## Player settings (autoload "Settings"), saved to user://settings.cfg.

signal changed(key: String)

const PATH := "user://settings.cfg"
const DEFAULTS := {
	"tv_filter": false,        # composite blur + scanlines on the upscale (off: crisp pixels)
	"look_sensitivity": 1.0,
	"invert_look": false,
	"show_fps": false,
	"subtitles": true,         # subtitles and simple hints (pickups, locked doors...)
	"pixel_size": 0,           # texture pixel size: 0 small, 1 medium, 2 large (see PIXEL_SIZES)
}
## Texels per metre on every surface for each pixel-size choice. Small is the default;
## large is the old, chunkier look.
const PIXEL_SIZES := [["Small", 80.0], ["Medium", 56.0], ["Large", 40.0]]

var _values: Dictionary = {}


func _ready() -> void:
	_values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for key in DEFAULTS:
			var v: Variant = cfg.get_value("settings", key, DEFAULTS[key])
			if typeof(v) == typeof(DEFAULTS[key]):
				_values[key] = v


func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if _values.get(key) == value:
		return
	_values[key] = value
	var cfg := ConfigFile.new()
	for k in _values:
		cfg.set_value("settings", k, _values[k])
	cfg.save(PATH)
	changed.emit(key)
