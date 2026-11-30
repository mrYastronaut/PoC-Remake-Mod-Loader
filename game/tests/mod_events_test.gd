extends SceneTree
## Eventos de comandos y caja de acciones para scripts de mods (ModEvents, ModScript, ModDuel).
## godot --headless --path game --script res://tests/mod_events_test.gd -- --storage=<dir vacio> --data=<dir vacio>

const PROBE := """extends ModScript
var log: Array = []
func _init() -> void:
	effects = ["probe"]
func on_event(name: String, event: Dictionary, after: bool) -> void:
	log.append([name, after, event.get("amount", -1), event.get("p", -1)])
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


func duel_with_probe() -> Duel:
	var path := storage().path_join("probe.gd")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(PROBE)
	file.close()
	var t := CardTables.new()
	t.mod_scripts = [{"mod": "probe", "path": path}]
	return Duel.new(t)


func _run() -> void:
	await process_frame
	# nombres y decodificacion
	check(ModEvents.name_of(0x43) == "lp_loss" and ModEvents.name_of(0x61) == "draw" and ModEvents.name_of(0x79) == "op_79", "nombres de comandos")
	var e := ModEvents.build(0x71, 0, 2 << 12, 0x777, 0)
	check(e["zone"] == 2 and e["card_id"] == 0x777, "invocacion: zona y carta")
	check(ModEvents.build(0x43, 1, 500, 0, 1)["amount"] == 500, "perdida de LP: cantidad")
	check(ModEvents.build(0x61, 0, 0, 3, 0)["count"] == 3, "robo: cantidad")

	# un comando sin manejador: se anuncia antes y despues
	var d := duel_with_probe()
	var probe: ModScript = d._scripts[0]
	d.m.set_u32(DuelMem.CMD_STATE, 0)
	d.m.set_u16(DuelMem.CMD, (1 << 15) | 0xfe)
	d.dispatch()
	check(probe.log == [["op_fe", false, -1, 1], ["op_fe", true, -1, 1]], "comando desconocido: antes y despues (%s)" % str(probe.log))
	# un comando con varios pasos: antes al empezar, despues al terminar, una sola vez cada uno
	probe.log.clear()
	d.m.set_u16(DuelMem.CMD, 0x43)
	d.m.set_u16(DuelMem.CMD + 2, 500)
	d.dispatch()
	d.dispatch()
	check(probe.log == [["lp_loss", false, 500, 0]], "perdida de LP: solo 'antes' mientras corre (%s)" % str(probe.log))
	d.finish()
	check(probe.log == [["lp_loss", false, 500, 0], ["lp_loss", true, 500, 0]], "perdida de LP: 'despues' al terminar (%s)" % str(probe.log))
	d.finish()
	check(probe.log.size() == 2, "terminar dos veces no repite el anuncio")

	# sin scripts no hay anuncios ni errores
	var plain := Duel.new(CardTables.new())
	plain.m.set_u16(DuelMem.CMD, 0xfe)
	plain.dispatch()
	check(not plain._cmd_seen, "sin scripts el motor no anuncia nada")

	# caja de acciones
	d = duel_with_probe()
	probe = d._scripts[0]
	d.m.set_u16(DuelMem.pl(0), 8000)
	check(probe.lp(0) == 8000, "lp()")
	probe.pay_lp(1, 300)
	check(d.m.u16(DuelMem.QUEUE_COUNT) == 1 and d.m.u16(DuelMem.QUEUE) == ((1 << 15) | 0x43) and d.m.u16(DuelMem.QUEUE + 2) == 300, "pay_lp emite el comando 0x43 del jugador")
	probe.gain_lp(0, 700)
	check(d.m.u16(DuelMem.QUEUE_COUNT) == 2 and d.m.u16(DuelMem.QUEUE + 8) == 0x42 and d.m.u16(DuelMem.QUEUE + 10) == 700, "gain_lp emite el comando 0x42")
	d.m.set_u16(DuelMem.zone(1, 2), 5)
	d.m.set_u8(DuelMem.zone(1, 2) + 6, 2)
	check(probe.each_monster() == [[1, 2, 5]] and probe.monster_index(1, 2) == 5 and probe.is_face_up(1, 2) and not probe.is_defense(1, 2), "each_monster y estado de la carta")
	d.m.set_u8(DuelMem.pl(0) + DuelMem.P_HAND_N, 4)
	check(probe.hand_count(0) == 4, "hand_count()")

	if failures.is_empty():
		print("mod_events_test: OK")
		quit(0)
	else:
		printerr("mod_events_test: %d fallos" % failures.size())
		quit(1)
