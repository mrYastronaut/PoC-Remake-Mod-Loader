extends SceneTree
## Fusion recipes of mod cards (cards.json "fusion_materials"): parsing, key resolution and the
## engine hooks FUN_00563e50 / FUN_00563b70 / mod_fusion_count.
## godot --headless --path game --script res://tests/mod_fusion_test.gd -- --storage=<dir vacio> --data=<dir vacio>

var failures: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		printerr("FALLO: ", what)


func _init() -> void:
	_run.call_deferred()


func monster(key: String, extra := {}) -> Dictionary:
	var c := {"key": key, "names": {"eng": key.capitalize()}, "descriptions": {"eng": "Texto " + key},
			"atk": 1500, "defense": 1600, "level": 4, "attribute": "light", "type_id": 15,
			"monster_kind": "normal", "image": key + ".png"}
	c.merge(extra, true)
	return c


func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func base_tables() -> CardTables:
	var t := CardTables.new()
	t.ids = PackedInt32Array([0, 10, 11, 12, 1919, 1918, 3918])
	t.props = PackedInt64Array([0, 1, 2, 3, 4, 5, 6])
	t.packs = PackedInt32Array([0, 1, 1, 1, 1, 1, 1])
	t.int_ids.resize(2048)
	for i in range(1, 6):
		t.int_ids[t.ids[i]] = i
	return t


## Engine tables: index = internal id, except index 6 = 0x6c (a Fusion Substitute-style wildcard).
func engine_tables() -> CardTables:
	var t := CardTables.new()
	t.ids.resize(8)
	t.props.resize(8)
	t.packs.resize(8)
	t.int_ids.resize(2048)
	var kinds := {1: 0, 2: 0, 3: 1, 4: 0, 5: 2, 6: 0}
	for i in range(1, 7):
		var id := 0x6c if i == 6 else i
		t.ids[i] = id
		t.int_ids[id] = i
		t.props[i] = ModCards.pack_prop({"atk": 1500, "defense": 1500, "level": 4, "attribute": 6, "type_id": 15,
				"kind_bits": kinds[i], "category": "monster"})
		t.packs[i] = 1
	t.mod_fusions = {5: [1, 2, 3]}
	return t


func put(d: Duel, p: int, z: int, index: int) -> void:
	var zone := DuelMem.zone(p, z)
	d.m.set_u16(zone, index)
	d.m.set_u16(zone + 4, 10 + z)
	d.m.set_u8(zone + 6, 2)


func hand(d: Duel, p: int, cards: Array) -> void:
	for i in cards.size():
		d.m.set_u32(DuelMem.pl(p) + DuelMem.P_HAND + i * 4, cards[i])
	d.m.set_u8(DuelMem.pl(p) + DuelMem.P_HAND_N, cards.size())


func clear(d: Duel) -> void:
	for z in 5:
		d.m.set_u16(DuelMem.zone(0, z), 0)
	hand(d, 0, [])


