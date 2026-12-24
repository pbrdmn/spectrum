class_name Paintball
extends RigidBody3D
## A paintball projectile (ADR-0003: hits are resolved authoritatively —
## offline/listen mode runs the authority locally).
##
## Physics design: the ball physically collides with the WORLD only (it
## bounces/splats on geometry). Player detection happens through a child
## Area3D — a RigidBody hitting a CharacterBody would otherwise impart its
## momentum and launch players across the arena.
##
## On player overlap: if the hit is valid (different color), the match
## rules resolve it (paint + score + streak); otherwise the ball splats.

const LIFETIME_SECONDS := 6.0
const RADIUS := 0.12
const HIT_AREA_RADIUS := 0.16
const SHIELD_RADIUS := 0.9

## Physics layer conventions: 1 = world, 2 = players, 3 = paintballs.
const LAYER_PAINTBALL := 4   # bit value of layer 3
const MASK_WORLD := 1        # physical collisions: world only
const MASK_PLAYERS := 2      # area detection: players only

var paint_color: Color = Color.WHITE
var owner_state: PlayerState = null
var rules: MatchRules = null

## Online cosmetic ball: report prop contacts so the server can fan the
## authoritative tint out (ADR-0014). Set by the thrower, never by tests.
var reports_to_server := false

var _lifetime := LIFETIME_SECONDS
var _dead := false

## Impact velocity snapshot. body_entered is dispatched AFTER the physics
## step, so by signal time the velocity is already post-collision (normal
## component zeroed; resting balls ~zero). _physics_process runs BEFORE the
## step that produces the contact, so snapshotting there preserves the
## incoming velocity the splat needs.
var _impact_vel := Vector3.ZERO

## Per-ball ricochet memory: after bouncing off a shielded player, ignore
## further overlaps with that player briefly — at projectile speeds the area
## detection lags a step and the ball re-enters the zone within frames,
## which would ping-pong the velocity direction every overlap.
const RICOCHET_COOLDOWN := 0.3
var _ricochet_cooldown := 0.0
var _ricochet_target: Node = null

## A freshly fired ball starts at the muzzle, which can be inside the
## shooter's own capsule when aiming steeply up/down. Ignore our own body
## for a short grace period so the shot leaves before self-contact counts.
## Online cosmetic balls carry no owner_state, so the thrower sets
## ignore_state explicitly.
const SELF_GRACE_SECONDS := 0.15
var ignore_state: PlayerState = null
var _self_grace := SELF_GRACE_SECONDS

## Server-authored balls need physics + hit detection only; no meshes,
## trails, splats, particles or sounds (they were wasting CPU on headless).
var authoritative_only := false

## Reusable overlap probe (avoids allocating shape/query every physics tick).
var _probe_shape: SphereShape3D
var _probe_query: PhysicsShapeQueryParameters3D

static var _mat_cache := {}

func _ready() -> void:
	collision_layer = LAYER_PAINTBALL
	collision_mask = MASK_WORLD
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_world_contact)
	continuous_cd = true  # fast small sphere: avoid tunneling
	# Ballistic flight: the launch goes straight at the crosshair point and
	# gravity drops the ball below the reticle with distance. The reticle's
	# rungs mark the drop so players can compensate (bots compensate in
	# their aim); a zero-gravity straight line made shots too precise.
	gravity_scale = 1.0
	add_to_group("paintballs")

	_build_collision()
	if not authoritative_only:
		_build_visuals()
		_build_trail()
	_build_hit_area()
	_probe_shape = SphereShape3D.new()
	_probe_shape.radius = HIT_AREA_RADIUS + 0.15
	_probe_query = PhysicsShapeQueryParameters3D.new()
	_probe_query.shape = _probe_shape
	_probe_query.collision_mask = MASK_PLAYERS
	_probe_query.collide_with_bodies = true
	_probe_query.collide_with_areas = false

func _shared_mat(color: Color) -> StandardMaterial3D:
	if _mat_cache.has(color):
		return _mat_cache[color]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.55
	_mat_cache[color] = mat
	return mat

func _build_visuals() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var sphere := SphereMesh.new()
	sphere.radius = RADIUS
	sphere.height = RADIUS * 2.0
	mesh.mesh = sphere
	var mat := _shared_mat(paint_color)
	mesh.material_override = mat
	add_child(mesh)

func _build_collision() -> void:
	var col := CollisionShape3D.new()
	col.name = "Collision"
	var shape := SphereShape3D.new()
	shape.radius = RADIUS
	col.shape = shape
	add_child(col)

