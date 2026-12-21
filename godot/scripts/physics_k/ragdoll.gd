class_name Ragdoll
extends RefCounted
## Cosmetic KO ragdoll — port of src/physics/Ragdoll.ts (corrected TS behavior).
##
## Captures the live world pose of a Skeleton3D into 12 capsule/sphere
## RigidBody3D parts, pins them with PinJoint3D at the captured joint
## positions (the TS PointConstraint analog), and builds stylised limb meshes
## from the same bones using the fighter style palette.
##
## KO/ragdoll contract: spawn() returns null when the skeleton is missing any
## required bone (or the array is malformed) — the caller must keep the fighter
## rig VISIBLE in that case; the rig hides ONLY when a ragdoll actually spawns
## and becomes visible again when leaving the ko state.
##
## Self-collision inside one ragdoll is disabled via collision exceptions
## (TS GroupFilterTable pair table); parts still hit the arena, debris and
## other ragdolls. Auto-removed after 6 s; fade during the last 0.9 s.
## All variation comes from the supplied Rng (xorshift128) — never randi().

const LIFETIME := 6.0
const FADE_TIME := 0.9
## Below this a part has escaped the arena shell and can never return.
const KILL_PLANE_Y := -24.0
## TS knockback-to-impulse scale (Ragdoll.applyImpulse power constant).
const POWER := 7.2
## Jolt default density; part masses are shape volume × 1000 so the TS
## impulse numbers produce the same velocity changes in Godot.
const JOLT_DENSITY := 1000.0

## Required bones in canonical order. An explicit bone_names Array must be
## parallel to this list; an empty Array auto-resolves from ROLE_CANDIDATES.
const ROLE_ORDER := [
	"hips", "spine", "chest", "neck", "head",
	"upper_arm_l", "upper_arm_r", "lower_arm_l", "lower_arm_r",
	"hand_l", "hand_r", "thigh_l", "thigh_r", "shin_l", "shin_r",
	"foot_l", "foot_r",
]

## Accepted skeleton spellings per role: the Godot rig contract names
## (`upperarm_l`), the TS camelCase names, and plain snake_case.
const ROLE_CANDIDATES := {
	"hips": ["hips"],
	"spine": ["spine"],
	"chest": ["chest"],
	"neck": ["neck"],
	"head": ["head"],
	"upper_arm_l": ["upper_arm_l", "upperarm_l", "upperArmL"],
	"upper_arm_r": ["upper_arm_r", "upperarm_r", "upperArmR"],
	"lower_arm_l": ["lower_arm_l", "lowerarm_l", "lowerArmL"],
	"lower_arm_r": ["lower_arm_r", "lowerarm_r", "lowerArmR"],
	"hand_l": ["hand_l", "handL"],
	"hand_r": ["hand_r", "handR"],
	"thigh_l": ["thigh_l", "thighL"],
	"thigh_r": ["thigh_r", "thighR"],
	"shin_l": ["shin_l", "shinL"],
	"shin_r": ["shin_r", "shinR"],
	"foot_l": ["foot_l", "footL"],
	"foot_r": ["foot_r", "footR"],
}

## Palette fallbacks (fighter schema defaults) as numeric RGB — const-safe.
const DEFAULT_COLORS := {
	"primary": Color(0.102, 0.337, 0.859),
	"secondary": Color(0.961, 0.620, 0.043),
	"accent": Color(0.984, 0.749, 0.141),
	"skin": Color(0.953, 0.788, 0.647),
	"skin_shadow": Color(0.851, 0.627, 0.420),
	"hair": Color(0.137, 0.102, 0.063),
	"hair_shadow": Color(0.086, 0.059, 0.031),
	"trim": Color(0.910, 0.886, 0.847),
	"boots": Color(0.165, 0.165, 0.208),
	"eye": Color(0.490, 0.847, 0.490),
	"aura": Color(1.0, 0.812, 0.361),
	"energy": Color(1.0, 0.812, 0.361),
}

## Spiky hair cones: [dx, dy, dz, baseLength, baseRadius] (TS buildHeadGeometry).
const HAIR_SPIKY := [
	[0.0, 0.95, -0.32, 0.28, 0.055],
	[0.46, 0.78, -0.42, 0.25, 0.05],
	[-0.46, 0.78, -0.42, 0.25, 0.05],
	[0.22, 0.62, 0.58, 0.2, 0.045],
	[-0.22, 0.62, 0.58, 0.2, 0.045],
	[0.05, 0.45, -0.92, 0.3, 0.052],
	[0.62, 0.32, -0.65, 0.29, 0.045],
	[-0.62, 0.32, -0.65, 0.29, 0.045],
	[0.0, 0.24, -1.0, 0.32, 0.045],
]