func _run() -> void:
	await process_frame
	var storage: String = root.get_node("Paths").storage_dir
	var mods := storage.path_join("mods")

	# --- parse_card ---
	var joker := monster("joker", {"monster_kind": "fusion", "fusion_materials": ["queen", "jack", "king"]})
	var r := ModCards.parse_card(joker, ["yugi"])
	check(r["ok"] and r["card"]["fusion_materials"] == ["queen", "jack", "king"], "valid fusion recipe: " + str(r["errors"]))
	r = ModCards.parse_card(monster("j2", {"monster_kind": "fusion", "fusion_materials": ["queen", 10]}), ["yugi"])
	check(r["ok"] and r["card"]["fusion_materials"] == ["queen", 10], "a base card id is a valid material: " + str(r["errors"]))
	check(not ModCards.parse_card(monster("n", {"fusion_materials": ["queen", "jack"]}), ["yugi"])["ok"], "not a fusion monster: rejected")
	check(not ModCards.parse_card(monster("n", {"monster_kind": "fusion", "fusion_materials": ["queen"]}), ["yugi"])["ok"], "1 material: rejected")
	check(not ModCards.parse_card(monster("n", {"monster_kind": "fusion", "fusion_materials": ["a", "b", "c", "d"]}), ["yugi"])["ok"], "4 materials: rejected")
	check(not ModCards.parse_card(monster("n", {"monster_kind": "fusion", "fusion_materials": ["Bad Key", "queen"]}), ["yugi"])["ok"], "bad key: rejected")
	check(not ModCards.parse_card(monster("n", {"monster_kind": "fusion", "fusion_materials": [5000, "queen"]}), ["yugi"])["ok"], "id out of range: rejected")

	# --- apply_to_tables resolves keys to internal ids ---
	write(mods.path_join("arc/mod.json"), JSON.stringify({"id": "arc", "name": "Arc", "version": "1", "api": 1, "games": ["yugi"]}))
	write(mods.path_join("arc/cards.json"), JSON.stringify([
		monster("queen"), monster("jack"), monster("king", {"monster_kind": "effect"}), joker,
		monster("j2", {"monster_kind": "fusion", "fusion_materials": ["queen", 10]}),
		monster("ghost", {"monster_kind": "fusion", "fusion_materials": ["queen", "nobody"]}),
	]))
	ModRegistry.set_enabled(storage, ["arc"])
	var t := base_tables()
	var added := ModCards.apply_to_tables(t, storage)
	check(added == 6, "6 cards added (%d)" % added)
	var ids := {}
	for i in range(7, 13):
		ids[t.mod_keys.get(t.id_of(i), "")] = t.id_of(i)
	check(t.mod_fusions.get(ids.get("arc:joker", 0)) == [ids["arc:queen"], ids["arc:jack"], ids["arc:king"]], "joker recipe resolved (%s)" % str(t.mod_fusions))
	check(t.mod_fusions.get(ids.get("arc:j2", 0)) == [ids["arc:queen"], 10], "base card id kept as is")
	check(not t.mod_fusions.has(ids.get("arc:ghost", 0)) and t.mod_fusions.size() == 2, "unknown key: no recipe")

	# --- engine: FUN_00563e50 ---
	var d := Duel.new(engine_tables())
	var out := d.m.local(8)
	check(d.mod_fusion_count(5) == 3 and d.mod_fusion_count(4) == 0 and d.mod_fusion_count(0x6c) == 0, "mod_fusion_count")
	put(d, 0, 0, 1)
	put(d, 0, 1, 2)
	put(d, 0, 2, 3)
	check(d.f563e50(0, 5, out) == 1, "three materials on the field: ok")
	check(d.m.u16(out + 4) == 0x4000 and d.m.u16(out + 2) == 0x4001 and d.m.u16(out) == 0x4002, "material codes: first recipe card in the highest slot (%x %x %x)" % [d.m.u16(out + 4), d.m.u16(out + 2), d.m.u16(out)])
	check(d.f563e50(1, 5, out) == 0, "the other player has none: no")
	put(d, 0, 3, 4)
	put(d, 0, 4, 4)
	check(d.f563e50(0, 5, out) == 1, "full field with the materials on it: ok (they free zones)")
	d.m.set_u16(DuelMem.zone(0, 3), 0)
	d.m.set_u16(DuelMem.zone(0, 4), 0)
	clear(d)
	put(d, 0, 0, 1)
	put(d, 0, 3, 2)
	hand(d, 0, [4, 3])
	check(d.f563e50(0, 5, out) == 1 and d.m.u16(out) == 0x8001, "King's Knight in hand, others on the field: ok (code %x)" % d.m.u16(out))
	clear(d)
	put(d, 0, 0, 1)
	put(d, 0, 1, 2)
	check(d.f563e50(0, 5, out) == 0, "a material is missing: no")
	clear(d)
	put(d, 0, 0, 1)
	put(d, 0, 1, 6)
	put(d, 0, 2, 3)
	check(d.f563b40(0x6c) != 0, "(0x6c is a substitute for the engine)")
	check(d.f563e50(0, 5, out) == 0, "a substitute does not replace a material: no")
	clear(d)
	hand(d, 0, [1, 2, 3])
	check(d.f563e50(0, 5, out) == 1, "all in hand with a free zone: ok")
	for z in 5:
		put(d, 0, z, 4)
	check(d.f563e50(0, 5, out) == 0, "all in hand and no free zone: no")
	clear(d)
	check(d.f563e50(0, 4, out) == 0, "a card without a recipe falls back to the engine tables")

	# --- engine: FUN_00563b70 ---
	check(d.f563b70(5, 1) == 1 and d.f563b70(5, 2) == 1 and d.f563b70(5, 3) == 1, "recipe cards are materials")
	check(d.f563b70(5, 4) == 0 and d.f563b70(5, 6) == 0, "other cards and substitutes are not")

	if failures.is_empty():
		print("mod_fusion_test: OK")
		quit(0)
	else:
		printerr("mod_fusion_test: %d fallos" % failures.size())
		quit(1)
