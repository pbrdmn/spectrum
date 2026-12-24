class_name Splat
## Persistent impact-paint system (v0.11 overhaul).
##
## A hit sprays paint inside a wide (~170°) cone from a point ~1–3 cm off
## the surface. Rays sample the surrounding geometry, so a shot landing on
## a corner or vertex wraps onto adjacent faces. Each impact creates a
## cluster of irregular paint dabs; repeated hits in the same spot grow
## and merge that cluster. Clusters are baked into per-cell ArrayMeshes
## (one shared shader) and persist until the scene/match is torn down.

const MAX_CLUSTERS := 1400
const MAX_RADIUS := 2.8
const MERGE_CELL := 0.8
const CHUNK_SIZE := Vector3(9.0, 6.0, 9.0)
const SURFACE_OFFSET := 0.014
const DAB_SEGMENTS := 9
const CONE_HALF_ANGLE_DEG := 85.0

static var _shader_mat: ShaderMaterial = null

static func _material() -> ShaderMaterial:
	if _shader_mat != null:
		return _shader_mat
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = sin(dot(world_pos, vec3(37.1, 19.7, 23.3))) * 0.5 + 0.5;
	float grain = sin(dot(world_pos, vec3(11.3, 43.7, 17.9))) * 0.5 + 0.5;
	vec3 c = COLOR.rgb * (0.92 + 0.10 * n);
	ALBEDO = c;
	ROUGHNESS = mix(0.24, 0.46, grain);
	SPECULAR = 0.55;
	EMISSION = COLOR.rgb * 0.15;
}
"""
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = sh
	return _shader_mat

static func manager_for(parent: Node) -> SplatField:
	if parent == null:
		return null
	var existing := parent.get_node_or_null("Splats")
	if existing is SplatField:
		return existing as SplatField
	if existing != null:
		return null
	var field := SplatField.new()
	field.name = "Splats"
	parent.add_child(field)
	return field

## Backwards-compatible entry point. `body` is intentionally unused by the
## new projection system: rays decide which actual faces/surfaces take paint.
static func spawn(parent: Node, pos: Vector3, normal: Vector3, color: Color,
		size := 0.7, travel_dir := Vector3.ZERO, _body: Node = null) -> void:
	var field := manager_for(parent)
	if field == null:
		return
	field.add_impact(pos, normal, color, size, travel_dir)

## One-shot paint droplet burst layered over the persistent decal.
static func spawn_burst(parent: Node, pos: Vector3, normal: Vector3,
		color: Color) -> void:
	if parent == null:
		return
	var p := CPUParticles3D.new()
	p.name = "SplatBurst"
	p.emitting = false
	p.one_shot = true
	p.amount = 14
	p.lifetime = 0.36
	p.explosiveness = 0.95
	p.randomness = 0.45
	var n := normal.normalized()
	p.direction = n if n.length_squared() > 0.01 else Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 1.3
	p.initial_velocity_max = 4.2
	p.gravity = Vector3(0, -8.5, 0)
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.15
	p.damping_min = 1.0
	p.damping_max = 2.5
	var mesh := SphereMesh.new()
	mesh.radius = 0.035
	mesh.height = 0.07
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.7
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos + n * 0.03
	p.emitting = true
	var timer := p.get_tree().create_timer(0.8)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free())

## Radial hit-impact droplet burst around a repainted player (ADR-0018).
## Unlike the directional wall burst, this sprays in all directions so the
## recolour reads clearly from any camera angle.
static func spawn_hit_burst(parent: Node, pos: Vector3, color: Color) -> void:
	if parent == null:
		return
	var p := CPUParticles3D.new()
	p.name = "PaintHitBurst"
	p.add_to_group("paint_hit_bursts")
	p.emitting = false
	p.one_shot = true
	p.amount = 34
	p.lifetime = 0.56
	p.explosiveness = 0.92
	p.randomness = 0.55
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 2.4
	p.initial_velocity_max = 5.8
	p.gravity = Vector3(0, -7.8, 0)
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.45
	p.damping_min = 1.4
	p.damping_max = 3.0
	var mesh := SphereMesh.new()
	mesh.radius = 0.048
	mesh.height = 0.096
	mesh.radial_segments = 8
	mesh.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	var timer := p.get_tree().create_timer(0.95)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free())

static func clear(parent: Node) -> void:
	if parent == null:
		return
	var existing := parent.get_node_or_null("Splats")
	if existing is SplatField:
		(existing as SplatField).clear_all()

class SplatField:
	extends Node3D

	var clusters: Dictionary = {}      # cluster id -> Dictionary
	var _cluster_grid: Dictionary = {} # Vector3i -> Array[int]
	var chunks: Dictionary = {}        # Vector3i -> {mi, mesh, cluster_dabs}
	var _next_id := 1

	func _init() -> void:
		# Paint never casts shadows.
		set_process(false)

	func _chunk_key(p: Vector3) -> Vector3i:
		return Vector3i(floori(p.x / CHUNK_SIZE.x),
			floori(p.y / CHUNK_SIZE.y), floori(p.z / CHUNK_SIZE.z))

	func _grid_key(p: Vector3) -> Vector3i:
		return Vector3i(floori(p.x / MERGE_CELL),
			floori(p.y / MERGE_CELL), floori(p.z / MERGE_CELL))

	func add_impact(pos: Vector3, normal: Vector3, color: Color,
			size := 0.7, travel := Vector3.ZERO) -> int:
		var n := normal.normalized()
		if n.length_squared() < 0.001:
			n = Vector3.UP
		var best := -1
		var best_d := 1e9
		var gkey := _grid_key(pos)
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var k := gkey + Vector3i(dx, dy, dz)
					if not _cluster_grid.has(k):
						continue
					for cid in _cluster_grid[k]:
						if not clusters.has(cid):
							continue
						var c: Dictionary = clusters[cid]
						if not (c.color as Color).is_equal_approx(color):
							continue
						if (c.normal as Vector3).dot(n) < 0.45:
							continue
						var d: float = (c.pos as Vector3).distance_to(pos)
						var limit: float = maxf(0.55, float(c.radius) * 0.85)
						if d <= limit and d < best_d:
							best_d = d
							best = int(cid)
		if best >= 0:
			var c2: Dictionary = clusters[best]
			c2.radius = minf(MAX_RADIUS,
				maxf(float(c2.radius) * 1.17, float(c2.radius) + 0.07))
			c2.hits = int(c2.hits) + 1
			if travel.length_squared() > 0.01:
				c2.travel = (c2.travel as Vector3) * 0.65 + travel * 0.35
			_rebuild_cluster(best)
			return best
		if clusters.size() >= MAX_CLUSTERS:
			# Extremely busy match: merge into the nearest same-colour cluster
			# if one is nearby, otherwise skip (persistence over churn).
			return -1
		var id := _next_id
		_next_id += 1
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([pos, n, color.to_rgba32(), id])
		var radius: float = maxf(0.18, size * 0.56)
		var cluster := {
			"id": id, "pos": pos, "normal": n, "travel": travel.normalized() \
				if travel.length_squared() > 0.001 else Vector3.ZERO,
			"color": color, "radius": radius, "seed": rng.seed,
			"hits": 1,
		}
		clusters[id] = cluster
		var k2 := _grid_key(pos)
		if not _cluster_grid.has(k2):
			_cluster_grid[k2] = []
		_cluster_grid[k2].append(id)
		_rebuild_cluster(id)
		return id

	func _collect_dabs(cluster: Dictionary) -> Dictionary:
		# Deterministic for a given cluster seed/radius/hit count.
		var rng := RandomNumberGenerator.new()
		rng.seed = int(cluster.seed)
		var pos: Vector3 = cluster.pos
		var n: Vector3 = cluster.normal
		var travel: Vector3 = cluster.travel
		var radius: float = cluster.radius
		var color: Color = cluster.color
		var out: Dictionary = {}
		var space: PhysicsDirectSpaceState3D = null
		if is_inside_tree():
			space = get_world_3d().direct_space_state

		var x := Vector3.ZERO
		if travel.length_squared() > 0.01:
			var t := travel.normalized()
			x = t - n * t.dot(n)
		if x.length_squared() < 0.0001:
			x = n.cross(Vector3.UP)
			if x.length_squared() < 0.0001:
				x = n.cross(Vector3.RIGHT)
		x = x.normalized()
		var y := n.cross(x).normalized()
		# Impact-angle ellipse: grazing shots stretch along travel.
		var grazing := 1.0
		if travel.length_squared() > 0.01:
			grazing = clampf(1.0 / maxf(absf(travel.normalized().dot(-n)), 0.4),
				1.0, 2.1)
		var origin := pos + n * 0.03

		var add_dab := func(p: Vector3, hn: Vector3, hx: Vector3, hy: Vector3,
				h: Vector2, c: Color, seg: int = DAB_SEGMENTS) -> void:
			var key := _chunk_key(p)
			if not out.has(key):
				out[key] = []
			(out[key] as Array).append({
				"pos": p, "normal": hn, "x": hx, "y": hy, "half": h,
				"color": c, "seg": seg,
			})

		var project := func(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
			if space == null:
				return {}
			var q := PhysicsRayQueryParameters3D.create(from,
				from + dir * dist, 1)
			return space.intersect_ray(q)

		# 1. Core blob: one strong central dab plus a handful of large,
		#    tightly overlapping lobes. This is the body of the splat — a
		#    concentrated lump of paint, not a scatter of speckles.
		var tx0 := x
		var ty0 := y
		# Only anchor the central blob on a real surface (world hits always
		# do; air confirmation splats fall through to the floor probe below).
		var center_hit: Dictionary = project.call(pos + n * 0.16, -n, 0.55)
		if not center_hit.is_empty() \
				and (center_hit.normal as Vector3).dot(n) > 0.15:
			var cpn: Vector3 = (center_hit.normal as Vector3).normalized()
			var cpx: Vector3 = (cpn.cross(Vector3.UP) if absf(cpn.y) < 0.95 \
				else cpn.cross(Vector3.RIGHT)).normalized()
			var cpy: Vector3 = cpn.cross(cpx).normalized()
			add_dab.call((center_hit.position as Vector3)
				+ cpn * SURFACE_OFFSET, cpn, cpx, cpy,
				Vector2(radius * 0.64 * grazing, radius * 0.64), color,
				rng.randi_range(10, 12))
		elif space == null:
			add_dab.call(pos + n * SURFACE_OFFSET, n, tx0, ty0,
				Vector2(radius * 0.64 * grazing, radius * 0.64), color,
				rng.randi_range(10, 12))
		var core_count := 4 + int(radius * 5.0)
		for i in core_count:
			var ang := rng.randf() * TAU
			var rr := radius * rng.randf_range(0.10, 0.50)
			var off := x * (cos(ang) * rr * grazing) + y * (sin(ang) * rr)
			var probe_from := pos + n * 0.16 + off
			var hit: Dictionary = project.call(probe_from, -n, 0.55)
			var p: Vector3
			var hn: Vector3
			if not hit.is_empty() and (hit.normal as Vector3).dot(n) > 0.15:
				p = (hit.position as Vector3) + (hit.normal as Vector3) * SURFACE_OFFSET
				hn = hit.normal as Vector3
			else:
				var rdir := (off + n * 0.02)
				if rdir.length_squared() < 0.0001:
					continue
				rdir = rdir.normalized()
				var rhit: Dictionary = project.call(origin, rdir,
					radius * 2.0 + 0.35)
				if rhit.is_empty():
					continue
				p = (rhit.position as Vector3) + (rhit.normal as Vector3) * SURFACE_OFFSET
				hn = rhit.normal as Vector3
			var hsize := radius * rng.randf_range(0.36, 0.56)
			var dab_col := color
			if rng.randf() < 0.35:
				dab_col = color.darkened(rng.randf_range(0.02, 0.08))
			var tx := (hn.cross(Vector3.UP) if absf(hn.y) < 0.95 \
				else hn.cross(Vector3.RIGHT)).normalized()
			var ty := hn.cross(tx).normalized()
			add_dab.call(p, hn, tx, ty,
				Vector2(hsize * grazing, hsize * rng.randf_range(0.85, 1.05)),
				dab_col, rng.randi_range(9, 12))

		# 2. Corner wrap: cast into the wide cone, but only accept hits on a
		#    different surface plane. Coplanar hits are the same face the core
		#    blob already covers; keeping them would scatter dots around it.
		var cone_rays := 10 + int(radius * 6.0)
		var half_ang := deg_to_rad(CONE_HALF_ANGLE_DEG)
		for i in cone_rays:
			var az := rng.randf() * TAU
			if travel.length_squared() > 0.01 and rng.randf() < 0.45:
				az = rng.randf_range(-1.1, 1.1)
			var polar := sqrt(rng.randf()) * half_ang
			var tdir := (x * cos(az) + y * sin(az))
			var dir := (tdir * sin(polar) + n * cos(polar)).normalized()
			var hit2: Dictionary = project.call(origin, dir, radius * 1.6 + 0.3)
			if hit2.is_empty():
				continue
			var hp: Vector3 = hit2.position
			var dist: float = hp.distance_to(origin)
			if dist < 0.025 or dist > radius * 1.5:
				continue
			var hn2: Vector3 = (hit2.normal as Vector3).normalized()
			if hn2.dot(n) > 0.72 or hn2.dot(n) < -0.35:
				continue
			var h2 := radius * rng.randf_range(0.10, 0.18) \
				* (1.0 - 0.30 * dist / (radius * 1.6))
			var tx2 := (hn2.cross(Vector3.UP) if absf(hn2.y) < 0.95 \
				else hn2.cross(Vector3.RIGHT)).normalized()
			var ty2 := hn2.cross(tx2).normalized()
			add_dab.call(hp + hn2 * SURFACE_OFFSET, hn2, tx2, ty2,
				Vector2(h2, h2), color.darkened(rng.randf_range(0.0, 0.08)),
				rng.randi_range(8, 10))

		# 3. A couple of small directional edge lobes rather than a spray.
		var streaks := 1 + int(radius * 1.2)
		for i in streaks:
			var lateral := rng.randf_range(-0.32, 0.32) * radius
			var t := rng.randf_range(0.55, 1.0) * radius
			var off2 := x * t + y * lateral
			var hit3: Dictionary = project.call(pos + n * 0.14 + off2, -n, 0.55)
			if hit3.is_empty():
				continue
			var hn3: Vector3 = (hit3.normal as Vector3).normalized()
			if hn3.dot(n) < 0.1:
				continue
			var hp3: Vector3 = (hit3.position as Vector3) + hn3 * SURFACE_OFFSET
			var tx3 := (hn3.cross(Vector3.UP) if absf(hn3.y) < 0.95 \
				else hn3.cross(Vector3.RIGHT)).normalized()
			var ty3 := hn3.cross(tx3).normalized()
			var along: float = radius * rng.randf_range(0.12, 0.20)
			var across: float = radius * rng.randf_range(0.06, 0.11)
			add_dab.call(hp3, hn3, tx3, ty3, Vector2(along, across), color,
				rng.randi_range(8, 10))

		# 4. Gravity: a couple of drips down vertical surfaces, and a tight
		#    puddle rim on floors.
		if absf(n.y) < 0.5:
			var down := Vector3.DOWN - n * n.dot(Vector3.DOWN)
			if down.length_squared() > 0.001:
				down = down.normalized()
				var drips := 1 + int(radius * 1.6)
				for i in drips:
					var lateral2 := rng.randf_range(-0.32, 0.32) * radius
					var start_t := rng.randf_range(0.15, 0.45) * radius
					var length := radius * rng.randf_range(0.45, 0.85)
					var steps := 3 + int(length / 0.18)
					var side_t := (n.cross(down)).normalized()
					for s in steps:
						var t2 := start_t + length * float(s) / float(steps)
						var p2 := pos + down * t2 + side_t * lateral2
						var hit4: Dictionary = project.call(p2 + n * 0.12, -n, 0.45)
						if hit4.is_empty():
							continue
						var hn4: Vector3 = (hit4.normal as Vector3).normalized()
						if hn4.dot(n) < 0.2:
							continue
						var hp4: Vector3 = (hit4.position as Vector3) \
							+ hn4 * SURFACE_OFFSET
						var tx4 := down
						var ty4 := hn4.cross(down).normalized()
						var w := radius * rng.randf_range(0.045, 0.085) \
							* (1.0 - 0.45 * float(s) / float(steps))
						var hgt := maxf(0.025, length / float(steps) * 0.9)
						add_dab.call(hp4, hn4, tx4, ty4,
							Vector2(w * 1.5, hgt), color, 9)
		elif n.y > 0.6:
			# Tight puddle lobes hugging the core blob.
			for i in 2 + int(radius * 2.0):
				var ang2 := rng.randf() * TAU
				var rr2 := radius * rng.randf_range(0.35, 0.78)
				var off3 := Vector3(cos(ang2), 0, sin(ang2)) * rr2
				var hit5: Dictionary = project.call(pos + Vector3(0, 0.2, 0) + off3,
					Vector3.DOWN, 0.5)
				if hit5.is_empty():
					continue
				var hn5: Vector3 = (hit5.normal as Vector3).normalized()
				if hn5.dot(n) < 0.75:
					continue
				var hp5: Vector3 = (hit5.position as Vector3) \
					+ hn5 * SURFACE_OFFSET
				var hs := radius * rng.randf_range(0.16, 0.26)
				add_dab.call(hp5, hn5, Vector3.RIGHT, Vector3.FORWARD,
					Vector2(hs * rng.randf_range(0.85, 1.15),
						hs * rng.randf_range(0.85, 1.15)),
					color.darkened(rng.randf_range(0.0, 0.06)),
					rng.randi_range(9, 11))

		# Ensure an air-hit (e.g. player confirmation with no nearby geometry)
		# still lands on something: probe downward for the floor.
		if out.is_empty() and space != null:
			var hit6: Dictionary = project.call(pos + Vector3(0, 0.2, 0), Vector3.DOWN, 5.0)
			if not hit6.is_empty():
				var hn6: Vector3 = (hit6.normal as Vector3).normalized()
				var hp6: Vector3 = (hit6.position as Vector3) \
					+ hn6 * SURFACE_OFFSET
				add_dab.call(hp6, hn6, Vector3.RIGHT, Vector3.FORWARD,
					Vector2(radius * 0.6, radius * 0.6), color, 10)
		return out

	func _rebuild_cluster(cid: int) -> void:
		var cluster: Dictionary = clusters[cid]
		var dabs_by_chunk: Dictionary = _collect_dabs(cluster)
		var affected: Dictionary = {}
		for ck in dabs_by_chunk.keys():
			affected[ck] = true
		for ck in chunks.keys():
			if (chunks[ck].cluster_dabs as Dictionary).has(cid):
				affected[ck] = true
		# Remove old dabs for this cluster from chunks it no longer touches.
		for ck in affected.keys():
			var entry: Dictionary
			if not chunks.has(ck):
				if not dabs_by_chunk.has(ck):
					continue
				var mi := MeshInstance3D.new()
				mi.name = "SplatChunk"
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
				entry = {"mi": mi, "cluster_dabs": {}, "mesh": null}
				chunks[ck] = entry
			else:
				entry = chunks[ck]
			if dabs_by_chunk.has(ck):
				entry.cluster_dabs[cid] = dabs_by_chunk[ck]
			else:
				(entry.cluster_dabs as Dictionary).erase(cid)
		_rebuild_mesh_for_chunks(affected.keys())

	func _rebuild_mesh_for_chunks(keys: Array) -> void:
		for ck in keys:
			if not chunks.has(ck):
				continue
			var entry: Dictionary = chunks[ck]
			var cd: Dictionary = entry.cluster_dabs
			if cd.is_empty():
				(entry.mi as MeshInstance3D).queue_free()
				chunks.erase(ck)
				continue
			_build_chunk_mesh(entry)

	func _build_chunk_mesh(entry: Dictionary) -> void:
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var cols := PackedColorArray()
		var indices := PackedInt32Array()
		var cd: Dictionary = entry.cluster_dabs
		for cid in cd.keys():
			var dabs: Array = cd[cid]
			for dab in dabs:
				var p: Vector3 = dab.pos
				var n: Vector3 = dab.normal
				var tx: Vector3 = dab.x
				var ty: Vector3 = dab.y
				var half: Vector2 = dab.half
				var col: Color = dab.color
				var seg: int = int(dab.seg)
				var base := verts.size()
				verts.append(p)
				norms.append(n)
				cols.append(col)
				# Deterministic irregular radial profile per dab.
				var sd := int(p.x * 1371.0 + p.y * 719.0 + p.z * 541.0) \
					+ base * 13
				for s in seg:
					var a := TAU * float(s) / float(seg)
					var wobble := 1.0 + 0.22 * sin(a * 3.0 + float(sd) * 0.17) \
						+ 0.12 * sin(a * 5.0 + float(sd) * 0.31)
					var off := tx * (cos(a) * half.x * wobble) \
						+ ty * (sin(a) * half.y * wobble)
					verts.append(p + off)
					norms.append(n)
					cols.append(col)
				for s in seg:
					var i0 := base + 1 + s
					var i1 := base + 1 + ((s + 1) % seg)
					indices.append(base)
					indices.append(i0)
					indices.append(i1)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mesh.get_surface_count() > 0:
			mesh.surface_set_material(0, Splat._material())
		(entry.mi as MeshInstance3D).mesh = mesh
		entry.mesh = mesh

	# ---------------------------------------------------------- test API ----
	func cluster_count() -> int:
		return clusters.size()

	func chunk_count() -> int:
		return chunks.size()

	func dab_count() -> int:
		var total := 0
		for ck in chunks.keys():
			var cd: Dictionary = chunks[ck].cluster_dabs
			for cid in cd.keys():
				total += (cd[cid] as Array).size()
		return total

	func get_clusters() -> Array:
		var out := []
		for cid in clusters.keys():
			var c: Dictionary = clusters[cid]
			out.append({
				"id": int(cid), "pos": c.pos, "normal": c.normal,
				"radius": c.radius, "color": c.color, "hits": c.hits,
				"travel": c.travel,
			})
		return out

	func clear_all() -> void:
		for ck in chunks.keys():
			var mi: MeshInstance3D = chunks[ck].mi
			if is_instance_valid(mi):
				mi.queue_free()
		chunks.clear()
		clusters.clear()
		_cluster_grid.clear()
		_next_id = 1
