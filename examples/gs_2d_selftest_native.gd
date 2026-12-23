extends "res://examples/gs_2d_selftest_net.gd"

## Self-test layer: gs-sim's motor against the script's, and the subclasses that keep the script.
## Without the library both sides are the script, so the counts below fail anywhere but on CI.


class SlowMotor:
	extends GS2DMotor

	func _speed_limit(state: GS2DState, command: GS2DCommand) -> float:
		return super(state, command) * 0.5


class StickyWalls:
	extends GS2DBodyFlat

	func move(from: Vector2, _motion: Vector2, _radius: float) -> Hit:
		var hit := Hit.new()
		hit.position = from
		return hit


class HeavyRules:
	extends GS2DMassRules

	func speed_scale(mass: float) -> float:
		return super(mass) * 0.5


class EagerCommand:
	extends GS2DCommand

	func is_pressed(button: int) -> bool:
		return button == BUTTON_BOOST or super(button)


## Only a build server may run without the library, and never when GS_SIM_REQUIRE_NATIVE=1 or --require-native asks.
func _waived(native_class: StringName) -> bool:
	if OS.get_environment("GS_SIM_REQUIRE_NATIVE") == "1" or "--require-native" in OS.get_cmdline_user_args():
		return false
	return OS.has_environment("CI") and not ClassDB.class_exists(native_class)


## How many of a plain crowd the library itself moved in [param mode], with and without a body: 12 of 12.
func _library_moved(rng: RandomNumberGenerator, mode: int) -> int:
	var moved := 0
	for body: GS2DBody in [null, _pillars()]:
		var motor := _native_motor(_random_tunables(rng, mode), body)
		if motor._kernel == null or not motor._is_plain():
			continue
		var states: Array[GS2DState] = []
		var commands: Array[GS2DCommand] = []
		for index in range(6):
			states.append(_random_state(rng))
			commands.append(_random_command(rng))
		moved += int(motor._kernel.simulate_all(states, commands, motor.tunables, body, STEP, 1))
	return moved


func _script_motor(tunables: GS2DTunables, body: GS2DBody) -> GS2DMotor:
	GS2DMotor.use_native = false
	var motor := GS2DMotor.with_tunables(tunables)
	GS2DMotor.use_native = true
	motor.body = body
	return motor


func _native_motor(tunables: GS2DTunables, body: GS2DBody) -> GS2DMotor:
	var motor := GS2DMotor.with_tunables(tunables)
	motor.body = body
	return motor


func _pillars() -> GS2DBodyFlat:
	var body := GS2DBodyFlat.centred(Vector2(700.0, 500.0))
	return body.add_obstacle(Vector2(90.0, 20.0), 60.0).add_obstacle(Vector2(-140.0, -70.0), 45.0)


func _random_tunables(rng: RandomNumberGenerator, mode: int) -> GS2DTunables:
	var tunables := GS2DTunables.topdown()
	if mode == GS2DTunables.Mode.THRUST:
		tunables = GS2DTunables.thrust()
	elif mode == GS2DTunables.Mode.BLOB:
		tunables = GS2DTunables.blob()
	tunables.max_speed = rng.randf_range(100.0, 900.0)
	tunables.turn_authority = rng.randf_range(0.2, 1.1)
	tunables.follow_aim = rng.randf() < 0.5
	tunables.face_velocity = rng.randf() < 0.7
	tunables.bounce_off_walls = rng.randf() < 0.5
	tunables.restitution = rng.randf()
	tunables.boost_mass_cost = rng.randf_range(0.0, 20.0)
	tunables.mass_rules = GS2DMassRules.cell_eating() if rng.randf() < 0.6 else null
	return tunables


func _random_command(rng: RandomNumberGenerator) -> GS2DCommand:
	var command := GS2DCommand.new()
	if rng.randf() < 0.85:
		command.move = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		command.aim = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
	command.reach = rng.randf_range(0.0, 200.0)
	command.buttons = rng.randi_range(0, 7)
	return command


func _random_state(rng: RandomNumberGenerator) -> GS2DState:
	var state := GS2DState.at(
		Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-200.0, 200.0)), rng.randf_range(1.0, 30.0))
	state.mass = rng.randf_range(1.0, 900.0)
	state.facing = rng.randf_range(-PI, PI)
	state.active = rng.randf() < 0.9
	if rng.randf() < 0.4:
		state.admin = GS2DAdminModifiers.speed_bits(rng.randi_range(0, 3), 2.0)
	return state


