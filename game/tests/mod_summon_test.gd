extends SceneTree
## Special Summon from the Deck, the Normal Summon hook and the Yes/No question for mod scripts
## (ModScript.special_summon_from_deck, on_normal_summoned, ask_yes_no) with a King's Knight script.
## godot --headless --path game --script res://tests/mod_summon_test.gd -- --storage=<dir vacio> --data=<dir vacio>

## Copy of scripts/kings_knight.gd of the Arcana Knights mod, so this test needs nothing outside the repo.
const KING := r"""extends ModScript
## King's Knight ("effect": "kings_knight" in cards.json).
## When this card is Normal Summoned while you control "Queen's Knight": you can Special Summon
## 1 "Jack's Knight" from your Deck.
##
## It is built only from the loader's reusable pieces, so another "when Normal Summoned, Special
## Summon X from the Deck" card is a copy of this file with other keys:
##   on_normal_summoned -> controls_card / can_special_summon_from_deck -> ask_yes_no ->
##   special_summon_from_deck.

const REQUIRES := "queen"     # key of the card you must control
const SUMMONS := "jack"       # key of the card summoned from the Deck
const PROMPT := "Special Summon 1 \"Jack's Knight\" from your Deck?"
const FX_GLOW_FRAMES := 17


func _init() -> void:
	effects = ["kings_knight"]


func on_normal_summoned(p: int, z: int, index: int) -> void:
	if not is_mine(index):
		return
	if not controls_card(p, REQUIRES) or not can_special_summon_from_deck(p, SUMMONS):
		return
	trace("king's knight p%d: condition met, asking to Special Summon from the Deck" % p)
	ask_yes_no(p, PROMPT, _activate.bind(p, z, index))


func _activate(p: int, z: int, index: int) -> void:
	# The card must still be there, and the Deck and zones may have changed while asking.
	if monster_index(p, z) != index or not can_special_summon_from_deck(p, SUMMONS):
		return
	glow(p, z)
	schedule(FX_GLOW_FRAMES, _summon.bind(p), "kings_knight")


func _summon(p: int) -> bool:
	if duel.engine_busy():
		return false
	special_summon_from_deck(p, SUMMONS)
	return true
"""

var failures: Array = []


func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		printerr("FALLO: ", what)


func _init() -> void:
	_run.call_deferred()


