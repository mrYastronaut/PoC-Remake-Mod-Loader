class_name ModScripts
extends RefCounted
## Loads the scripts of active mods (mod.json "scripts"). Script mods are always enabled; only
## installed and activated mods are loaded.

const MAX_SCRIPT_BYTES := 256 * 1024

## path -> {"mtime": int, "script": GDScript}
static var _cache := {}


## [{"mod": id, "path": absolute path}] of the scripts of the active mods, in load order.
static func active_scripts(storage_dir: String) -> Array:
	var out: Array = []
	if storage_dir == "":
		return out
	for mod: Dictionary in ModRegistry.active(storage_dir):
		for rel in mod["manifest"].get("scripts", []):
			out.append({"mod": str(mod["id"]), "path": str(mod["dir"]).path_join(str(rel))})
	return out


## Compiles a script file (cached by modification time) and creates an instance. null if it does
## not compile, is too big, or does not extend ModScript.
static func instantiate(path: String) -> ModScript:
	if not FileAccess.file_exists(path):
		push_warning("mods: script not found: " + path)
		return null
	var mtime := FileAccess.get_modified_time(path)
	var script: GDScript = null
	if _cache.has(path) and _cache[path]["mtime"] == mtime:
		script = _cache[path]["script"]
	else:
		var text := FileAccess.get_file_as_string(path)
		if text.length() > MAX_SCRIPT_BYTES:
			push_warning("mods: script too big: " + path)
			return null
		script = GDScript.new()
		script.source_code = text
		if script.reload() != OK:
			push_warning("mods: script does not compile: " + path)
			return null
		_cache[path] = {"mtime": mtime, "script": script}
	var instance: Variant = script.new()
	if not instance is ModScript:
		push_warning("mods: script does not extend ModScript: " + path)
		return null
	return instance