## Exact, unlike [method GS2DState.matches]: a predicted body has to land on the same bits.
func _same_state(a: GS2DState, b: GS2DState) -> bool:
	return (
		a.position == b.position and a.velocity == b.velocity and a.facing == b.facing
		and a.radius == b.radius and a.mass == b.mass and a.tick == b.tick
	)


## Runs one random crowd three ways, and names the first tick that differs.
func _race(rng: RandomNumberGenerator, mode: int, body: GS2DBody) -> String:
	var tunables := _random_tunables(rng, mode)
	var script_motor := _script_motor(tunables, body)
	var native_motor := _native_motor(tunables, body)
	var scripted: Array[GS2DState] = []
	var single: Array[GS2DState] = []
	var listed: Array[GS2DState] = []
	for index in range(6):
		var state := _random_state(rng)
		scripted.append(state)
		single.append(state.duplicate_state())
		listed.append(state.duplicate_state())
	for tick in range(1, 91):
		var commands: Array[GS2DCommand] = []
		for index in range(scripted.size()):
			commands.append(null if rng.randf() < 0.02 else _random_command(rng))
		native_motor.simulate_all(listed, commands, STEP, tick)
		for index in range(scripted.size()):
			script_motor.simulate(scripted[index], commands[index], STEP, tick)
			native_motor.simulate(single[index], commands[index], STEP, tick)
			if not _same_state(scripted[index], single[index]):
				return "simulate, tick %d: %s against %s" % [tick, scripted[index].describe(), single[index].describe()]
			if not _same_state(scripted[index], listed[index]):
				return "simulate_all, tick %d: %s against %s" % [tick, scripted[index].describe(), listed[index].describe()]
	return ""


func _test_motor_native() -> void:
	_section("motor: native and overridden")

	var rng := RandomNumberGenerator.new()
	rng.seed = 2207
	for mode: int in [GS2DTunables.Mode.TOPDOWN, GS2DTunables.Mode.THRUST, GS2DTunables.Mode.BLOB]:
		var differ := ""
		for round_index in range(24):
			var body: GS2DBody = null if round_index % 4 == 0 else _pillars()
			differ = _race(rng, mode, body)
			if differ != "":
				break
		_check(differ == "", "mode %d lands on the script's bits" % mode, differ)
		var moved := _library_moved(rng, mode)
		_check(_waived(GS2DMotor.NATIVE_CLASS) or moved == 12, "and gs-sim moved every body of it", "%d of 12" % moved)

	var fast := GS2DTunables.topdown()
	var plain := _travel(_native_motor(fast, null), _move_command(Vector2.RIGHT))
	var slow := SlowMotor.new()
	slow.tunables = fast
	_check(
		is_equal_approx(_travel(slow, _move_command(Vector2.RIGHT)), plain * 0.5),
		"an overridden _speed_limit still decides the speed"
	)
	_check(
		_travel(_native_motor(fast, StickyWalls.new()), _move_command(Vector2.RIGHT)) == fast.max_speed
		and _moved(_native_motor(fast, StickyWalls.new())) == Vector2.ZERO,
		"an overridden move still decides where a body lands"
	)
	var heavy := GS2DTunables.topdown()
	heavy.mass_rules = GS2DMassRules.new()
	var light_speed := _travel(_native_motor(heavy, null), _move_command(Vector2.RIGHT))
	var swapped := _native_motor(heavy, null)
	_travel(swapped, _move_command(Vector2.RIGHT))
	heavy.mass_rules = HeavyRules.new()
	_check(
		is_equal_approx(_travel(swapped, _move_command(Vector2.RIGHT)), light_speed * 0.5),
		"mass rules swapped for a subclass are asked from the next tick"
	)
	var eager := EagerCommand.new()
	eager.move = Vector2.RIGHT
	_check(
		is_equal_approx(_travel(_native_motor(fast, null), eager), plain * fast.boost_multiplier),
		"an overridden is_pressed still decides what is held"
	)
	_done()


## The speed a body at rest has reached after two seconds.
func _travel(motor: GS2DMotor, command: GS2DCommand) -> float:
	var state := GS2DState.new()
	for tick in range(120):
		motor.simulate(state, command, STEP, tick)
	return state.velocity.length()


func _moved(motor: GS2DMotor) -> Vector2:
	var state := GS2DState.new()
	motor.simulate(state, _move_command(Vector2.RIGHT), STEP)
	return state.position
