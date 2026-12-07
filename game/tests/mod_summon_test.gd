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
## The human player activates it by hand: after the Normal Summon, hover King's Knight and click
## "Activate!" (it is also in the right-click cycle). The CPU uses it right after its Normal Summon.
## Built only from the loader's reusable pieces, so another "when Normal Summoned, Special Summon X
## from the Deck" card is a copy of this file with other keys:
##   on_normal_summoned (marks the placement) -> monster_effect_actions (offers "Activate!") ->
##   activate_monster_effect -> ask_yes_no -> glow -> special_summon_from_deck.

const ACTION_EFFECT := 8      # native "Activate!" menu action (bit of the action mask)
const REQUIRES := "queen"     # key of the card you must control
const SUMMONS := "jack"       # key of the card summoned from the Deck
const PROMPT := "Special Summon 1 \"Jack's Knight\" from your Deck?"
const FX_GLOW_FRAMES := 17

var _ready_keys := {}         # placement key -> true: Normal Summoned this turn, effect not used yet


func _init() -> void:
	effects = ["kings_knight"]


func on_normal_summoned(p: int, z: int, index: int) -> void:
	if not is_mine(index):
		return
	var key := place_key(p, z)
	_ready_keys[key] = true
	if p == 1:   # the CPU has no hover menu: it uses the effect right away
		schedule(0, _cpu_use.bind(z, key))


## The effect can only be used the turn it was Normal Summoned.
func on_end_phase() -> void:
	_ready_keys.clear()


func _usable(p: int, z: int, index: int) -> bool:
	if not is_mine(index) or not _ready_keys.get(place_key(p, z), false) or not is_face_up(p, z):
		return false
	return controls_card(p, REQUIRES) and can_special_summon_from_deck(p, SUMMONS)


func monster_effect_actions(p: int, z: int, index: int, mask: int) -> int:
	var phase := (m.u8(0xa133f2) >> 1) & 7
	if p != (m.u16(0xa133f2) & 1) or phase not in [2, 4] or not _usable(p, z, index):
		return mask
	return mask | ACTION_EFFECT


func activate_monster_effect(p: int, z: int, index: int, action: int) -> Variant:
	if action != 3 or not is_mine(index):
		return null
	if _usable(p, z, index):
		ask_yes_no(p, PROMPT, _resolve.bind(p, z, place_key(p, z)))
	return 1


func _cpu_use(z: int, key: int) -> bool:
	if duel.engine_busy():
		return false
	_resolve(1, z, key)
	return true


func _resolve(p: int, z: int, key: int) -> void:
	# The card must still be there, and the Deck and zones may have changed while asking.
	if place_key(p, z) != key or not _usable(p, z, monster_index(p, z)):
		return
	_ready_keys.erase(key)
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

	# --- King's Knight: Normal Summon, then the human activates it by hand ---
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)   # player 0's turn, Main Phase
	put(d, 0, 0, 1)
	set_deck(d, 0, [4, 2, 2])
	hand_summon(d, 0, 0, 1, 3)
	check(s.monster_index(0, 1) == 3 and s.is_face_up(0, 1), "King's Knight Normal Summoned (%d)" % s.monster_index(0, 1))
	check(s._yes_no.is_empty(), "no question pops up by itself after the summon")
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) != 0, "hovering King's Knight offers Activate!")
	check((s.monster_effect_actions(0, 1, 3, 0x10) & 0x10) != 0, "the native actions in the mask stay")
	check(s.activate_monster_effect(0, 1, 3, 4) == null, "another native action is left to the engine")
	check(deck(d, 0) == [4, 2, 2], "nothing happens before the click")
	check(s.activate_monster_effect(0, 1, 3, 3) == 1 and not s._yes_no.is_empty(), "Activate! asks the question")
	check(deck(d, 0) == [4, 2, 2], "nothing happens before the answer")
	d.dialog_answer = 1
	d.dialog_answered = true
	tick(d, 60)
	check(s.monster_index(0, 2) == 2 and deck(d, 0) == [4, 2], "Yes: one Jack's Knight summoned from the Deck (zone2=%d deck=%s)" % [s.monster_index(0, 2), str(deck(d, 0))])
	var glows: Array = d.events.filter(func(e: Dictionary) -> bool: return e["kind"] == "card_effect")
	check(glows.size() == 1 and glows[0]["loc"] == 0 and glows[0]["c"] == 1 and glows[0]["p"] == 0, "King's Knight glows exactly once (%s)" % str(glows))
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "used once: Activate! is gone even with another Jack's Knight in the Deck")

	# --- answer No: the effect stays available ---
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 1, 3)
	check(s.activate_monster_effect(0, 1, 3, 3) == 1, "Activate! (second duel)")
	d.dialog_answer = 0
	d.dialog_answered = true
	tick(d, 30)
	check(s.monster_index(0, 2) == 0 and deck(d, 0) == [2] and s._yes_no.is_empty(), "No: nothing summoned, question closed")
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) != 0, "No: Activate! is still offered")

	# --- not offered: other turn, other phase, End Phase, no Queen's Knight, no Jack's Knight, Set, another card ---
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 1, 3)
	d.m.set_u8(0xa133f2, 5)
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "not the player's turn: no Activate!")
	d.m.set_u8(0xa133f2, 6)   # phase 3
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "another phase: no Activate!")
	d.m.set_u8(0xa133f2, 4)
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) != 0, "back in the Main Phase: Activate!")
	s.on_end_phase()
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "next turn: the effect can no longer be used")
	check(s.activate_monster_effect(0, 1, 3, 3) == 1 and s._yes_no.is_empty(), "a stale click does nothing")

	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 0, 3)
	check((s.monster_effect_actions(0, 0, 3, 0) & 8) == 0, "no Queen's Knight: no Activate!")
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	put(d, 0, 0, 1)
	set_deck(d, 0, [4])
	hand_summon(d, 0, 0, 1, 3)
	check((s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "no Jack's Knight in the Deck: no Activate!")
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	d.m.set_u32(DuelMem.pl(0) + DuelMem.P_HAND, 3)
	d.m.set_u8(DuelMem.pl(0) + DuelMem.P_HAND_N, 1)
	d.issue(0xc4, 3, 0x000 | 1, 0)   # bit 8 clear: Set face-down
	d.run_until_idle(2000)
	check(s.monster_index(0, 1) == 3 and not s.is_face_up(0, 1) and (s.monster_effect_actions(0, 1, 3, 0) & 8) == 0, "a Set King's Knight has no Activate!")
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 4)
	put(d, 0, 0, 1)
	set_deck(d, 0, [2])
	hand_summon(d, 0, 0, 1, 4)
	check(s.monster_effect_actions(0, 1, 4, 0) == 0 and s.activate_monster_effect(0, 1, 4, 3) == null, "another card: nothing offered, left to the engine")

	# --- CPU summons without asking ---
	d = new_duel(path)
	s = d._scripts[0]
	d.m.set_u8(0xa133f2, 1 | 4)   # player 1's turn, Main Phase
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
