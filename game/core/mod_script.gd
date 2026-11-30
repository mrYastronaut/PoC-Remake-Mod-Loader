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