## Swept-back hair cones for non-spiky styles.
const HAIR_SWEPT := [
	[0.0, 0.62, -0.9, 0.42, 0.06],
	[0.35, 0.42, -0.95, 0.38, 0.055],
	[-0.35, 0.42, -0.95, 0.38, 0.055],
	[0.0, 0.85, -0.55, 0.34, 0.05],
	[0.55, 0.12, -0.82, 0.34, 0.05],
	[-0.55, 0.12, -0.82, 0.34, 0.05],
	[0.68, 0.55, 0.18, 0.24, 0.045],
	[-0.68, 0.55, 0.18, 0.24, 0.045],
]

## One physics + visual limb. Visuals are parented to the body so the engine
## drives the presentation with zero drift (the TS port copied transforms).
class Part:
	var role := ""
	var body: RigidBody3D = null
	var frozen := false

## Vertex-colour mesh accumulator — the TS mergeGeometries + paint() analog.
## Every primitive gets a vertical darken→lighten ramp baked per-vertex, then
## all primitives merge into one ArrayMesh per body part.
class MeshAcc:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()

	func add(prim: Mesh, xf: Transform3D, color: Color, darken: float, lighten: float) -> void:
		if prim == null or prim.get_surface_count() < 1:
			return
		var arrays := prim.surface_get_arrays(0)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			return
		var pv: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays.size() > Mesh.ARRAY_NORMAL else PackedVector3Array()
		var transformed := PackedVector3Array()
		var min_y := 1e9
		var max_y := -1e9
		for i in pv.size():
			var v := xf * pv[i]
			if v.y < min_y:
				min_y = v.y
			if v.y > max_y:
				max_y = v.y
			transformed.append(v)
		var span := maxf(1e-5, max_y - min_y)
		for i in transformed.size():
			var v := transformed[i]
			var t := clampf((v.y - min_y) / span, 0.0, 1.0)
			var shade := darken + (lighten - darken) * t
			verts.append(v)
			colors.append(Color(color.r * shade, color.g * shade, color.b * shade, 1.0))
			if pn.size() == pv.size():
				norms.append((xf.basis * pn[i]).normalized())
			else:
				norms.append(Vector3.UP)

	func commit() -> ArrayMesh:
		if verts.is_empty():
			return null
		var mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

# --- RagdollHandle contract ------------------------------------------------
var active := false
var root: Node3D = null
## Set by PhysicsWorld; called once on dispose so the world can forget us.
var on_dispose := Callable()

var part_count: int:
	get:
		return _parts.size()
var joint_count: int:
	get:
		return _joints.size()

var _style: Dictionary = {}
var _rng: Rng = null
var _impulse := Vector3.ZERO
## Bone world positions captured at spawn — exact joint anchors (TS parity).
var _bone_positions := {}
var _parts: Array[Part] = []
var _joints: Array[PinJoint3D] = []
var _by_role := {}
var _body_material: StandardMaterial3D = null
var _outline_material: StandardMaterial3D = null
var _cast_shadows := true
var _outlines_visible := true
var _layer := 4
var _mask := 7
var _gravity_scale := 1.0
var _age := 0.0
var _activated := false
var _disposed := false

## Spawn from the skeleton's current pose. Returns null (NOT a hidden rig) when
## the skeleton is missing a required bone, a segment is degenerate, or the
## style is empty — callers keep the fighter rig visible in that case.
## The world parents `root` under itself (at the scene origin), then calls
## activate() to pin joints and apply the KO impulse; standalone callers must
## call activate() once root is inside the tree.
static func spawn(
		skeleton: Skeleton3D,
		bone_names: Array,
		style: Dictionary,
		impulse: Vector3,
		rng: Rng = null,
		cast_shadows := true,
		outlines := true,
		gravity_scale := 1.0,
		layer := 4,
		mask := 7
) -> Ragdoll:
	if skeleton == null or not is_instance_valid(skeleton):
		return null
	if style.is_empty():
		return null
	var ragdoll := Ragdoll.new()
	if not ragdoll._build(skeleton, bone_names, style, impulse, rng, cast_shadows, outlines, gravity_scale, layer, mask):
		ragdoll.dispose()
		return null
	return ragdoll

