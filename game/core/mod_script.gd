class_name ModScript
extends RefCounted
## Base class for mod scripts: GDScript files shipped inside a mod (mod.json "scripts") that give
## its cards effects the engine does not have built in. A script extends this class, lists the
## cards.json "effect" keys it implements in `effects`, and overrides only the hooks it needs.
## ModDuel calls the hooks; with no scripts loaded the duel engine behaves exactly as before.
##
## Scripts run with the full power of the game and load for every active mod that includes them.
## Docs: docs/MODDING.md ("Scripts").
##
## Hooks that return Variant return `null` for "not handled": the engine then runs its original
## behavior for that call.

var duel: ModDuel          ## the running duel (every engine function and `duel.m` memory)
var m: DuelMem             ## shortcut for duel.m
var cards: CardTables      ## shortcut for duel.cards
var mod_id := ""           ## id of the mod this script came from
var effects: Array = []    ## cards.json "effect" keys this script implements


## Called once, right after `duel`, `m` and `cards` are set.
func on_setup() -> void:
	pass


## Once per engine tick (FUN_0053dbf0), after the original step. Use it to watch the field.
func on_tick() -> void:
	pass


## After the engine computed a monster's effective stats (FUN_00546470) for any face-up monster
## in zone `z` (0-4) of player `p`. `out` is the address of the result block: ATK at +4, DEF at
## +8 (read with duel.m.u32, write with duel.m.set_u32). `index` is the card's table index.
func on_stats(_p: int, _z: int, _index: int, _out: int) -> void:
	pass


## A card was placed on the field by a summon command (FUN_00405d10). Normal Summons with
## tributes that go through the engine's summon path arrive here too.
func on_placed(_p: int, _z: int, _index: int) -> void:
	pass


## A monster was Normal Summoned face-up from the hand into zone z of player p (not Set, not
## Special Summoned). `index` is its table index. Use it for "when this card is Normal Summoned".
func on_normal_summoned(_p: int, _z: int, _index: int) -> void:
	pass


## A chain link (an activated card or effect) is about to resolve. `info` describes it:
## entry (chain entry address), serial (distinct for every link that resolves), index and kind of the
## card (monster < 0x15, Trap 0x15, Spell 0x16), controller, negated, and targets: [{p, z}] the
## monsters/cards the effect targets (empty for effects that do not target). Return true to hold the
## resolution back while you ask or pay something; it is called again every tick until you return
## false. Use negate_link(info) to negate the effect.
func on_effect_resolving(_info: Dictionary) -> bool:
	return false


## The first tick of an End Phase, once the phase announcement was issued. Queue anything that
## has to finish before the turn ends with duel.schedule(..., "end_phase").
func on_end_phase() -> void:
	pass


## The card `idx` (table index) of this script's effect in player `p`'s hand: can it be
## summoned? 1 / 0, or null to use the original rule (FUN_0057a490).
func can_summon_from_hand(_p: int, _idx: int) -> Variant:
	return null


## Same for the CPU (player 1) (FUN_0057d060): are there tributes to summon `idx`?
func cpu_can_summon(_idx: int) -> Variant:
	return null


## The human summon flow for one of this script's cards (FUN_0056e6e0, called every tick while
## the action runs). Return the original's return value, or null to run the original.
func human_summon(_mode: int, _alternate: int) -> Variant:
	return null


## The CPU summon flow for one of this script's cards. 0 = no option, 1 = summoned, 2 = flipped
## a tribute. Return null to run the original.
func cpu_summon(_player: int, _hand: int, _fallback: int, _immediate: bool, _defensive: bool) -> Variant:
	return null


## Optional field effect hooks. Return the native action mask with any supported action bits.
func monster_effect_actions(_p: int, _z: int, _index: int, _mask: int) -> int:
	return _mask


## Labels for the native 2/3-option effect picker. Return [] to use activate_monster_effect().
func monster_effect_choices(_p: int, _z: int, _index: int) -> Array[String]:
	return []


