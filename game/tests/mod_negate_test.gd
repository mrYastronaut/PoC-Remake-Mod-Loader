extends SceneTree
## Chain link hook for mod scripts (on_effect_resolving, negate_link, discard_from_hand, ask_ok, hand
## choices) with the Arcana Knight Joker script: negates only effects that target it, once per turn,
## discarding the same type of card that the player clicks in the hand.
## godot --headless --path game --script res://tests/mod_negate_test.gd -- --storage=<dir vacio> --data=<dir vacio>

## Copy of scripts/arcana_joker.gd of the Arcana Knights mod, so this test needs nothing outside the repo.
const JOKER := r"""extends ModScript
## Arcana Knight Joker ("effect": "arcana_joker" in cards.json).
## Once per turn, when a Spell/Trap Card, or monster effect, is activated that targets this face-up
## card on the field (Quick Effect): you can discard the same type of card (Monster, Spell, or Trap);
## negate the effect.
##
## Only effects that TARGET the card count: the engine records the targets an effect chose in its
## chain link, and an effect that does not choose a target (Raigeki, Dark Hole, Mirror Force...)
## never names this card. Flow for the human player, right before the link resolves:
##   1. "Do you wish to activate ...'s effect?" (only if there is a card in hand to discard)
##   2. Yes: Joker sparkles.  3. "Discard 1 Spell/Trap/Monster card."  4. click the card in your hand.
##   5. the effect is negated with the engine's electrical negation animation.

const PROMPT := "Do you wish to activate \"%s's\" effect?"
const DISCARD := "Discard 1 %s card."
const FX_GLOW_FRAMES := 17

var _used := {}        # placement key -> true: already used this turn
var _asked := {}       # link serial -> true: the effect is being used
var _answered := {}    # link serial -> true: finished (negated or declined)
var _choosing := {}    # while the human picks the card to discard: {info, q, z, serial, cost}


func _init() -> void:
	effects = ["arcana_joker"]


func on_end_phase() -> void:
	_used.clear()
	_asked.clear()
	_answered.clear()


func on_effect_resolving(info: Dictionary) -> bool:
	var serial: int = info["serial"]
	if _answered.has(serial):
		return false
	if _asked.has(serial):
		return true
	if info["negated"]:
		return false
	for t: Dictionary in info["targets"]:
		var q: int = t["p"]
		var z: int = t["z"]
		if z > 4 or not is_mine(monster_index(q, z)) or not is_face_up(q, z) or _used.get(place_key(q, z), false):
			continue
		var cost := hand_positions_of_kind(q, info["kind"])
		if cost.is_empty():
			continue
		_asked[serial] = true
		ask_yes_no(q, PROMPT % card_name(monster_index(q, z)), _accept.bind(info, q, z, serial), _decline.bind(serial))
		return true
	return false


func _accept(info: Dictionary, q: int, z: int, serial: int) -> void:
	if not _still_valid(info, q, z):
		_answered[serial] = true
		return
	glow(q, z)
	schedule(FX_GLOW_FRAMES, _after_glow.bind(info, q, z, serial))


func _after_glow(info: Dictionary, q: int, z: int, serial: int) -> bool:
	if duel.engine_busy():
		return false
	var cost := hand_positions_of_kind(q, info["kind"])
	if not _still_valid(info, q, z) or cost.is_empty():
		_answered[serial] = true
		return true
	if q == 1:
		_finish(info, q, z, _cpu_pick(q, cost), serial)
		return true
	var kind_name := "Spell" if int(info["kind"]) == 0x16 else ("Trap" if int(info["kind"]) == 0x15 else "Monster")
	ask_ok(q, DISCARD % kind_name, _choose.bind(info, q, z, cost, serial))
	return true


func _choose(info: Dictionary, q: int, z: int, cost: Array, serial: int) -> void:
	var choices: Array[Dictionary] = []
	for pos: int in cost:
		choices.append({"p": q, "z": pos, "loc": 11})
	_choosing = {"info": info, "q": q, "z": z, "serial": serial, "cost": cost}
	duel.ask_field_target(choices)


func on_tick() -> void:
	if _choosing.is_empty() or not duel.field_target_answered:
		return
	var pick := int(duel.field_target_answer)
	duel.field_target_answered = false
	duel.field_target_answer = -1
	var c := _choosing
	_choosing = {}
	var cost: Array = c["cost"]
	if pick >= 0 and pick < cost.size():
		_finish(c["info"], c["q"], c["z"], cost[pick], c["serial"])
	else:
		_answered[c["serial"]] = true


func _still_valid(info: Dictionary, q: int, z: int) -> bool:
	return is_mine(monster_index(q, z)) and is_face_up(q, z) and not _used.get(place_key(q, z), false)


## The CPU discards the weakest Monster, or the first Spell/Trap.
func _cpu_pick(q: int, cost: Array) -> int:
	var best: int = cost[0]
	for pos: int in cost:
		if duel.ctype(hand_card_index(q, pos)) < 0x15 and duel.f445810(hand_card_index(q, pos)) < duel.f445810(hand_card_index(q, best)):
			best = pos
	return best


func _finish(info: Dictionary, q: int, z: int, pos: int, serial: int) -> void:
	_answered[serial] = true
	# The hand and field may have changed while asking.
	if not _still_valid(info, q, z) or pos >= hand_count(q) or not hand_positions_of_kind(q, info["kind"]).has(pos):
		return
	_used[place_key(q, z)] = true
	discard_from_hand(q, pos)
	negate_link(info)


func _decline(serial: int) -> void:
	_answered[serial] = true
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


## Cards (index = internal id): 1 Joker (effect arcana_joker), 2 Monster, 3 Monster, 4 Spell, 5 Trap, 6 Spell.
func tables(path: String) -> CardTables:
	var t := CardTables.new()
	t.ids.resize(8)
	t.props.resize(8)
	t.packs.resize(8)
	t.int_ids.resize(2048)
	var types := {4: 22, 5: 21, 6: 22}   # Spell 0x16, Trap 0x15; the rest are Monsters (Warrior 15)
	for i in range(1, 7):
		t.ids[i] = i
		t.int_ids[i] = i
		t.props[i] = ModCards.pack_prop({"atk": 3800 if i == 1 else 1000 + i * 100, "defense": 2500, "level": 9, "attribute": 6,
				"type_id": types.get(i, 15), "kind_bits": 2 if i == 1 else 0, "category": "monster"})
		t.packs[i] = 1
	t.mod_keys = {1: "t:joker"}
	t.mod_effects = {1: "arcana_joker"}
	t.mod_scripts = [{"mod": "t", "path": path}]
	return t


func new_duel(path: String) -> Duel:
	var d := Duel.new(tables(path))
	d.game_mode = Duel.GAME_REPLAY
	return d


func tick(d: Duel, frames: int) -> void:
	for i in frames:
		d.run_until_idle(200)
		for script: ModScript in d._scripts:
			script._poll_yes_no()
			script.on_tick()
		d._tick += 1
		d._run_tasks()


func put(d: Duel, p: int, z: int, index: int, up := true) -> void:
	var zone := DuelMem.zone(p, z)
	d.m.set_u16(zone, index)
	d.m.set_u16(zone + 4, 10 + z)
	d.m.set_u8(zone + 6, 2 if up else 0)


func hand(d: Duel, p: int, cards: Array) -> void:
	for i in cards.size():
		d.m.set_u32(DuelMem.pl(p) + DuelMem.P_HAND + i * 4, cards[i])
	d.m.set_u8(DuelMem.pl(p) + DuelMem.P_HAND_N, cards.size())


func hand_of(d: Duel, p: int) -> Array:
	var out: Array = []
	for i in d.m.u8(DuelMem.pl(p) + DuelMem.P_HAND_N):
		out.append(d.m.u16(DuelMem.pl(p) + DuelMem.P_HAND + i * 4) & 0xfff)
	return out


## A chain link at the top of the chain: card index, controller, where it is, targets [(p, z)].
## A Spell/Trap sits in the Spell/Trap zone `at` of its controller, a monster effect in a monster zone.
func link(d: Duel, index: int, controller: int, at: int, targets: Array) -> int:
	var entry := 0xa15e6c
	for i in 0x14:
		d.m.set_u8(entry + i, 0)
	d.m.set_u16(entry, index)
	d.m.set_u16(entry + 2, controller | (at << 4))
	d.m.set_u8(entry + 10, targets.size())
	for i in targets.size():
		d.m.set_u16(entry + 12 + i * 2, (int(targets[i][1]) << 8) | int(targets[i][0]))
	put(d, controller, at, index)
	return entry


func negated(d: Duel, entry: int) -> bool:
	return (d.m.u8(entry + 4) & 4) != 0


func answer(d: Duel, value: int, frames := 40) -> void:
	d.dialog_answer = value
	d.dialog_answered = true
	tick(d, frames)


func click_hand(d: Duel, p: int, pos: int) -> void:
	d.set_frame_input(0x200, 0, {"p": p, "loc": 11, "i": pos, "card": 1}, 0)
	d._resolve_field_target_input()
	tick(d, 40)


func events(d: Duel, kind: String) -> Array:
	return d.events.filter(func(e: Dictionary) -> bool: return e["kind"] == kind)


## The link starts resolving: opens the gate (what f53ca00 does in its state 4).
func open_gate(d: Duel, entry: int) -> bool:
	d._gate_serial += 1
	return d._chain_gate(entry)


## The whole human flow: Yes, the OK window, then the click on hand position `pos`.
func human_flow(d: Duel, s: ModScript, entry: int, pos: int, what: String) -> void:
	check(open_gate(d, entry) and not s._yes_no.is_empty(), what + ": asked whether to activate")
	answer(d, 1)
	check(events(d, "card_effect").size() == 1, what + ": Joker sparkles once (%d)" % events(d, "card_effect").size())
	check(not s._yes_no.is_empty() and not d.field_targeting(), what + ": the 'Discard 1 ... card' window opens")
	answer(d, 1, 10)
	check(d.field_targeting() and d._chain_gate(entry), what + ": the hand cards are choices and the link is held back")
	click_hand(d, 0, pos)


func _run() -> void:
	await process_frame
	var path := arg("storage", OS.get_user_data_dir()).path_join("arcana_joker.gd")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JOKER)
	file.close()
	var d := new_duel(path)
	var s: ModScript = d._scripts[0]

	# --- a Spell that targets Joker: Yes, click the Spell (even with only one) ---
	put(d, 0, 1, 1)
	hand(d, 0, [2, 4, 5])
	var e := link(d, 4, 1, 5, [[0, 1]])
	human_flow(d, s, e, 1, "Spell")
	check(negated(d, e), "the Spell is negated")
	check(hand_of(d, 0) == [2, 5], "the clicked Spell was discarded (%s)" % str(hand_of(d, 0)))
	check(events(d, "chain_disable").size() == 1 and events(d, "chain_disable")[0]["zone"] == 5 and events(d, "chain_disable")[0]["p"] == 1, "the electrical negation animation plays over the Spell")
	check(not d.field_targeting() and not d._chain_gate(e), "afterwards the link resolves (negated)")

	# --- once per turn (with another Spell available) ---
	hand(d, 0, [2, 4, 5])
	e = link(d, 4, 1, 5, [[0, 1]])
	d._gate_serial += 1
	d._chain_gate(e)
	tick(d, 20)
	check(not negated(d, e) and s._yes_no.is_empty(), "second time this turn: no question")
	s.on_end_phase()
	hand(d, 0, [2, 4, 5])
	e = link(d, 4, 1, 5, [[0, 1]])
	check(open_gate(d, e) and not s._yes_no.is_empty(), "next turn: asked again")
	answer(d, 0, 30)
	check(not negated(d, e) and hand_of(d, 0) == [2, 4, 5] and s._yes_no.is_empty() and not d.field_targeting(), "No: nothing negated, discarded or asked")

	# --- several Spells: the one that is clicked is discarded ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 1, 1)
	hand(d, 0, [2, 4, 5, 6])
	e = link(d, 4, 1, 5, [[0, 1]])
	human_flow(d, s, e, 3, "two Spells")
	check(negated(d, e) and hand_of(d, 0) == [2, 4, 5], "the clicked Spell (the last one) was discarded (%s)" % str(hand_of(d, 0)))
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 1, 1)
	hand(d, 0, [2, 4, 5, 6])
	e = link(d, 4, 1, 5, [[0, 1]])
	check(open_gate(d, e), "(opened)")
	answer(d, 1)
	answer(d, 1, 10)
	check(d.field_targetable(0, 11, 1) and d.field_targetable(0, 11, 3), "both Spells are choices")
	check(not d.field_targetable(0, 11, 0) and not d.field_targetable(0, 11, 2) and not d.field_targetable(0, 0, 1) and not d.field_targetable(1, 11, 1), "the Monster, the Trap, the field and the opponent's hand are not")
	d.set_frame_input(0x200, 0, {"p": 0, "loc": 11, "i": 0, "card": 2}, 0)
	d._resolve_field_target_input()
	check(d.field_targeting() and not d.field_target_answered and not negated(d, e), "clicking a card that is not a choice does nothing")

	# --- a monster effect needs a Monster ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	hand(d, 0, [4, 2, 3])
	e = link(d, 3, 1, 2, [[0, 0]])
	human_flow(d, s, e, 2, "monster effect")
	check(negated(d, e) and hand_of(d, 0) == [4, 2], "the clicked Monster was discarded (%s)" % str(hand_of(d, 0)))
	check(events(d, "chain_disable").size() == 1 and events(d, "chain_disable")[0]["zone"] == 2, "the negation animation plays over the monster")

	# --- a Trap needs a Trap ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 0, 1)
	hand(d, 0, [4, 2, 5])
	e = link(d, 5, 1, 6, [[0, 0]])
	human_flow(d, s, e, 2, "Trap")
	check(negated(d, e) and hand_of(d, 0) == [4, 2], "the clicked Trap was discarded (%s)" % str(hand_of(d, 0)))

	# --- not offered: effects that do not target it, other targets, face-down, nothing to discard ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 1, 1)
	put(d, 0, 2, 2)
	hand(d, 0, [4, 2])
	e = link(d, 4, 1, 5, [])
	open_gate(d, e)
	tick(d, 20)
	check(s._yes_no.is_empty() and not negated(d, e), "an effect without targets (Raigeki, Dark Hole...): no question")
	e = link(d, 4, 1, 5, [[0, 2]])
	open_gate(d, e)
	check(s._yes_no.is_empty() and not negated(d, e), "targets another monster: no question")
	e = link(d, 4, 1, 5, [[1, 1]])
	open_gate(d, e)
	check(s._yes_no.is_empty() and not negated(d, e), "targets the opponent's zone: no question")
	hand(d, 0, [2, 5])
	e = link(d, 4, 1, 5, [[0, 1]])
	open_gate(d, e)
	check(s._yes_no.is_empty() and not negated(d, e), "no Spell in hand: no question")
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 1, 1, false)
	hand(d, 0, [4])
	e = link(d, 4, 1, 5, [[0, 1]])
	open_gate(d, e)
	check(s._yes_no.is_empty() and not negated(d, e), "face-down Joker: no question")

	# --- the CPU negates without asking and discards its weakest Monster ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 1, 3, 1)
	hand(d, 1, [4, 2])
	e = link(d, 4, 0, 5, [[1, 3]])
	open_gate(d, e)
	tick(d, 80)
	check(negated(d, e) and hand_of(d, 1) == [2], "CPU Joker negates and discards its Spell (%s)" % str(hand_of(d, 1)))
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 1, 3, 1)
	hand(d, 1, [3, 2, 4])
	e = link(d, 3, 0, 0, [[1, 3]])
	put(d, 0, 0, 3)
	open_gate(d, e)
	tick(d, 80)
	check(negated(d, e) and hand_of(d, 1) == [3, 4], "CPU discards its weakest Monster (%s)" % str(hand_of(d, 1)))

	# --- the engine's resolution state calls the gate before the link resolves ---
	d = new_duel(path)
	s = d._scripts[0]
	put(d, 0, 1, 1)
	hand(d, 0, [4])
	e = link(d, 4, 1, 5, [[0, 1]])
	d.m.set_u16(0xa15fc0, 0)
	d.m.set_u32(0xa15fd0, 4 << 1)
	check(d.f53ca00() == 1 and not s._yes_no.is_empty(), "f53ca00 state 4 waits for the answer")
	answer(d, 1)
	answer(d, 1, 10)
	click_hand(d, 0, 0)
	check(negated(d, e) and hand_of(d, 0).is_empty(), "the answer is applied before the link resolves")

	if failures.is_empty():
		print("mod_negate_test: OK")
		quit(0)
	else:
		printerr("mod_negate_test: %d fallos" % failures.size())
		quit(1)
