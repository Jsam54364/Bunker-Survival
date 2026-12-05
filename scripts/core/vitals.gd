extends Node
## You (autoload "Vitals"). Simulated in game minutes; nothing here is ever shown as a
## number: you feel it (Stage 5's body feedback reads the cue functions at the bottom).
##
##   hunger, thirst, energy   1 = fine. They run down while you're awake (slower asleep;
##                            sleep is what brings energy back). Empty: they cost health
##   health                   comes back slowly while you're fed, watered, not bleeding
##                            and breathing; faster asleep. At 0 you black out
##   bleeding                 0..1: cuts. Light ones stop by themselves, deep ones need a
##                            bandage. wounds: the blood on your arms, fading as you heal
##   sprain                   0..1: a limp, slower walking; heals over days (painkillers
##                            dull it)
##   dose                     radiation taken in (rad); the badge on your watch strap darkens
##                            with it, and past SICK_DOSE it makes you ill
##   breath                   the air you're breathing now (the gas mask filters it while its
##                            filter lasts); choke builds up while it's bad

signal blackout          # health ran out
signal collapsed         # too tired to stay on your feet
signal cue(kind: String) # "growl", "cough": your body's little reminders
signal hurt(kind: String)

const SICK_DOSE := 150.0
const DOSE_FULL_BADGE := 400.0   # the badge's film is black

var hunger := 0.8
var thirst := 0.75
var energy := 0.9
var health := 1.0
var bleeding := 0.0
var wounds := 0.0
var bandage_h := 0.0
var bandage_side := "l"
var sprain := 0.0
var dose := 0.0
var breath := 1.0
var choke := 0.0
var mask_on := false
var mask_filter := 0.0
var mask_cracked := 0.0
var painkiller_h := 0.0
var iodine_h := 0.0
var asleep := false
var heal_rate := 1.0      # sleeping in the med bay's bed heals faster

var env_air := 1.0       # the air where you stand (set every frame by main)
var env_dose := 0.0      # rad an hour where you stand
var _cue_t := {"growl": 40.0, "cough": 25.0}
var _out := false        # blackout signalled, waiting for main to deal with it


func _process(delta: float) -> void:
	advance(delta * Game.MINUTES_PER_SECOND)
	_cues(delta)


func advance(minutes: float) -> void:
	while minutes > 0.0:
		var m := minf(minutes, 1.0)
		_step(m / 60.0)
		minutes -= m


func _step(h: float) -> void:
	var awake := not asleep
	hunger = maxf(hunger - h / (36.0 if awake else 60.0), 0.0)
	thirst = maxf(thirst - h / (24.0 if awake else 40.0), 0.0)
	energy = clampf(energy + h * (1.0 / 7.0 if asleep else -1.0 / 18.0), 0.0, 1.0)

	# Air: through the mask's filter while it lasts (a cracked mask leaks).
	var air := env_air
	if mask_on and mask_filter > 0.0:
		air = lerpf(maxf(env_air, 0.96), env_air, mask_cracked * 0.6)
		mask_filter = maxf(mask_filter - h * (1.0 / 5.0 if env_air < 0.6 else 1.0 / 60.0), 0.0)
	elif mask_on:
		air = env_air * 0.8   # a spent filter: you're sucking through a clogged can
	breath = air
	if breath < 0.45:
		choke = minf(choke + h * (0.45 - breath) * 3.0, 1.0)
	else:
		choke = maxf(choke - h * 1.5, 0.0)

	dose += env_dose * h * (0.5 if iodine_h > 0.0 else 1.0)

	if bandage_h > 0.0:
		bleeding = maxf(bleeding - h * 2.0, 0.0)
	elif bleeding < 0.4:
		bleeding = maxf(bleeding - h * 0.12, 0.0)
	bandage_h = maxf(bandage_h - h, 0.0)
	sprain = maxf(sprain - h * (0.06 if asleep else 0.025), 0.0)
	painkiller_h = maxf(painkiller_h - h, 0.0)
	iodine_h = maxf(iodine_h - h, 0.0)

	var dmg := bleeding * 0.35 + choke * 0.5 + sickness() * 0.12
	if hunger <= 0.0:
		dmg += 0.03
	if thirst <= 0.0:
		dmg += 0.08
	if energy <= 0.0:
		dmg += 0.02
	var regen := 0.0
	if hunger > 0.25 and thirst > 0.25 and bleeding < 0.05 and choke < 0.05:
		regen = 0.07 * heal_rate if asleep else 0.03
	health = clampf(health + (regen - dmg) * h, 0.0, 1.0)
	if health > 0.5 and bleeding < 0.05:
		wounds = maxf(wounds - h * 0.04, 0.0)

	if health <= 0.0 and not _out:
		_out = true
		blackout.emit()
	elif energy <= 0.0 and awake:
		collapsed.emit()


