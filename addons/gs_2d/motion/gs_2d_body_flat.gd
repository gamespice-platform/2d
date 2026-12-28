class_name GS2DBodyFlat
extends GS2DBody

## An arena rectangle and a list of solid circles. Analytic, and exact.
##
## **This is the production backend for a bounded-arena game**, not a test stub. An
## cell-eating world is a rectangle with nothing in it; a twin-stick arena is a rectangle
## with some pillars. Both are cheaper and more predictable here than in the physics
## server, and both give the same answer on every machine — which is what makes the
## movement predictable at all.

static var _sim: Object = ClassDB.instantiate(&"GSSimMotor2D")

## The playable rectangle. Zero size means unbounded.
var bounds: Rect2 = Rect2()

## Solid circles: `Vector3(x, y, radius)`.
##
## Packed into a `Vector3` rather than held as objects because this list is walked per
## entity per tick, and an array of `RefCounted`s is a pointer chase per element.
var obstacles: Array[Vector3] = []

## Bounce off the arena edge rather than sliding along it.
var bounce: bool = false

## Fraction of speed kept in a bounce. Only read when [member bounce] is on.
var restitution: float = 0.5


static func in_bounds(rect: Rect2) -> GS2DBodyFlat:
	# Not this class's own name. A script that names itself in an expression, loaded after
	# its base, cuts Godot 4.7.2's exit teardown short and leaks every script loaded before
	# it. See docs/gdscript-hazards.md, "A script that names itself".
	var body := new()
	body.bounds = rect
	return body


static func centred(size: Vector2) -> GS2DBodyFlat:
	return in_bounds(Rect2(-size * 0.5, size))


func add_obstacle(centre: Vector2, radius: float) -> GS2DBodyFlat:
	obstacles.append(Vector3(centre.x, centre.y, radius))
	return self


func clear_obstacles() -> void:
	obstacles.clear()


func move(from: Vector2, motion: Vector2, radius: float) -> Hit:
	var hit := Hit.new()
	_sim.flat_move(self, hit, from, motion, radius)  # perf-lint: allow dynamic_call a native class reached by name
	return hit


func overlaps(at: Vector2, radius: float) -> bool:
	if bounds.size != Vector2.ZERO:
		if (
			at.x - radius < bounds.position.x
			or at.y - radius < bounds.position.y
			or at.x + radius > bounds.end.x
			or at.y + radius > bounds.end.y
		):
			return true

	for obstacle in obstacles:
		if at.distance_to(Vector2(obstacle.x, obstacle.y)) < obstacle.z + radius:
			return true

	return false


## Reflects a velocity off whatever [method move] reported hitting.
##
## Separate from [method move] because the motor decides what a wall does to a
## velocity, and a body that also changed the velocity would be two owners of it.
func reflect(velocity: Vector2, hit: Hit) -> Vector2:
	if not hit.blocked or hit.normal == Vector2.ZERO:
		return velocity

	if bounce:
		return velocity.bounce(hit.normal) * restitution

	# Slide: remove the component into the surface, keep the rest. A wall that stopped
	# an entity dead makes moving along it impossible, which in a bounded arena means
	# the edges are traps.
	return velocity.slide(hit.normal)


## Through every obstacle, and still inside [member bounds].
func move_through(from: Vector2, motion: Vector2, radius: float) -> Vector2:
	return _sim.flat_through(self, from, motion, radius)  # perf-lint: allow dynamic_call a native class reached by name


func describe() -> Dictionary:
	var out := super.describe()
	out["bounds"] = bounds
	out["obstacles"] = obstacles.size()
	out["bounce"] = bounce
	return out