## Prompt for monster_effect_choices(); the game popup renders the labels with its stock option art.
func monster_effect_choice_prompt(_p: int, _z: int, _index: int) -> String:
	return "Choose an effect:"


## Whether an effect choice can currently be used. Disabled choices remain visible in gray.
func monster_effect_choice_enabled(_p: int, _z: int, _index: int, _choice: int) -> bool:
	return true


## Called after the player chooses one label from monster_effect_choices().
func activate_monster_effect_choice(_p: int, _z: int, _index: int, _choice: int) -> Variant:
	return null


## Extend the engine's hand-card action mask for a script-backed effect.
func hand_effect_actions(_p: int, _hand: int, _index: int, mask: int) -> int:
	return mask


## Should summon-response windows be skipped for this card?
func blocks_responses(_index: int) -> bool:
	return false


## Called when a selected field action is dispatched. Return null to use the native effect;
## return an int to handle it in the mod script.
func activate_monster_effect(_p: int, _z: int, _index: int, _action: int) -> Variant:
	return null


## Something happened in the duel: every engine command is announced twice, before it runs
## (`after` false) and when it finished (`after` true). `name` is the command's name from
## ModEvents ("turn_start", "turn_end", "draw", "summon", "lp_loss", "lp_gain", "position_change",
## "flip", "effect_animation", "hand_monster", "hand_spell_trap") or "op_<hex>" for any other
## command. `event` holds the command registers (op, p, a, b, c) and the decoded fields that are
## known for it (amount, count, zone, card_id). This is the general way to react to the game;
## no engine change is needed to listen to another command.
func on_event(_name: String, _event: Dictionary, _after: bool) -> void:
	pass


# --- rules: the engine asks, scripts answer ---------------------------------------------------------
# Called for every monster on the field, for every loaded script (so a card can restrict other
# cards too). Return false to forbid, or null for "no opinion". Any script answering false wins.

## May the monster in zone z of player p attack? (`index` is the monster's table index.)
func rule_can_attack(_p: int, _z: int, _index: int) -> Variant:
	return null


## May the monster change its battle position?
func rule_can_change_position(_p: int, _z: int, _index: int) -> Variant:
	return null


## May the monster be chosen as a Tribute?
func rule_can_be_tribute(_p: int, _z: int, _index: int) -> Variant:
	return null


# --- helpers ----------------------------------------------------------------------------------

func effect_of(index: int) -> String:
	return str(cards.mod_effects.get(duel.f401a70(index), ""))


func is_mine(index: int) -> bool:
	return index != 0 and effects.has(effect_of(index))


func trace(text: String) -> void:
	duel._trace(text)


func trace_change(key: String, value: Variant, text: String) -> void:
	duel._trace_change(key, value, text)


func place_key(p: int, z: int) -> int:
	return duel.place_key(p, z)


func schedule(delay: int, task: Callable, tag := "") -> void:
	duel.schedule(delay, task, tag)


func pending(tag := "") -> bool:
	return duel.has_pending(tag)


# --- actions: the toolbox, so scripts do not touch raw engine memory ------------------------------

## Life Points of player p.
func lp(p: int) -> int:
	return m.u16(DuelMem.pl(p & 1))


## Cards in the hand of player p.
func hand_count(p: int) -> int:
	return m.u8(DuelMem.pl(p & 1) + DuelMem.P_HAND_N)


## Table index of the monster in zone z (0-4) of player p, 0 if the zone is empty.
func monster_index(p: int, z: int) -> int:
	return m.u16(DuelMem.zone(p & 1, z)) & 0xfff


func is_face_up(p: int, z: int) -> bool:
	return (m.u8(DuelMem.zone(p & 1, z) + 6) & 2) != 0


func is_defense(p: int, z: int) -> bool:
	return (m.u8(DuelMem.zone(p & 1, z) + 6) & 1) != 0


## Current ATK of the monster in zone z (with every modifier).
func atk_of(p: int, z: int) -> int:
	var tmp := m.local(12)
	duel.f546470(p & 1, z, tmp)
	return ModEffects.s32(m.u32(tmp + 4))