func arg(name: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.substr(name.length() + 3)
	return fallback


## Cards: index = internal id. 1 Queen's Knight, 2 Jack's Knight, 3 King's Knight, 4 filler.
func tables(path: String) -> CardTables:
	var t := CardTables.new()
	t.ids.resize(8)
	t.props.resize(8)
	t.packs.resize(8)
	t.int_ids.resize(2048)
	var defs := [
		[1, {"atk": 1500, "defense": 1600, "level": 4, "attribute": 6, "type_id": 15, "kind_bits": 0, "category": "monster"}],
		[2, {"atk": 1900, "defense": 1000, "level": 5, "attribute": 6, "type_id": 15, "kind_bits": 0, "category": "monster"}],
		[3, {"atk": 1600, "defense": 1400, "level": 4, "attribute": 6, "type_id": 15, "kind_bits": 1, "category": "monster"}],
		[4, {"atk": 800, "defense": 800, "level": 3, "attribute": 2, "type_id": 1, "kind_bits": 0, "category": "monster"}],
	]
	for d in defs:
		t.ids[d[0]] = d[0]
		t.props[d[0]] = ModCards.pack_prop(d[1])
		t.packs[d[0]] = 1
		t.int_ids[d[0]] = d[0]
	t.mod_keys = {1: "t:queen", 2: "t:jack", 3: "t:king"}
	t.mod_effects = {3: "kings_knight"}
	t.mod_scripts = [{"mod": "t", "path": path}]
	return t


func put(d: Duel, p: int, z: int, index: int, up := true) -> void:
	var zone := DuelMem.zone(p, z)
	d.m.set_u16(zone, index)
	d.m.set_u16(zone + 4, 10 + z)
	d.m.set_u8(zone + 6, 2 if up else 0)


func set_deck(d: Duel, p: int, entries: Array) -> void:
	var base := DuelMem.pl(p)
	d.m.set_u8(base + DuelMem.P_DECK_N, entries.size())
	for i in entries.size():
		d.m.set_u32(base + DuelMem.P_DECK + i * 4, entries[i])


func deck(d: Duel, p: int) -> Array:
	var base := DuelMem.pl(p)
	var out: Array = []
	for i in d.m.u8(base + DuelMem.P_DECK_N):
		out.append(d.m.u16(base + DuelMem.P_DECK + i * 4) & 0xfff)
	return out


## A duel that runs queued commands without the full engine step (no real game memory image).
func new_duel(path: String) -> Duel:
	var d := Duel.new(tables(path))
	d.game_mode = Duel.GAME_REPLAY
	return d


## What the engine tick does for scripts: commands run, the Yes/No question is polled, tasks run.
func tick(d: Duel, frames: int) -> void:
	for i in frames:
		d.run_until_idle(200)
		for script: ModScript in d._scripts:
			script._poll_yes_no()
			script.on_tick()
		d._tick += 1
		d._run_tasks()


func hand_summon(d: Duel, p: int, hand_i: int, z: int, index: int) -> void:
	# The engine's own command for a face-up Normal Summon from the hand (0xc4).
	d.m.set_u32(DuelMem.pl(p) + DuelMem.P_HAND + hand_i * 4, index)
	d.m.set_u8(DuelMem.pl(p) + DuelMem.P_HAND_N, hand_i + 1)
	d.issue((p << 15) | 0xc4, index, 0x100 | (hand_i << 4) | z, 0)
	d.run_until_idle(2000)


func _run() -> void:
	await process_frame
	var path := arg("storage", OS.get_user_data_dir()).path_join("kings_knight.gd")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(KING)
	file.close()
	var d := new_duel(path)
	var s: ModScript = d._scripts[0]
	check(s.card_index("queen") == 1 and s.card_index("jack") == 2 and s.card_index("none") == 0, "card_index by key")
	check(s.is_card(3, "king") and not s.is_card(3, "queen"), "is_card")

	# --- special_summon_from_deck ---
	put(d, 0, 0, 1)
	set_deck(d, 0, [4, 2, 4])
	check(s.controls_card(0, "queen") and not s.controls_card(1, "queen"), "controls_card (face-up Queen on p0 only)")
	check(s.deck_has(0, "jack") and not s.deck_has(0, "king") and not s.deck_has(1, "jack"), "deck_has")
	check(s.free_monster_zone(0) == 1, "free zone is the first empty one")
	check(s.special_summon_from_deck(0, "jack"), "special_summon_from_deck returns true")
	check(deck(d, 0) == [4, 4], "the card left the Deck and the rest kept their order (%s)" % str(deck(d, 0)))
	d.run_until_idle(2000)
	check(s.monster_index(0, 1) == 2 and s.is_face_up(0, 1) and not s.is_defense(0, 1), "Jack's Knight is on the field face-up, Attack (%d)" % s.monster_index(0, 1))
	var shown: Array = d.events.filter(func(e: Dictionary) -> bool: return e["kind"] == "special_summon")
	check(shown.size() == 1 and shown[0]["from"] == DuelMem.LOC_DECK and shown[0]["zone"] == 1 and shown[0]["p"] == 0, "the summon animation comes from the Deck into zone 1 (%s)" % str(shown))
	check(d.unported_calls.is_empty() and d.mismatches.is_empty(), "no unported call or mismatch (%s %s)" % [str(d.unported_calls), str(d.mismatches)])
	check(not s.special_summon_from_deck(0, "jack"), "no Jack's Knight left in the Deck: false")
	set_deck(d, 0, [2])
	for z in range(2, 5):
		put(d, 0, z, 4)
	check(s.free_monster_zone(0) == -1 and not s.special_summon_from_deck(0, "jack") and deck(d, 0) == [2], "full field: false and the Deck is untouched")

	# --- King's Knight: Normal Summon with Queen's Knight, human answers Yes ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	set_deck(d, 0, [4, 2])
	hand_summon(d, 0, 0, 1, 3)
	check(s.monster_index(0, 1) == 3 and s.is_face_up(0, 1), "King's Knight Normal Summoned (%d)" % s.monster_index(0, 1))
	check(not s._yes_no.is_empty(), "the human is asked")
	check(deck(d, 0) == [4, 2], "nothing happens before the answer")
	d.dialog_answer = 1
	d.dialog_answered = true
	tick(d, 60)
	check(s.monster_index(0, 2) == 2 and deck(d, 0) == [4], "Yes: Jack's Knight summoned from the Deck (zone2=%d deck=%s)" % [s.monster_index(0, 2), str(deck(d, 0))])

	# --- answer No ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 1, 3)
	d.dialog_answer = 0
	d.dialog_answered = true
	tick(d, 30)
	check(s.monster_index(0, 2) == 0 and deck(d, 0) == [2] and s._yes_no.is_empty(), "No: nothing summoned, question closed")

	# --- conditions: no Queen's Knight / no Jack's Knight / Set instead of Normal Summon ---
	d = new_duel(path)
	s = d._scripts[0]
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 0, 3)
	check(s._yes_no.is_empty(), "no Queen's Knight: no question")
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	set_deck(d, 0, [4])
	hand_summon(d, 0, 0, 1, 3)
	check(s._yes_no.is_empty(), "no Jack's Knight in the Deck: no question")
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	d.m.set_u32(DuelMem.pl(0) + DuelMem.P_HAND, 3)
	d.m.set_u8(DuelMem.pl(0) + DuelMem.P_HAND_N, 1)
	d.issue(0xc4, 3, 0x000 | 1, 0)   # bit 8 clear: Set face-down
	d.run_until_idle(2000)
	check(s.monster_index(0, 1) == 3 and not s.is_face_up(0, 1) and s._yes_no.is_empty(), "a Set King's Knight does not trigger")

	# --- another card Normal Summoned does not trigger it ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 1, 4)
	check(s._yes_no.is_empty() and s.monster_index(0, 1) == 4, "another card Normal Summoned: no question")

	# --- CPU summons without asking ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 1, 0, 1)
	set_deck(d, 1, [2, 4])
	hand_summon(d, 1, 0, 1, 3)
	tick(d, 80)
	check(s._yes_no.is_empty() and s.monster_index(1, 2) == 2 and deck(d, 1) == [4], "CPU: Jack's Knight summoned without a question (%d %s)" % [s.monster_index(1, 2), str(deck(d, 1))])

	if failures.is_empty():
		print("mod_summon_test: OK")
		quit(0)
	else:
		printerr("mod_summon_test: %d fallos" % failures.size())
		quit(1)