func _build(
		skeleton: Skeleton3D,
		bone_names: Array,
		style: Dictionary,
		impulse: Vector3,
		rng: Rng,
		cast_shadows: bool,
		outlines: bool,
		gravity_scale: float,
		layer: int,
		mask: int
) -> bool:
	_style = style
	_impulse = impulse
	_cast_shadows = cast_shadows
	_outlines_visible = outlines
	_layer = layer
	_mask = mask
	_gravity_scale = gravity_scale
	if rng != null and is_instance_valid(rng):
		_rng = rng
	else:
		_rng = Rng.new(Rng.hash_text(str(style.get("id", "ragdoll"))))

	root = Node3D.new()
	root.name = "ragdoll-%s" % str(style.get("id", "unknown"))

	_body_material = StandardMaterial3D.new()
	_body_material.resource_name = root.name + "-body"
	_body_material.vertex_color_use_as_albedo = true
	_body_material.roughness = 0.62
	_body_material.metallic = 0.02
	_body_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var aura := _style_color("aura")
	_body_material.emission_enabled = true
	_body_material.emission = aura
	_body_material.emission_energy_multiplier = 0.05
	_outline_material = StandardMaterial3D.new()
	_outline_material.resource_name = root.name + "-outline"
	_outline_material.albedo_color = Color(0.031, 0.031, 0.063)
	_outline_material.cull_mode = BaseMaterial3D.CULL_FRONT
	_outline_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Capture bone world transforms before touching physics (TS: capture, then
	# build). A missing bone fails here → spawn returns null → rig stays visible.
	var resolved := _resolve_bones(skeleton, bone_names)
	if resolved.is_empty():
		return false
	var skeleton_xf := skeleton.get_global_transform() if skeleton.is_inside_tree() else Transform3D()
	var world_pos := {}
	var world_rot := {}
	for i in ROLE_ORDER.size():
		var role := str(ROLE_ORDER[i])
		var xf := skeleton_xf * _bone_world(skeleton, int(resolved[role]))
		world_pos[role] = xf.origin
		world_rot[role] = xf.basis.get_rotation_quaternion().normalized()
	_bone_positions = world_pos
	# Root rotation gives the limb basis its forward/right axes so belts and
	# emblems keep facing the opponent after the rig yawed (TS rig.root).
	var root_q := skeleton_xf.basis.get_rotation_quaternion().normalized()
	var forward := (root_q * Vector3(0.0, 0.0, 1.0)).normalized()
	var right := (root_q * Vector3(1.0, 0.0, 0.0)).normalized()

	var scale := _style_scale()
	var coat := _style_str("outfit", "gi") == "coat"
	var primary := _style_color("primary")
	var skin := _style_color("skin")
	var limb_color := primary if coat else skin
	var defs := [
		{"role": "pelvis", "start": "hips", "end": "spine", "radius": 0.145, "kind": 0, "color": primary},
		{"role": "spine", "start": "spine", "end": "chest", "radius": 0.152, "kind": 0, "color": primary},
		{"role": "chest", "start": "chest", "end": "neck", "radius": 0.17, "kind": 0, "color": primary},
		{"role": "head", "start": "head", "end": "", "radius": 0.165, "kind": 1, "color": skin},
		{"role": "upper_arm_l", "start": "upper_arm_l", "end": "lower_arm_l", "radius": 0.062, "kind": 2, "color": limb_color},
		{"role": "lower_arm_l", "start": "lower_arm_l", "end": "hand_l", "radius": 0.054, "kind": 2, "color": limb_color},
		{"role": "upper_arm_r", "start": "upper_arm_r", "end": "lower_arm_r", "radius": 0.062, "kind": 2, "color": limb_color},
		{"role": "lower_arm_r", "start": "lower_arm_r", "end": "hand_r", "radius": 0.054, "kind": 2, "color": limb_color},
		{"role": "thigh_l", "start": "thigh_l", "end": "shin_l", "radius": 0.08, "kind": 3, "color": primary},
		{"role": "shin_l", "start": "shin_l", "end": "foot_l", "radius": 0.063, "kind": 3, "color": limb_color},
		{"role": "thigh_r", "start": "thigh_r", "end": "shin_r", "radius": 0.08, "kind": 3, "color": primary},
		{"role": "shin_r", "start": "shin_r", "end": "foot_r", "radius": 0.063, "kind": 3, "color": limb_color},
	]

	for def in defs:
		var role := str(def["role"])
		var start: Vector3 = world_pos[str(def["start"])]
		var radius := float(def["radius"]) * scale
		var body_pos := Vector3.ZERO
		var body_q := Quaternion.IDENTITY
		var length := 0.0
		var shape: Shape3D = null

		if int(def["kind"]) == 1:
			# Head: a sphere at the head bone with the bone's own rotation.
			length = radius * 2.0
			body_pos = start
			body_q = world_rot["head"]
			var sphere := SphereShape3D.new()
			sphere.radius = radius
			shape = sphere
		else:
			var end: Vector3 = world_pos[str(def["end"])]
			var direction := end - start
			length = direction.length()
			if length < 0.02:
				return false  # degenerate segment (TS throws → null ragdoll)
			radius = minf(radius, length * 0.45)
			body_pos = (start + end) * 0.5
			if int(def["kind"]) == 0:
				# Torso bones point +Y at their child, so the live bone
				# quaternion carries the authored chest twist and lean.
				body_q = world_rot[str(def["start"])]
			else:
				body_q = _orientation_from_y(direction, forward, right)
			var capsule := CapsuleShape3D.new()
			capsule.radius = radius
			capsule.height = maxf(0.02, length - radius * 2.0) + radius * 2.0
			shape = capsule

		var body := RigidBody3D.new()
		body.name = "ragdoll-" + role
		body.position = body_pos
		body.quaternion = body_q
		body.collision_layer = _layer
		body.collision_mask = _mask
		body.mass = _shape_mass(shape)
		body.can_sleep = true
		body.linear_damp = 0.03
		body.angular_damp = 0.14
		body.gravity_scale = _gravity_scale
		body.continuous_cd = int(def["kind"]) == 1  # TS linearCast: fast heads only
		var material := PhysicsMaterial.new()
		material.friction = 0.86
		material.bounce = 0.02
		body.physics_material_override = material
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)

		var mesh := _build_part_mesh(def, length, radius)
		if mesh != null:
			var visual := MeshInstance3D.new()
			visual.name = "mesh"
			visual.mesh = mesh
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			body.add_child(visual)
			if _outlines_visible:
				# Ink outline: same mesh, slightly scaled, back faces only.
				var ink := MeshInstance3D.new()
				ink.name = "ink"
				ink.mesh = mesh
				ink.material_override = _outline_material
				ink.scale = Vector3.ONE * 1.045
				ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				body.add_child(ink)

		# Disable self-collision pairwise (TS GroupFilterTable disableCollision).
		for prior in _parts:
			prior.body.add_collision_exception_with(body)
			body.add_collision_exception_with(prior.body)

		root.add_child(body)
		var part := Part.new()
		part.role = role
		part.body = body
		_parts.append(part)
		_by_role[role] = part

	active = true
	return true