## Real-time body reminders while something's wrong.
func _cues(delta: float) -> void:
	if asleep:
		return
	for kind: String in _cue_t:
		_cue_t[kind] -= delta
		if _cue_t[kind] > 0.0:
			continue
		var need := 0.0
		if kind == "growl":
			need = clampf((0.3 - hunger) / 0.3, 0.0, 1.0)
		else:
			need = clampf(maxf((0.3 - thirst) / 0.3, (0.6 - breath) / 0.6) + choke, 0.0, 1.0)
		if need > 0.0:
			cue.emit(kind)
			_cue_t[kind] = lerpf(140.0, 35.0, need) * randf_range(0.7, 1.3)
		else:
			_cue_t[kind] = 10.0


# ---------------------------------------------------------------------------- events

## Cut on something sharp.
func cut(depth: float) -> void:
	bleeding = clampf(bleeding + depth, 0.0, 1.0)
	wounds = clampf(wounds + depth * 0.8, 0.0, 1.0)
	health = maxf(health - depth * 0.08, 0.0)
	hurt.emit("cut")


## A bad landing.
func twist(amount: float) -> void:
	sprain = clampf(sprain + amount, 0.0, 1.0)
	health = maxf(health - amount * 0.06, 0.0)
	hurt.emit("sprain")


## Woken up after a blackout (main moved you to your bunk).
func revive() -> void:
	_out = false
	health = maxf(health, 0.22)
	bleeding = 0.0
	choke = 0.0
	energy = maxf(energy, 0.5)
	hunger = maxf(hunger, 0.12)
	thirst = maxf(thirst, 0.12)


## Use an item on yourself. Returns what happened ("" if it isn't for that).
func use(id: String) -> String:
	var info: Dictionary = Items.DB.get(id, {})
	var u: Dictionary = info.get("use", {})
	if u.is_empty():
		return ""
	var said := ""
	if u.has("eat"):
		hunger = minf(hunger + float(u.eat), 1.0)
		said = "eat"
	if u.has("drink"):
		thirst = minf(thirst + float(u.drink), 1.0)
		said = "drink" if said == "" else said
	if u.has("bandage"):
		bandage_h = 24.0
		bleeding = maxf(bleeding - 0.5, 0.0)
		said = "bandage"
	if u.has("heal"):
		health = minf(health + float(u.heal), 1.0)
		wounds = maxf(wounds - float(u.heal), 0.0)
		said = "treat" if said == "" else said
	if u.has("painkiller"):
		painkiller_h = float(u.painkiller)
		said = "pills"
	if u.has("iodine"):
		iodine_h = float(u.iodine)
		dose = maxf(dose - 15.0, 0.0)
		said = "pills"
	if u.has("mask"):
		if mask_on:
			return ""
		mask_on = true
		mask_filter = maxf(mask_filter, float(u.get("filter", 0.6)))
		said = "mask"
	if u.has("mask_filter"):
		if not mask_on:
			return ""
		mask_filter = 1.0
		said = "filter"
	return said