func _build_trail() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var trail := CPUParticles3D.new()
	trail.name = "Trail"
	trail.amount = 16
	trail.lifetime = 0.20
	trail.local_coords = false
	trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 0.03
	trail.direction = Vector3.ZERO
	trail.spread = 0.0
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.0
	trail.gravity = Vector3(0, 0, 0)
	trail.scale_amount_min = 0.35
	trail.scale_amount_max = 0.85
	var drop := SphereMesh.new()
	drop.radius = 0.05
	drop.height = 0.10
	drop.radial_segments = 5
	drop.rings = 2
	drop.material = _shared_mat(paint_color)
	trail.mesh = drop
	add_child(trail)
	trail.emitting = true

func _build_hit_area() -> void:
	var area := Area3D.new()
	area.name = "HitArea"
	area.collision_layer = 0
	area.collision_mask = MASK_PLAYERS
	area.monitoring = true
	var col := CollisionShape3D.new()
	col.name = "Shape"
	var shape := SphereShape3D.new()
	shape.radius = HIT_AREA_RADIUS
	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_player_overlapped)
	add_child(area)

func launch(direction: Vector3, force: float, up_force: float) -> void:
	linear_velocity = direction.normalized() * force + Vector3.UP * up_force
	angular_velocity = Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))

func _physics_process(delta: float) -> void:
	if _dead:
		return
	if _ricochet_cooldown > 0.0:
		_ricochet_cooldown -= delta
	if _self_grace > 0.0:
		_self_grace -= delta
	_probe_players()
	# Snapshot every flight step; the _dead guard (set in the contact signal,
	# flushed after the step) freezes it at the incoming velocity.
	_impact_vel = linear_velocity
	_lifetime -= delta
	if _lifetime <= 0.0:
		_die()

## World contact (walls/floor/crates): splat the surface, then die.
## Paintable props (v0.9.0) ALSO take the hit's colour immediately for
## snappy local feedback; online, the server echo owns final truth.
func _on_world_contact(body: Node) -> void:
	if _dead:
		return
	_dead = true
	if body != null and body.has_method("take_paint"):
		body.take_paint(paint_color)
		if reports_to_server and body.has_method("report_prop_hit"):
			body.report_prop_hit()
	if not authoritative_only:
		_spawn_splat_at_contact()
		Sound.play_at("splat", global_position, -4.0,
			randf_range(0.85, 1.15), 7.0)
		var away := -_impact_vel.normalized() \
			if _impact_vel.length_squared() > 0.001 else Vector3.UP
		Splat.spawn_burst(get_tree().current_scene, global_position, away,
			paint_color)
	_die()

func _spawn_splat_at_contact() -> void:
	# Impact velocity (snapshot from _physics_process — body_entered is
	# deferred, so linear_velocity at signal time is post-collision).
	var travel := _impact_vel.normalized()
	if travel.length_squared() < 0.001:
		return  # no meaningful impact direction: no splat
	# A fan of rays around AND behind the impact direction. The straight
	# ray alone misses tangential grazes (a ray parallel to a surface skims
	# above it and hits nothing) and edge contacts made while travelling
	# away from the object. The nearest real surface hit gives the true
	# contact point + normal; if the fan finds no surface at all, the ball
	# passed an object's edge and gets no splat — a velocity-estimated
	# fallback used to hang tilted splats in mid-air there.
	var space := get_world_3d().direct_space_state
	var side := travel.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = travel.cross(Vector3.RIGHT)
	if side.length_squared() > 0.001:
		side = side.normalized()
	var dirs: Array[Vector3] = [travel]
	for a in [0.45, -0.45]:
		dirs.append(travel.rotated(Vector3.UP, a))
		dirs.append(travel.rotated(side, a))
		var back := -travel
		dirs.append(back.rotated(Vector3.UP, a))
		dirs.append(back.rotated(side, a))
	var best: Dictionary = {}
	var best_dist := 1e9
	for d in dirs:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			global_position, global_position + d * 0.6, 1))
		if hit.is_empty():
			continue
		var dist: float = global_position.distance_to(hit.position)
		if dist < best_dist:
			best_dist = dist
			best = hit
	if best.is_empty():
		# Contact happened but the forward-biased fan found nothing within
		# range: shallow floor grazes, ramp undersides and deck/hub "ceil-
		# ings" all sit outside its up/forward bias (author report v0.8.2:
		# walls painted, floors never were). Probe EVERY direction inside
		# the same 0.6 m budget: a genuine contact surface grounds imme-
		# diately in some direction, while a mid-air edge pass still has
		# empty space all around and stays unpainted (the original
		# guarantee against hanging splats).
		for sx in [-1, 0, 1]:
			for sy in [-1, 0, 1]:
				for sz in [-1, 0, 1]:
					var fb := Vector3(sx, sy, sz)
					if fb.length_squared() < 0.5:
						continue  # skip the zero vector
					fb = fb.normalized()
					var fhit := space.intersect_ray(
						PhysicsRayQueryParameters3D.create(
							global_position, global_position + fb * 0.6, 1))
					if fhit.is_empty():
						continue
					var fdist: float = global_position.distance_to(
						fhit.position)
					if fdist < best_dist:
						best_dist = fdist
						best = fhit
	if best.is_empty():
		return
	Splat.spawn(get_tree().current_scene, best.position, best.normal,
		paint_color, 0.7, travel, best.collider)

