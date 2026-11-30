extends SceneTree
## Reglas para scripts de mods: el motor pregunta y los scripts responden (ataque, cambio de posicion, tributo).
## godot --headless --path game --script res://tests/mod_rules_test.gd -- --storage=<dir vacio> --data=<dir vacio>

const RULES := """extends ModScript
var forbid := {}
func rule_can_attack(_p: int, _z: int, index: int) -> Variant:
	return false if forbid.get("attack", -1) == index else null
func rule_can_change_position(_p: int, _z: int, index: int) -> Variant:
	return false if forbid.get("position", -1) == index else null
func rule_can_be_tribute(_p: int, _z: int, index: int) -> Variant:
	return false if forbid.get("tribute", -1) == index else null
"""

var failures: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		printerr("FALLO: ", what)


func _init() -> void:
	_run.call_deferred()


func storage() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--storage="):
			return arg.substr(10)
	return OS.get_user_data_dir()


func tables(path: String) -> CardTables:
	var t := CardTables.new()
	t.ids.resize(5)
	t.props.resize(5)
	t.packs.resize(5)
	t.int_ids.resize(2048)
	var defs := [
		[1, 1919, {"atk": 0, "defense": 0, "level": 10, "attribute": 7, "type_id": 24, "kind_bits": 1, "category": "monster"}],
		[2, 100, {"atk": 1800, "defense": 1200, "level": 4, "attribute": 2, "type_id": 1, "kind_bits": 0, "category": "monster"}],
		[3, 101, {"atk": 500, "defense": 300, "level": 3, "attribute": 5, "type_id": 6, "kind_bits": 0, "category": "monster"}],
		[4, 102, {"atk": 2500, "defense": 2100, "level": 7, "attribute": 2, "type_id": 3, "kind_bits": 0, "category": "monster"}],
	]
	for d in defs:
		t.ids[d[0]] = d[1]
		t.props[d[0]] = ModCards.pack_prop(d[2])
		t.packs[d[0]] = 1
		t.int_ids[d[1]] = d[0]
	t.mod_effects = {}
	t.mod_scripts = [{"mod": "rules", "path": path}] if path != "" else []
	return t


func slifer(duel: Duel) -> ModScript:
	return duel._by_effect["slifer"]


func react(duel: Duel) -> void:
	slifer(duel).on_tick()


func put(duel: Duel, p: int, z: int, index: int, up := true, defense := false, stamp := 0) -> void:
	var zone := DuelMem.zone(p, z)
	duel.m.set_u16(zone, index)
	duel.m.set_u16(zone + 4, stamp)
	duel.m.set_u8(zone + 6, (2 if up else 0) | (1 if defense else 0))


func _run() -> void:
	await process_frame
	var path := storage().path_join("rules.gd")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(RULES)
	file.close()
	var plain := Duel.new(tables(""))
	var d := Duel.new(tables(path))
	for duel in [plain, d]:
		put(duel, 0, 0, 1, true, false, 10)
		put(duel, 0, 1, 2, true, false, 11)
	var rules: ModScript = d._scripts[0]
	var base_attack: int = plain.f571810(0, 0, 0)
	var base_position: int = plain.f544100(0, 0)
	var base_tribute: int = plain.f544210(0, 1)   # la carta 1 es de tipo 0x18 y el motor no la admite como tributo; la 2 si
	check(base_attack == 1 and base_position == 1 and base_tribute == 1, "sin reglas el motor permite las tres cosas (%d %d %d)" % [base_attack, base_position, base_tribute])
	check(d.f571810(0, 0, 0) == 1 and d.f544100(0, 0) == 1 and d.f544210(0, 1) == 1, "una regla sin opinion (null) no cambia nada")
	rules.forbid = {"attack": 1}
	check(d.f571810(0, 0, 0) == 0 and d.f571810(0, 1, 0) == plain.f571810(0, 1, 0), "regla: la carta 1 no puede atacar, la 2 si")
	check(d.f544100(0, 0) == 1 and d.f544210(0, 1) == 1, "la regla de ataque no toca posicion ni tributo")
	rules.forbid = {"position": 1}
	check(d.f544100(0, 0) == 0 and d.f544100(0, 1) == plain.f544100(0, 1), "regla: la carta 1 no puede cambiar de posicion")
	rules.forbid = {"tribute": 2}
	check(d.f544210(0, 1) == 0 and d.f544210(0, 0) == plain.f544210(0, 0), "regla: la carta 2 no puede ser tributo")
	rules.forbid = {"attack": 2}
	check(d.f571810(0, 0, 0) == 1 and d.f571810(0, 1, 0) == 0, "una carta puede restringir a otras (la regla mira el indice del monstruo)")
	if failures.is_empty():
		print("mod_rules_test: OK")
		quit(0)
	else:
		printerr("mod_rules_test: %d fallos" % failures.size())
		quit(1)