# ---------------------------------------------------------------------------- cues (0..1)

func sickness() -> float:
	return clampf((dose - SICK_DOSE) / 250.0, 0.0, 1.0)


func badge() -> float:
	return clampf(dose / DOSE_FULL_BADGE, 0.0, 1.0)


func _dulled(x: float) -> float:
	return x * (0.45 if painkiller_h > 0.0 else 1.0)


## How fast you can walk, as a fraction of normal.
func speed_factor() -> float:
	var s := 1.0
	s -= 0.3 * clampf((0.3 - energy) / 0.3, 0.0, 1.0)
	s -= 0.12 if hunger < 0.1 else 0.0
	s -= 0.15 if thirst < 0.1 else 0.0
	s -= _dulled(0.4 * sprain)
	s -= 0.3 * clampf((0.4 - health) / 0.4, 0.0, 1.0)
	s -= 0.25 * choke
	return clampf(s, 0.4, 1.0)


func hand_shake() -> float:
	var x := maxf(0.5 * clampf((0.3 - hunger) / 0.3, 0.0, 1.0), clampf((0.45 - health) / 0.45, 0.0, 1.0))
	x = maxf(x, maxf(choke * 0.7, sickness() * 0.8))
	return _dulled(x)


func desaturation() -> float:
	return clampf(maxf(maxf((0.6 - health) / 0.6 * 0.85, (0.25 - thirst) / 0.25 * 0.6), sickness() * 0.5), 0.0, 1.0)


func blur() -> float:
	return clampf(maxf((0.35 - health) / 0.35 * 0.8, (0.15 - energy) / 0.15 * 0.5), 0.0, 1.0)


func darkness() -> float:
	return clampf(maxf(choke, (0.3 - health) / 0.3 * 0.7), 0.0, 1.0)


## Heavy breathing (camera and mask): bad air, hurt, worn out, or the mask itself.
func breathing() -> float:
	var x := maxf(clampf((0.6 - breath) / 0.6, 0.0, 1.0), clampf((0.5 - health) / 0.5, 0.0, 1.0) * 0.6)
	x = maxf(x, maxf(choke, clampf((0.2 - energy) / 0.2, 0.0, 1.0) * 0.4))
	return clampf(x + (0.2 if mask_on else 0.0), 0.0, 1.0)


## How hard your eyes want to close (heavy blinks).
func drowsy() -> float:
	return clampf((0.3 - energy) / 0.3, 0.0, 1.0)


func limp() -> float:
	return _dulled(sprain)


func blood() -> float:
	return clampf(wounds + bleeding * 0.3, 0.0, 1.0)


# ---------------------------------------------------------------------------- saving

const SAVED := ["hunger", "thirst", "energy", "health", "bleeding", "wounds", "bandage_h", "sprain", "dose", "breath", "choke", "mask_on", "mask_filter", "mask_cracked", "painkiller_h", "iodine_h"]
var _defaults := {}


func _ready() -> void:
	for k: String in SAVED:
		_defaults[k] = _copy(get(k))


func reset() -> void:
	for k: String in SAVED:
		set(k, _copy(_defaults[k]))
	_out = false
	asleep = false
	env_air = 1.0
	env_dose = 0.0


func to_dict() -> Dictionary:
	var d := {}
	for k: String in SAVED:
		d[k] = _copy(get(k))
	return d


func from_dict(d: Dictionary) -> void:
	reset()
	for k: String in SAVED:
		if d.has(k):
			var v: Variant = d[k]
			if get(k) is Array:
				var arr: Array = get(k)
				arr.clear()
				for x: Variant in v:
					arr.append(x)
			else:
				set(k, type_convert(v, typeof(get(k))))


static func _copy(v: Variant) -> Variant:
	return v.duplicate() if v is Array or v is Dictionary else v