## Pins every joint at the captured bone positions and applies the KO impulse.
## Must run once `root` is inside the tree (PinJoint3D anchors and impulses
## need live bodies). Idempotent; tick() retries it automatically.
func activate() -> void:
	if _activated or _disposed:
		return
	if root == null or not is_instance_valid(root) or not root.is_inside_tree():
		return
	_activated = true
	var positions := _captured_positions()
	_pin("pelvis", "spine", "spine", positions)
	_pin("spine", "chest", "chest", positions)
	_pin("chest", "head", "neck", positions)
	_pin("chest", "upper_arm_l", "upper_arm_l", positions)
	_pin("chest", "upper_arm_r", "upper_arm_r", positions)
	_pin("upper_arm_l", "lower_arm_l", "lower_arm_l", positions)
	_pin("upper_arm_r", "lower_arm_r", "lower_arm_r", positions)
	_pin("pelvis", "thigh_l", "thigh_l", positions)
	_pin("pelvis", "thigh_r", "thigh_r", positions)
	_pin("thigh_l", "shin_l", "shin_l", positions)
	_pin("thigh_r", "shin_r", "shin_r", positions)
	_apply_impulse()

func sync() -> void:
	if _disposed:
		return
	if not _activated:
		activate()
		return
	for part in _parts:
		if part.frozen or not is_instance_valid(part.body):
			continue
		if part.body.global_position.y < KILL_PLANE_Y:
			# Fell out of the arena shell: freeze the last pose instead of
			# letting the part fall forever into the void (TS KILL_PLANE_Y).
			part.frozen = true
			part.body.freeze = true

func tick(dt: float) -> void:
	if _disposed:
		return
	if not _activated:
		activate()
	_age += clampf(dt, 0.0, 0.1)
	sync()
	if _age >= LIFETIME:
		dispose()
		return
	var fade := 1.0
	if _age > LIFETIME - FADE_TIME:
		fade = clampf((LIFETIME - _age) / FADE_TIME, 0.0, 1.0)
	_body_material.albedo_color = Color(1.0, 1.0, 1.0, fade)
	_outline_material.albedo_color = Color(0.031, 0.031, 0.063, fade)

## Removes every joint, body and mesh. Safe to call more than once.
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	active = false
	for joint in _joints:
		if is_instance_valid(joint):
			joint.free()
	_joints.clear()
	for part in _parts:
		if is_instance_valid(part.body):
			part.body.free()
	_parts.clear()
	_by_role.clear()
	if root != null and is_instance_valid(root):
		root.free()
	root = null
	_body_material = null
	_outline_material = null
	if on_dispose.is_valid():
		var callback := on_dispose
		on_dispose = Callable()
		callback.call(self)

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _captured_positions() -> Dictionary:
	# The captured bone world positions (stored during _build) are the exact
	# joint anchors — the TS PointConstraint anchored at the joint bone.
	return _bone_positions

func _pin(a: String, b: String, joint_role: String, positions: Dictionary) -> void:
	var part_a: Part = _by_role.get(a)
	var part_b: Part = _by_role.get(b)
	if part_a == null or part_b == null or not positions.has(joint_role):
		return
	var joint := PinJoint3D.new()
	joint.name = "joint-%s-%s" % [a, b]
	root.add_child(joint)
	# Root stays at the scene origin, so local == world for the anchor.
	joint.position = positions[joint_role]
	joint.node_a = part_a.body.get_path()
	joint.node_b = part_b.body.get_path()
	_joints.append(joint)