## Every monster on the field: [[p, zone, table_index], ...].
func each_monster() -> Array:
	var out: Array = []
	for p in range(2):
		for z in range(5):
			var index := monster_index(p, z)
			if index != 0:
				out.append([p, z, index])
	return out


## Pay Life Points with the game's LP animation (the engine command does the deduction).
func pay_lp(p: int, amount: int) -> void:
	duel.issue(((p & 1) << 15) | 0x43, amount, 1, 0)


## Gain Life Points with the game's LP animation.
func gain_lp(p: int, amount: int) -> void:
	duel.issue(((p & 1) << 15) | 0x42, amount, 1, 0)


## Destroy the monster in zone z of player p (sends it to the Graveyard).
func destroy_monster(p: int, z: int) -> void:
	duel.f54e250(p & 1, z, 1)


## The game's effect glow on the monster in zone z.
func glow(p: int, z: int) -> void:
	var index := monster_index(p, z)
	if index != 0:
		duel.present("card_effect", {"p": p & 1, "card": duel.f401a70(index), "loc": 0, "c": z})


# --- cards of this mod, by their cards.json key ---------------------------------------------------

## Table index of this mod's card with that cards.json "key" (0 if it is not loaded).
func card_index(key: String) -> int:
	var full := "%s:%s" % [mod_id, key]
	for id in cards.mod_keys:
		if cards.mod_keys[id] == full:
			return cards.index_of(int(id))
	return 0


## Internal id of this mod's card with that key (0 if it is not loaded).
func card_internal_id(key: String) -> int:
	var full := "%s:%s" % [mod_id, key]
	for id in cards.mod_keys:
		if cards.mod_keys[id] == full:
			return int(id)
	return 0


## Is the table index `index` this mod's card `key`?
func is_card(index: int, key: String) -> bool:
	var want := card_index(key)
	return want != 0 and (index & 0xfff) == want


## Does player p control a face-up monster that is this mod's card `key`?
func controls_card(p: int, key: String) -> bool:
	for z in range(5):
		if is_card(monster_index(p, z), key) and is_face_up(p, z):
			return true
	return false


## First empty monster zone of player p, -1 if there is none.
func free_monster_zone(p: int) -> int:
	for z in range(5):
		if monster_index(p, z) == 0:
			return z
	return -1


## Is this mod's card `key` in the Deck of player p?
func deck_has(p: int, key: String) -> bool:
	var want := card_index(key)
	if want == 0:
		return false
	var base := DuelMem.pl(p & 1)
	for i in range(m.u8(base + DuelMem.P_DECK_N)):
		if (m.u16(base + DuelMem.P_DECK + i * 4) & 0xfff) == want:
			return true
	return false


## Can player p Special Summon this mod's card `key` from the Deck right now (it is in the Deck
## and a monster zone is free)?
func can_special_summon_from_deck(p: int, key: String) -> bool:
	return free_monster_zone(p) >= 0 and deck_has(p, key)


## Special Summon this mod's card `key` from the Deck of player p into the first free monster zone
## (face-up; Defense Position if `defense`). Takes the card out of the Deck and issues the engine's
## summon command (0x71), so the summon animation and every event/hook run as for any summon.
## Returns false (and does nothing) if the card is not in the Deck or no zone is free.
func special_summon_from_deck(p: int, key: String, defense := false) -> bool:
	p &= 1
	var zone := free_monster_zone(p)
	var internal := card_internal_id(key)
	if zone < 0 or internal == 0:
		return false
	var entry := m.local(4)
	if duel.f5428a0(p, internal, entry) == 0:
		return false
	var a := (zone << 12) | (int(defense) << 9) | 0x100 | DuelMem.LOC_DECK
	duel.issue((p << 15) | 0x71, a, m.u16(entry), m.u16(entry + 2))
	return true


# --- optional effects: "you can ..." --------------------------------------------------------------