## Player overlap: shield check first, then resolve through the rules.
func _on_player_overlapped(body: Node) -> void:
	if _dead:
		return

	var victim: PlayerState = null
	if body is CharacterBody3D:
		victim = body.get("player_state")
	if _is_self_ignored(victim):
		return

	# Shielded players are immune: balls ricochet, keeping their color
	# (ADR-0007) — a ricocheted ball can still paint other players.
	# The per-ball cooldown prevents ping-ponging: detection lags a step
	# at projectile speeds, so the ball re-enters the zone right after
	# bouncing and would flip direction again on every overlap.
	if victim != null and body.has_method("is_shielded") and body.is_shielded():
		if body == _ricochet_target and _ricochet_cooldown > 0.0:
			return  # just bounced off this player — let the ball fly
		_ricochet(body)
		return

	_dead = true
	if victim != null:
		# ANY player contact explodes the ball — same colour or even self
		# included (author). Splat the victim's side facing the ball.
		var to_ball: Vector3 = global_position - body.global_position
		to_ball.y = 0.0
		if to_ball.length_squared() < 0.01:
			to_ball = Vector3(0, 0, 1)
		var side_normal: Vector3 = to_ball.normalized()
		var travel: Vector3 = _impact_vel.normalized()
		if not authoritative_only:
			var burst_pos: Vector3 = body.global_position + side_normal * 0.45 \
				+ Vector3(0, randf_range(0.6, 1.2), 0)
			Splat.spawn(get_tree().current_scene, burst_pos, side_normal,
				paint_color, 0.6, travel)
			Splat.spawn_burst(get_tree().current_scene, burst_pos,
				side_normal, paint_color)
			Sound.play_at("splat", burst_pos, -4.0,
				randf_range(0.9, 1.1), 7.0)
	# Rules still resolve only valid (different-colour) hits.
	if victim != null and owner_state != null and rules != null and victim != owner_state:
		var result: Dictionary = rules.resolve_hit(owner_state, victim)
		if result.valid:
			# Who shot: the server needs this to address the paint event
			# back to the right connection (bots resolve as owner -1).
			result["shooter_state"] = owner_state
			if body.has_method("on_painted"):
				body.on_painted(result)

	_die()

## Players the HitArea cannot see: client-side remote proxies are
## visual-only (collision layer 0), so monitoring never reports them and
## balls used to fly straight through players. A sphere query every tick
## catches those bodies (filtered to ones carrying a player state), so
## every player contact explodes the ball. Real players are caught here
## too; whichever detector fires first wins (_dead guards re-entry).
func _probe_players() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	_probe_query.transform = Transform3D(Basis(), global_position)
	for hit in space.intersect_shape(_probe_query, 8):
		var body: Node = hit.get("collider")
		if body != null and body.get("player_state") != null:
			if _is_self_ignored(body.get("player_state")):
				continue
			_on_player_overlapped(body)
			return

## Reflect the ball off a shielded player's shield bubble.
##
## The normal is the HORIZONTAL radial direction from the player's axis to
## the ball — using the ball's full 3D offset would tilt the normal (the
## ball arrives at chest height) and only partially reverse the approach.
func _ricochet(player_body: Node) -> void:
	_ricochet_cooldown = RICOCHET_COOLDOWN
	_ricochet_target = player_body
	var player_pos: Vector3 = player_body.global_position
	var radial := Vector3(global_position.x - player_pos.x, 0.0, global_position.z - player_pos.z)
	if radial.length_squared() < 0.0001:
		# Ball is exactly on the shield axis: reverse its horizontal motion.
		linear_velocity = Vector3(-linear_velocity.x, linear_velocity.y, -linear_velocity.z)
		return
	var normal := radial.normalized()
	# Plane-bounce reflection: v - 2(v.n)n. NOTE: Godot's Vector3.reflect()
	# mirrors against the normal's AXIS (2(v.n)n - v), NOT the plane bounce
	# (verified empirically on 4.7.2) — use the explicit formula here.
	linear_velocity = linear_velocity - normal * (2.0 * linear_velocity.dot(normal))
	# Nudge the ball outside the shield so it doesn't immediately re-overlap.
	var push := SHIELD_RADIUS + RADIUS + 0.05
	global_position = Vector3(
		player_pos.x + normal.x * push,
		global_position.y,
		player_pos.z + normal.z * push)

func _is_self_ignored(victim: PlayerState) -> bool:
	if _self_grace <= 0.0 or victim == null:
		return false
	return victim == owner_state or victim == ignore_state

func _die() -> void:
	if not is_queued_for_deletion():
		queue_free()