func _apply_impulse() -> void:
	if not (_is_finite_vec(_impulse)):
		return
	var rng := _rng
	var power := POWER
	var magnitude := _impulse.length()
	var chest: Part = _by_role.get("chest")
	var pelvis: Part = _by_role.get("pelvis")
	var head: Part = _by_role.get("head")

	if chest != null and is_instance_valid(chest.body):
		chest.body.apply_central_impulse(Vector3(
			_impulse.x * power * 1.15,
			(_impulse.y + 1.9) * power * 1.15,
			_impulse.z * power * 1.15))
		chest.body.apply_torque_impulse(Vector3(
			rng.range(-1.0, 1.0) * (2.0 + magnitude * 0.35),
			rng.range(-1.0, 1.0) * (1.5 + magnitude * 0.25),
			rng.range(-1.0, 1.0) * (2.0 + magnitude * 0.35)))
	if pelvis != null and is_instance_valid(pelvis.body):
		pelvis.body.apply_central_impulse(Vector3(
			_impulse.x * power * 0.55,
			(_impulse.y + 0.6) * power * 0.55,
			_impulse.z * power * 0.55))
	if head != null and is_instance_valid(head.body):
		head.body.apply_central_impulse(Vector3(
			_impulse.x * power * 0.35 + rng.range(-0.7, 0.7),
			(_impulse.y + 0.8) * power * 0.35,
			_impulse.z * power * 0.35 + rng.range(-0.7, 0.7)))
		head.body.apply_torque_impulse(Vector3(
			rng.range(-1.0, 1.0) * (1.4 + magnitude * 0.2),
			rng.range(-1.0, 1.0) * (1.4 + magnitude * 0.2),
			rng.range(-1.0, 1.0) * (1.4 + magnitude * 0.2)))

	for role in ["upper_arm_l", "lower_arm_l", "upper_arm_r", "lower_arm_r", "thigh_l", "shin_l", "thigh_r", "shin_r"]:
		var part: Part = _by_role.get(role)
		if part == null or not is_instance_valid(part.body):
			continue
		var factor := 0.15
		part.body.apply_central_impulse(Vector3(
			_impulse.x * power * factor + rng.range(-1.1, 1.1),
			(_impulse.y + 0.5) * power * factor + rng.range(0.0, 0.9),
			_impulse.z * power * factor + rng.range(-1.1, 1.1)))
		part.body.apply_torque_impulse(Vector3(
			rng.range(-1.4, 1.4),
			rng.range(-1.4, 1.4),
			rng.range(-1.4, 1.4)))

## Resolve required bones from an explicit parallel Array, or auto-resolve from
## ROLE_CANDIDATES when the Array is empty. Returns {} when a bone is missing.
static func _resolve_bones(skeleton: Skeleton3D, bone_names: Array) -> Dictionary:
	var resolved := {}
	if not bone_names.is_empty() and bone_names.size() < ROLE_ORDER.size():
		return {}  # partial mapping = missing bones → null
	for i in ROLE_ORDER.size():
		var role := str(ROLE_ORDER[i])
		var idx := -1
		if not bone_names.is_empty():
			var bone_name := str(bone_names[i])
			if bone_name.is_empty():
				return {}  # explicit hole → missing bone → null
			idx = skeleton.find_bone(bone_name)
		else:
			for candidate in ROLE_CANDIDATES[role]:
				idx = skeleton.find_bone(str(candidate))
				if idx >= 0:
					break
		if idx < 0:
			return {}
		resolved[role] = idx
	return resolved

## Bone transform in skeleton space, walked parent-by-parent from the pose
## (avoids the renamed get_bone_global_pose API family).
static func _bone_world(skeleton: Skeleton3D, bone_idx: int) -> Transform3D:
	var xf := skeleton.get_bone_pose(bone_idx)
	var parent := skeleton.get_bone_parent(bone_idx)
	if parent >= 0:
		return _bone_world(skeleton, parent) * xf
	return xf

## Right-handed basis with +Y along the bone and +Z pinned to the fighter's
## forward, so belts/emblems keep facing the opponent (TS orientationFromY).
static func _orientation_from_y(direction: Vector3, forward: Vector3, right: Vector3) -> Quaternion:
	var y := direction.normalized()
	var z := forward - y * forward.dot(y)
	if z.length_squared() < 1e-5:
		z = right - y * right.dot(y)
	if z.length_squared() < 1e-5:
		z = Vector3(0.0, 0.0, 1.0) - y * y.z
	z = z.normalized()
	var x := y.cross(z).normalized()
	z = x.cross(y).normalized()
	return Basis(x, y, z).get_rotation_quaternion().normalized()

## Jolt default-density mass from the shape volume, so TS impulse numbers
## produce the same velocity changes.
static func _shape_mass(shape: Shape3D) -> float:
	if shape is CapsuleShape3D:
		var capsule := shape as CapsuleShape3D
		var cylinder := maxf(0.0, capsule.height - capsule.radius * 2.0)
		var r2 := capsule.radius * capsule.radius
		return (PI * r2 * cylinder + (4.0 / 3.0) * PI * capsule.radius * r2) * JOLT_DENSITY
	if shape is SphereShape3D:
		var sphere := shape as SphereShape3D
		return (4.0 / 3.0) * PI * sphere.radius * sphere.radius * sphere.radius * JOLT_DENSITY
	return JOLT_DENSITY