var _yes_no: Dictionary = {}   # {"yes": Callable} while a Yes/No question is open


## Ask player p whether to use an optional effect. The CPU (p == 1) always says yes. `on_yes` runs
## once the engine is idle again. Does nothing if another question is already open.
func ask_yes_no(p: int, prompt: String, on_yes: Callable, on_no := Callable()) -> void:
	if p & 1:
		schedule(0, _when_idle.bind(on_yes))
		return
	if not _yes_no.is_empty():
		return
	_yes_no = {"yes": on_yes, "no": on_no}
	duel.ask_literal(prompt)


## Shows the game's one-button OK window with literal text, then runs `on_ok` once the engine is idle.
## The CPU does not see it.
func ask_ok(p: int, text: String, on_ok: Callable) -> void:
	if p & 1:
		schedule(0, _when_idle.bind(on_ok))
		return
	if not _yes_no.is_empty():
		return
	_yes_no = {"yes": on_ok, "no": on_ok}
	duel.ask_ok(text)


## Scheduled task: runs `task` once the engine is idle (returns false to be retried until then).
func _when_idle(task: Callable) -> bool:
	if duel.engine_busy():
		return false
	task.call()
	return true


## Called by ModDuel every tick (before on_tick): resolves the open Yes/No question.
func _poll_yes_no() -> void:
	if _yes_no.is_empty() or duel.engine_busy():
		return
	if not duel.dialog_open.is_empty() or not duel.dialog_answered:
		return
	var yes := int(duel.dialog_answer) == 1
	duel.dialog_answered = false
	duel.dialog_answer = -1
	duel.dialog_custom_choices = false
	var callback: Callable = _yes_no["yes"]
	var on_no: Callable = _yes_no.get("no", Callable())
	_yes_no = {}
	if yes:
		callback.call()
	elif on_no.is_valid():
		on_no.call()


# --- chain links, hand and discards ----------------------------------------------------------------

## Negates the chain link described by `info` (see on_effect_resolving): its effect does not resolve.
## A Spell/Trap is shown negated and goes to the graveyard, like the engine's own negations.
func negate_link(info: Dictionary) -> void:
	var entry: int = info["entry"]
	var flags := m.u16(entry + 2)
	var loc := (flags >> 4) & 0x3f
	if int(info["kind"]) >= 0x15:
		# Spell/Trap on the field: the engine's negation command, with the electrical animation.
		duel.issue((flags << 15) | 0xb1, loc, 1, 0)
	elif loc < 5:
		# Monster effect: the same animation (duel/chain/disable) over the monster.
		var zone := DuelMem.zone(flags & 1, loc)
		duel.present("chain_disable", {"p": flags & 1, "zone": loc, "defense": m.u8(zone + 6) & 1})
	m.set_u8(entry + 4, m.u8(entry + 4) | 4)


## Table index of the card at hand position `pos` of player p.
func hand_card_index(p: int, pos: int) -> int:
	return m.u16(DuelMem.pl(p & 1) + DuelMem.P_HAND + pos * 4) & 0xfff


## Hand positions of player p holding a card of that kind (0x15 Trap, 0x16 Spell, below 0x15 Monster).
func hand_positions_of_kind(p: int, kind: int) -> Array:
	var out: Array = []
	for pos in range(hand_count(p)):
		var k := duel.ctype(hand_card_index(p, pos))
		if k == kind or (kind < 0x15 and k < 0x15):
			out.append(pos)
	return out


## Discards the card at hand position `pos` of player p (the engine's own discard command).
func discard_from_hand(p: int, pos: int) -> void:
	duel.issue(((p & 1) << 15) | 0xc0, pos, 1, 0)


## Name of a card for a dialog (the card database when it is available).
func card_name(index: int) -> String:
	var id := duel.f401a70(index) & 0xffff
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var db: Node = (loop as SceneTree).root.get_node_or_null("CardDB")
		if db != null and db.has_method("name_of"):
			return str(db.call("name_of", id))
	return "card %d" % id