static func _is_finite_vec(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

# ---------------------------------------------------------------------------
# Presentation geometry (TS buildPartGeometry and helpers)
# ---------------------------------------------------------------------------

func _build_part_mesh(def: Dictionary, length: float, radius: float) -> ArrayMesh:
	var acc := MeshAcc.new()
	match int(def["kind"]):
		0:
			_torso_geo(acc, str(def["role"]), length, radius)
		1:
			_head_geo(acc, radius)
		2:
			_arm_geo(acc, def, length, radius)
		3:
			_leg_geo(acc, def, length, radius)
	return acc.commit()

func _torso_geo(acc: MeshAcc, role: String, length: float, radius: float) -> void:
	var s := _style_scale()
	var primary := _style_color("primary")
	acc.add(_prim_cylinder(radius * 0.9, radius * 1.08, length), Transform3D(), primary, 0.84, 1.08)
	acc.add(_prim_sphere(radius * 0.96), _xf(Vector3(0.0, length * 0.5, 0.0)), primary, 0.86, 1.06)
	acc.add(_prim_sphere(radius * 0.9), _xf(Vector3(0.0, -length * 0.5, 0.0)), primary, 0.82, 1.02)

	if role == "pelvis":
		_add_torus(acc, radius * 1.03, radius * 0.14, _style_color("accent"), Vector3(0.0, -length * 0.22, 0.0))
		if _style_str("outfit", "gi") == "gi":
			_add_box(acc, Vector3(0.075 * s, 0.34 * s, 0.018 * s), _style_color("secondary"), Vector3(0.04 * s, -length * 0.62, -radius * 0.82), -0.14)
			_add_box(acc, Vector3(0.07 * s, 0.05 * s, 0.02 * s), _style_color("accent"), Vector3(0.04 * s, -length * 0.83, -radius * 0.82), -0.14)
		else:
			for side in [-1.0, 1.0]:
				var skirt := primary if side > 0.0 else _style_color("secondary")
				_add_box(acc, Vector3(0.115 * s, 0.54 * s, 0.022 * s), skirt, Vector3(side * 0.115 * s, -length * 0.74, -radius * 0.82), side * 0.16)
				_add_box(acc, Vector3(0.02 * s, 0.5 * s, 0.024 * s), _style_color("trim"), Vector3(side * 0.115 * s, -length * 0.74, -radius * 0.8), side * 0.16)

	if role == "chest":
		_add_torus(acc, radius * 0.66, radius * 0.115, _style_color("secondary"), Vector3(0.0, length * 0.44, 0.0))
		for side in [-1.0, 1.0]:
			# Shoulder caps bridge the chest capsule and the upper-arm bodies.
			acc.add(_prim_sphere(radius * 0.55), _xf(Vector3(side * 0.25 * s, length * 0.33, 0.0), Vector3(1.2, 0.92, 1.0)), primary, 0.86, 1.08)
		if _style_str("outfit", "gi") == "gi":
			_add_box(acc, Vector3(radius * 0.27, length * 0.7, radius * 0.075), _style_color("secondary"), Vector3(-radius * 0.48, length * 0.08, radius * 0.82), -0.3)
			_add_box(acc, Vector3(radius * 0.27, length * 0.7, radius * 0.075), _style_color("secondary"), Vector3(radius * 0.48, length * 0.08, radius * 0.82), 0.3)
			# Chest emblem: flat disc facing +Z (TS CircleGeometry).
			acc.add(_prim_cylinder(radius * 0.3, radius * 0.3, 0.004), Transform3D(Basis(Vector3(1.0, 0.0, 0.0), PI * 0.5), Vector3(0.0, length * 0.02, radius * 0.98)), _style_color("accent"), 0.95, 1.12)
		else:
			_add_box(acc, Vector3(radius * 0.09, length * 0.72, radius * 0.06), _style_color("trim"), Vector3(-radius * 0.58, length * 0.05, radius * 0.8), -0.14)
			_add_box(acc, Vector3(radius * 0.09, length * 0.72, radius * 0.06), _style_color("trim"), Vector3(radius * 0.58, length * 0.05, radius * 0.8), 0.14)
			# Sigil ring facing +Z (TS RingGeometry approximated by a thin torus).
			_add_torus(acc, radius * 0.285, radius * 0.045, _style_color("accent"), Vector3(0.0, length * 0.04, radius * 0.98), Basis(Vector3(1.0, 0.0, 0.0), PI * 0.5))
		if _style_str("id", "") == "ryujin":
			acc.add(_prim_sphere(radius * 0.2), _xf(Vector3(0.0, length * 0.12, radius * 0.96)), _style_color("energy"), 1.0, 1.2)

func _arm_geo(acc: MeshAcc, def: Dictionary, length: float, radius: float) -> void:
	var s := _style_scale()
	var role := str(def["role"])
	var is_lower := role.begins_with("lower_arm")
	var color: Color = def["color"]
	acc.add(_prim_capsule(radius, length - radius * 2.0), Transform3D(), color, 0.78, 1.03)
	acc.add(_prim_sphere(radius * 1.25), _xf(Vector3(0.0, -length * 0.5, 0.0)), color if is_lower else _style_color("primary"), 0.82, 1.04)
	if is_lower:
		acc.add(_prim_cylinder(radius * 1.08, radius * 1.08, 0.075 * s), _xf(Vector3(0.0, length * 0.5 - radius * 0.8, 0.0)), _style_color("trim"), 0.86, 1.06)
		acc.add(_prim_sphere(radius * 1.32), _xf(Vector3(0.0, length * 0.5 + radius * 0.22, 0.0), Vector3(1.05, 1.1, 1.0)), _style_color("skin"), 0.8, 1.02)
		acc.add(_prim_sphere(radius * 0.42), _xf(Vector3(radius * 0.9, length * 0.5 + radius * 0.05, radius * 0.4)), _style_color("skin_shadow"), 0.9, 1.0)
	else:
		acc.add(_prim_cylinder(radius * 1.02, radius * 1.02, 0.06 * s), _xf(Vector3(0.0, -length * 0.5 + radius * 1.7, 0.0)), _style_color("accent"), 0.9, 1.08)

func _leg_geo(acc: MeshAcc, def: Dictionary, length: float, radius: float) -> void:
	var s := _style_scale()
	var role := str(def["role"])
	var is_shin := role.begins_with("shin")
	var color: Color = def["color"]
	acc.add(_prim_capsule(radius, length - radius * 2.0), Transform3D(), color, 0.78, 1.03)
	acc.add(_prim_sphere(radius * 1.18), _xf(Vector3(0.0, -length * 0.5, 0.0)), color if is_shin else _style_color("primary"), 0.8, 1.02)
	if is_shin:
		_add_box(acc, Vector3(0.125 * s, 0.105 * s, 0.28 * s), _style_color("boots"), Vector3(0.012 * s, length * 0.5 - 0.01, 0.085 * s), 0.0, 0.72, 0.92)
		acc.add(_prim_sphere(radius * 1.15), _xf(Vector3(0.0, length * 0.5 - 0.045 * s, 0.22 * s), Vector3(0.95, 0.55, 1.05)), _style_color("boots"), 0.7, 0.9)
		_add_box(acc, Vector3(0.02 * s, 0.15 * s, 0.07 * s), _style_color("accent"), Vector3(radius * 0.95, length * 0.2, 0.03), 0.0, 0.82, 1.04)
	else:
		acc.add(_prim_sphere(radius * 1.05), _xf(Vector3(0.0, length * 0.5, 0.0)), _style_color("primary"), 0.84, 1.04)

func _head_geo(acc: MeshAcc, radius: float) -> void:
	var s := _style_scale()
	var rng := _rng
	var skin := _style_color("skin")
	acc.add(_prim_sphere(radius), _xf(Vector3.ZERO, Vector3(0.94, 1.06, 0.92)), skin, 0.76, 1.02)
	for side in [-1.0, 1.0]:
		acc.add(_prim_sphere(radius * 0.17), _xf(Vector3(side * radius * 0.92, radius * 0.02, 0.0)), _style_color("skin_shadow"), 0.85, 1.0)
	# Nose cone pointing +Z.
	acc.add(_prim_cone(radius * 0.085, radius * 0.2), Transform3D(Basis(Vector3(1.0, 0.0, 0.0), PI * 0.5), Vector3(0.0, -radius * 0.02, radius * 0.94)), _style_color("skin_shadow"), 0.8, 0.95)

	if _style_str("id", "") == "ryujin":
		for side in [-1.0, 1.0]:
			_add_box(acc, Vector3(radius * 0.27, radius * 0.075, radius * 0.02), _style_color("eye"), Vector3(side * radius * 0.33, radius * 0.05, radius * 0.86), side * 0.18, 1.05, 1.16)
			_add_box(acc, Vector3(radius * 0.34, radius * 0.055, radius * 0.02), _style_color("hair_shadow"), Vector3(side * radius * 0.35, radius * 0.17, radius * 0.84), side * 0.26, 0.9, 1.0)
	else:
		_add_box(acc, Vector3(radius * 1.5, radius * 0.24, radius * 0.075), Color(0.027, 0.031, 0.067), Vector3(0.0, radius * 0.055, radius * 0.82), 0.0, 0.8, 1.0)
		_add_box(acc, Vector3(radius * 1.28, radius * 0.035, radius * 0.02), _style_color("eye"), Vector3(0.0, radius * 0.06, radius * 0.87), 0.0, 1.02, 1.2)

	# Seeded hair cones (spiky vs swept) with slight per-strand variation.
	var spiky := _style_str("hair_type", "spiky") == "spiky"
	var hair_scale := radius / 0.165
	var dirs: Array = HAIR_SPIKY if spiky else HAIR_SWEPT
	for d in dirs:
		var dir := Vector3(float(d[0]), float(d[1]), float(d[2])).normalized()
		var base := dir * (radius * 0.74)
		base.y += radius * 0.12
		var strand_length := float(d[3]) * hair_scale * (0.9 + rng.next() * 0.22)
		var strand_radius := float(d[4]) * hair_scale * (0.92 + rng.next() * 0.16)
		_add_cone(acc, base, dir, strand_length * 0.42, strand_radius * 1.2, _style_color("hair_shadow"), 0.8, 0.98)
		_add_cone(acc, base, dir, strand_length, strand_radius, _style_color("hair"), 0.84, 1.14)
	if not spiky:
		var tail := Vector3(0.0, 0.12, -1.0).normalized()
		var tail_base := tail * (radius * 0.72)
		_add_cone(acc, tail_base, Vector3(0.0, -0.42, -0.9).normalized(), radius * 0.7, radius * 0.24, _style_color("hair"), 0.78, 1.08)

	if _style_str("id", "") == "ryujin":
		_add_torus(acc, radius * 1.0, radius * 0.12, _style_color("accent"), Vector3(0.0, radius * 0.31, 0.0), Basis(), Vector3(1.0, 1.0, 0.92))
		for i in 2:
			var horn_color := _style_color("accent") if i == 0 else _style_color("secondary")
			_add_box(acc, Vector3(radius * 0.16, radius * 0.72, radius * 0.045), horn_color, Vector3((-1.0 if i == 0 else 1.0) * radius * 0.12, -radius * 0.18, -radius * 0.94), -0.22)
	else:
		_add_torus(acc, radius * 0.99, radius * 0.13, Color(0.031, 0.031, 0.071), Vector3(0.0, radius * 0.29, 0.0), Basis(), Vector3(1.0, 1.0, 0.94))
		_add_torus(acc, radius * 1.0, radius * 0.015, _style_color("accent"), Vector3(0.0, radius * 0.14, 0.0))
		_add_torus(acc, radius * 1.34, radius * 0.02, _style_color("accent"), Vector3(0.0, radius * 0.04, 0.0))

# --- geometry helpers ------------------------------------------------------

func _add_torus(acc: MeshAcc, ring: float, tube: float, color: Color, pos: Vector3, basis := Basis(), scale := Vector3.ONE, darken := 0.9, lighten := 1.08) -> void:
	acc.add(_prim_torus(ring, tube), Transform3D(basis.scaled(scale), pos), color, darken, lighten)

func _add_box(acc: MeshAcc, size: Vector3, color: Color, pos: Vector3, rot_z := 0.0, darken := 0.82, lighten := 1.04) -> void:
	acc.add(_prim_box(size), _xf(pos, Vector3.ONE, rot_z), color, darken, lighten)

func _add_cone(acc: MeshAcc, base: Vector3, direction: Vector3, length: float, radius: float, color: Color, darken := 0.82, lighten := 1.1) -> void:
	var dir := direction.normalized()
	var rotation := Quaternion(Vector3.UP, dir)
	if dir.dot(Vector3.UP) < -0.9999:
		rotation = Quaternion(Vector3.RIGHT, PI)
	# Cone is centred with its tip at +Y/2; shift so the base sits at the
	# anchor, then rotate onto the strand direction (TS addCone).
	var xf := Transform3D(Basis(rotation), base) * Transform3D(Basis(), Vector3(0.0, length * 0.5, 0.0))
	acc.add(_prim_cone(radius, length), xf, color, darken, lighten)

static func _xf(pos: Vector3, scale := Vector3.ONE, rot_z := 0.0) -> Transform3D:
	var basis := Basis()
	if rot_z != 0.0:
		basis = Basis(Vector3(0.0, 0.0, 1.0), rot_z)
	return Transform3D(basis.scaled(scale), pos)

static func _prim_sphere(radius: float) -> Mesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh

static func _prim_capsule(radius: float, cylinder_length: float) -> Mesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(0.012, cylinder_length) + radius * 2.0
	return mesh

static func _prim_cylinder(top: float, bottom: float, height: float) -> Mesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	return mesh

static func _prim_box(size: Vector3) -> Mesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

static func _prim_torus(ring: float, tube: float) -> Mesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = maxf(0.001, ring - tube)
	mesh.outer_radius = ring + tube
	return mesh

static func _prim_cone(radius: float, height: float) -> Mesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.001
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 5
	return mesh

# --- style palette ---------------------------------------------------------

func _style_scale() -> float:
	return clampf(float(_style.get("scale", 1.0)), 0.5, 2.0)

func _style_str(key: String, fallback: String) -> String:
	if _style.has(key):
		return str(_style[key])
	var camel := _camel(key)
	if _style.has(camel):
		return str(_style[camel])
	return fallback

func _style_color(key: String) -> Color:
	var fallback: Color = DEFAULT_COLORS.get(key, Color(0.7, 0.7, 0.7))
	var text := _style_str(key, "")
	if text.is_empty():
		return fallback
	return Color.from_string(text, fallback)

static func _camel(key: String) -> String:
	var parts := key.split("_")
	var out := ""
	for i in parts.size():
		var part: String = parts[i]
		out += part if i == 0 else part.capitalize()
	return out
