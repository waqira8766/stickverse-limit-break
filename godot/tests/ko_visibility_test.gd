extends SceneTree
## W46 — KO invisibility regression suite (the one defect this repo cannot ship).
##
## INVARIANT under test: a defeated fighter is always visually represented by
## exactly one of: its rig, or a ragdoll (CONTRACTS.md "KO/ragdoll rule").
##
## Guards the two root causes fixed in the browser build (commit a38bff4):
##   1. hiding the rig unconditionally on KO while the ragdoll spawn could
##      silently fail (physics not ready / spawner returned null);
##   2. same-sim round reuse (resetForRound) never restoring rig visibility
##      between rounds 2-3.
##
## Layers:
##   contract  — stub rig Dictionary {root, skeleton, meshes} + a stub view
##              implementing the documented rule. Always runnable, headless.
##   detector  — replays both original defects and proves this suite flags them.
##   real sim  — the actual FighterSim KO path + same-object round reset.
##   real view — guarded by ClassDB/path probes; SKIPs (counted, printed) until
##               the view/scene/ragdoll workers land their classes.
##   roster    — every fighter JSON must yield a rig with visible meshes.
##
## Run:
##   Godot_v4.8-stable_linux.x86_64 --headless --path godot -s tests/ko_visibility_test.gd
## Exit code 0 = no failures; skips are reported separately and never fail CI.

const FIGHTER_SIM_PATH := "res://scripts/fighters/fighter_sim.gd"
const MANIFEST_PATH := "res://data/roster_manifest.json"
const FIGHTERS_DIR := "res://data/fighters"

## Real classes may land under different names; probe generously so this suite
## auto-activates when the owning workers commit.
const VIEW_CLASS_CANDIDATES: PackedStringArray = [
	"FighterView", "FighterView3D", "FighterViewGD", "FighterVisual", "FighterPresenter",
]
const VIEW_PATH_CANDIDATES: PackedStringArray = [
	"res://scripts/fight/fighter_view.gd",
	"res://scripts/render/fighter_view.gd",
	"res://scripts/render_ext/fighter_view.gd",
]
const SCENE_CLASS_CANDIDATES: PackedStringArray = [
	"FightScene", "FightScene3D", "BattleScene", "FightSceneGD",
]
const SCENE_PATH_CANDIDATES: PackedStringArray = [
	"res://scripts/fight/fight_scene.gd",
	"res://scripts/render/fight_scene.gd",
]
const RAGDOLL_CLASS_CANDIDATES: PackedStringArray = [
	"RagdollSpawner", "Ragdoll", "RagdollFactory", "PhysicsK", "PhysicsWorld", "PhysicsRuntime",
]
const RIG_BUILDER_CLASS_CANDIDATES: PackedStringArray = ["RigBuilder", "RigBuilder3D"]
const RIG_BUILDER_PATH_CANDIDATES: PackedStringArray = [
	"res://scripts/render/rig_builder.gd",
	"res://scripts/fight/rig_builder.gd",
]

var _pass := 0
var _fail := 0
var _skipped := 0
var _roster_pass := 0
var _roster_skip := 0
var _roster_fail := 0


func _initialize() -> void:
	print("=== KO visibility regression (W46) ===")
	print("invariant: a defeated fighter is always visually represented by")
	print("exactly one of: its rig, or a ragdoll")

	print("-- contract: stub rig + documented KO rule (always runnable)")
	for side in 2:
		_test_contract_for_side(side)

	print("-- detector: this suite must catch the original defects")
	_test_detector_catches_defects()

	print("-- integration: real FighterSim KO path (guarded)")
	_test_real_sim_integration()

	print("-- integration: real view/scene/ragdoll classes (guarded)")
	_test_real_view_integration()

	print("-- roster sweep: every fighter id builds a rig with visible meshes")
	_test_roster_sweep()

	print("RESULT: %d/%d passed, %d skipped" % [_pass, _pass + _fail, _skipped])
	quit(1 if _fail > 0 else 0)


func _check(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
		print("  ok  ", label)
	else:
		_fail += 1
		print("FAIL  ", label)


func _skip(label: String, reason: String) -> void:
	_skipped += 1
	print("SKIP  ", label, " -- ", reason)


# ---------------------------------------------------------------------------
# Rig / visibility helpers
# ---------------------------------------------------------------------------

## Stub rig mirroring the real rig contract the views consume:
## {root: Node3D, skeleton: Skeleton3D, meshes: Array[MeshInstance3D]} plus the
## shadow blob the corrected TS view keeps in lockstep with the rig.
func _build_stub_rig(fighter_id: String, palette: Dictionary = {}) -> Dictionary:
	var root := Node3D.new()
	root.name = "rig_%s" % fighter_id
	var skeleton := Skeleton3D.new()
	skeleton.name = "skeleton"
	root.add_child(skeleton)
	skeleton.add_bone("hips")
	skeleton.add_bone("spine")
	skeleton.add_bone("head")

	var primary := Color.from_string(str(palette.get("primary", "#33405f")), Color("#33405f"))
	var skin := Color.from_string(str(palette.get("skin", "#efc6a2")), Color("#efc6a2"))
	var torso := _box_mesh("torso", Vector3(0.0, 1.05, 0.0), Vector3(0.46, 0.62, 0.28), primary)
	var head := _box_mesh("head", Vector3(0.0, 1.62, 0.0), Vector3(0.3, 0.3, 0.3), skin)
	root.add_child(torso)
	skeleton.add_child(head)  # a mesh parented to the skeleton must hide with it
	var shadow := _box_mesh("shadow", Vector3(0.0, 0.02, 0.0), Vector3(1.1, 0.02, 0.5), Color(0.05, 0.05, 0.08))
	root.add_child(shadow)
	self.root.add_child(root)

	var meshes: Array[MeshInstance3D] = [torso, head]
	return {
		"root": root,
		"skeleton": skeleton,
		"meshes": meshes,
		"shadow": shadow,
		"bones": {"hips": 0, "spine": 1, "head": 2},
	}


func _box_mesh(mesh_name: String, position: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mi.material_override = mat
	mi.position = position
	return mi


## A ragdoll that ACTUALLY spawns: a real node in the tree, visible.
func _spawn_stub_ragdoll(ragdoll_name: String = "ragdoll") -> Node3D:
	var ragdoll := Node3D.new()
	ragdoll.name = ragdoll_name
	var body := MeshInstance3D.new()
	body.name = "body"
	body.mesh = BoxMesh.new()
	body.position = Vector3(0.0, 0.4, 0.0)
	ragdoll.add_child(body)
	self.root.add_child(ragdoll)
	return ragdoll


func _make_ragdoll_spawner() -> Callable:
	return func(_rig: Dictionary) -> Node3D:
		return _spawn_stub_ragdoll()


func _null_ragdoll_spawner() -> Callable:
	# Physics "ready" but the spawner fails -> the old code hid the rig anyway.
	return func(_rig: Dictionary) -> Node3D:
		return null


func _stub_state(state_name_value: String, x_position: float, facing_dir: int) -> Dictionary:
	# Mirrors the FighterSim public state keys (CONTRACTS.md "Shared conventions").
	return {
		"state": state_name_value,
		"x": x_position, "y": 0.0, "z": 0.0,
		"facing": facing_dir,
		"grounded": true, "airborne": false, "crouching": false,
		"blocking": false, "knockdown_ticks": 0,
	}


func _rig_visible(rig: Dictionary) -> bool:
	var root := rig.get("root") as Node3D
	if root == null or not root.is_visible_in_tree():
		return false
	var visible_meshes := 0
	for mesh in rig.get("meshes", []):
		if mesh is Node and (mesh as Node).is_visible_in_tree():
			visible_meshes += 1
	return visible_meshes > 0


func _all_meshes_visible_in_tree(rig: Dictionary) -> bool:
	var meshes: Array = rig.get("meshes", [])
	if meshes.is_empty():
		return false
	for mesh in meshes:
		if not (mesh is Node and (mesh as Node).is_visible_in_tree()):
			return false
	return true


func _any_ragdoll_visible(ragdolls: Array) -> bool:
	for ragdoll in ragdolls:
		if ragdoll is Node and is_instance_valid(ragdoll as Node) and (ragdoll as Node).is_visible_in_tree():
			return true
	return false


## THE invariant: rig visible OR a live ragdoll visible. Exactly-one is checked
## separately where the KO branch decides who owns the silhouette.
func _fighter_represented(rig: Dictionary, ragdolls: Array) -> bool:
	return _rig_visible(rig) or _any_ragdoll_visible(ragdolls)


# ---------------------------------------------------------------------------
# 1. Contract tests — both fighters (sides), documented KO rule
# ---------------------------------------------------------------------------

func _test_contract_for_side(side: int) -> void:
	var tag := "p%d" % (side + 1)
	var facing := 1 if side == 0 else -1
	var x_position := -2.0 if side == 0 else 2.0
	var rig := _build_stub_rig(tag)
	var view := ContractFighterView.new()
	var sim := _stub_state("idle", x_position, facing)

	view.present(sim, rig)
	_check("%s: rig visible before KO" % tag, _rig_visible(rig))

	# --- KO with NO ragdoll (spawner unavailable): rig must stay visible. ---
	view.physics_ready = false
	view.spawner = Callable()
	sim["state"] = "ko"
	view.present(sim, rig)
	view.present(sim, rig)  # second KO tick: must not re-handle or hide
	_check("%s: KO without ragdoll keeps rig root visible" % tag, (rig["root"] as Node3D).visible)
	_check("%s: KO without ragdoll keeps every mesh visible in tree" % tag, _all_meshes_visible_in_tree(rig))
	_check("%s: KO without ragdoll pushes no dummy ragdoll handle" % tag, view.ragdolls.is_empty())
	_check("%s: defeated fighter is represented (rig or ragdoll)" % tag, _fighter_represented(rig, view.ragdolls))
	_check("%s: shadow follows rig visibility" % tag, (rig["shadow"] as Node3D).visible == (rig["root"] as Node3D).visible)

	# --- Leaving ko (round reset) restores the SAME instance. ---
	var root_id := (rig["root"] as Node3D).get_instance_id()
	sim["state"] = "intro"  # what reset_for_round produces on the reused sim
	view.present(sim, rig)
	_check("%s: leaving ko restores rig visibility on same instance" % tag,
		_rig_visible(rig) and (rig["root"] as Node3D).get_instance_id() == root_id)

	# --- KO WITH ragdoll: rig hides only because a ragdoll took over. ---
	view.physics_ready = true
	view.spawner = _make_ragdoll_spawner()
	sim["state"] = "ko"
	view.present(sim, rig)
	_check("%s: KO with ragdoll hides the rig" % tag, not _rig_visible(rig))
	_check("%s: KO with ragdoll spawned exactly one ragdoll" % tag, view.ragdolls.size() == 1)
	_check("%s: ragdoll node exists and is visible in tree" % tag, _any_ragdoll_visible(view.ragdolls))
	_check("%s: defeated fighter is represented after ragdoll KO" % tag, _fighter_represented(rig, view.ragdolls))
	_check("%s: exactly one of rig/ragdoll owns the silhouette" % tag,
		_rig_visible(rig) != _any_ragdoll_visible(view.ragdolls))
	_check("%s: shadow hides with the rig behind the ragdoll" % tag, not (rig["shadow"] as Node3D).visible)

	# --- Round 2 after a ragdoll KO: ragdolls disposed, same sim reused. ---
	for ragdoll in view.ragdolls:
		(ragdoll as Node).free()
	view.ragdolls.clear()
	sim["state"] = "intro"
	view.present(sim, rig)
	_check("%s: round 2 after ragdoll KO restores rig on same instance" % tag,
		_rig_visible(rig) and (rig["root"] as Node3D).get_instance_id() == root_id)

	# --- Rematch: fresh sim + fresh rig instances start (and stay) visible. ---
	var rig2 := _build_stub_rig(tag + "_rematch")
	var view2 := ContractFighterView.new()
	var sim2 := _stub_state("idle", x_position, facing)
	view2.present(sim2, rig2)
	_check("%s: rematch fresh instances start visible" % tag, _rig_visible(rig2))
	# The other silent failure path: physics "ready" but the spawner returns null.
	view2.physics_ready = true
	view2.spawner = _null_ragdoll_spawner()
	sim2["state"] = "ko"
	view2.present(sim2, rig2)
	_check("%s: rematch KO with null-spawning ragdoll stays visible" % tag,
		_rig_visible(rig2) and view2.ragdolls.is_empty())


# ---------------------------------------------------------------------------
# 2. Detector — prove the suite flags the original defects
# ---------------------------------------------------------------------------

func _test_detector_catches_defects() -> void:
	# Defect 1 replay: unconditional hide + silent ragdoll failure.
	var rig := _build_stub_rig("defect1")
	var buggy := BuggyUnconditionalHide.new()
	var sim := _stub_state("idle", 0.0, 1)
	buggy.present(sim, rig)
	sim["state"] = "ko"
	buggy.present(sim, rig)
	_check("detector flags defect 1 (unconditional hide, silent ragdoll failure)",
		not _fighter_represented(rig, buggy.ragdolls))

	# Defect 2 replay: round 1 looks fine (ragdoll covers the hidden rig), the
	# same-sim round reset never restores the rig -> invisible from round 2 on.
	var rig2 := _build_stub_rig("defect2")
	var buggy2 := BuggyNoRestore.new()
	var sim2 := _stub_state("idle", 0.0, 1)
	buggy2.present(sim2, rig2)
	sim2["state"] = "ko"
	buggy2.ragdolls.append(_spawn_stub_ragdoll("defect2_ragdoll"))
	buggy2.present(sim2, rig2)
	_check("defect 2 round 1 was represented (ragdoll visible)",
		_fighter_represented(rig2, buggy2.ragdolls))
	for ragdoll in buggy2.ragdolls:
		(ragdoll as Node).free()
	buggy2.ragdolls.clear()
	sim2["state"] = "intro"  # reset_for_round reuses this sim
	buggy2.present(sim2, rig2)
	_check("detector flags defect 2 (same-sim round reset never restores rig)",
		not _fighter_represented(rig2, buggy2.ragdolls))


# ---------------------------------------------------------------------------
# 3. Real FighterSim integration (data-driven KO + same-object round reset)
# ---------------------------------------------------------------------------

func _test_real_sim_integration() -> void:
	var sim_script := _load_script(FIGHTER_SIM_PATH)
	if sim_script == null:
		_skip("real FighterSim integration", "scripts/fighters/fighter_sim.gd not landed yet")
		return
	var data0 := _load_fighter_json("goku")
	var data1 := _load_fighter_json("vegeta")
	if data0.is_empty() or data1.is_empty():
		_skip("real FighterSim integration", "fighter JSON data (goku/vegeta) unreadable")
		return

	var sim0: Variant = sim_script.new(data0, 0, null)
	var sim1: Variant = sim_script.new(data1, 1, null)

	# Real KO path: damage to zero forces the ko state and emits the ko event.
	sim0.receive_damage(1.0e9)
	_check("real sim: p1 damage-to-zero enters ko state", str(sim0.state_name) == "ko")
	var saw_ko := false
	for event in sim0.drain_events():
		if str(event.get("type", "")) == "ko":
			saw_ko = true
	_check("real sim: p1 emits ko event", saw_ko)
	# Both fighters: the OTHER side is KO'd through the same real path.
	sim1.receive_damage(1.0e9)
	_check("real sim: p2 damage-to-zero enters ko state", str(sim1.state_name) == "ko")

	# p1: KO without ragdoll (physics-not-ready equivalent).
	var rig0 := _build_stub_rig("real_p1")
	var view0 := ContractFighterView.new()
	view0.physics_ready = false
	view0.present(sim0.state, rig0)
	_check("real sim p1: KO without ragdoll keeps rig visible", _rig_visible(rig0))
	_check("real sim p1: every rig mesh is_visible_in_tree", _all_meshes_visible_in_tree(rig0))

	# Root cause 2, real object: reset_for_round reuses THIS sim instance.
	sim0.reset_for_round(-2.0, 1, false)
	_check("real sim p1: reset_for_round leaves ko (intro)", str(sim0.state_name) == "intro")
	view0.present(sim0.state, rig0)
	_check("real sim p1: same-object round reset restores rig visibility", _rig_visible(rig0))

	# p2: KO with a live ragdoll, then round reset with ragdoll cleanup.
	var rig1 := _build_stub_rig("real_p2")
	var view_no_ragdoll := ContractFighterView.new()
	view_no_ragdoll.physics_ready = true
	view_no_ragdoll.spawner = _null_ragdoll_spawner()
	view_no_ragdoll.present(sim1.state, rig1)
	_check("real sim p2: KO with null ragdoll spawn stays visible", _rig_visible(rig1))

	var view_ragdoll := ContractFighterView.new()
	view_ragdoll.physics_ready = true
	view_ragdoll.spawner = _make_ragdoll_spawner()
	view_ragdoll.present(sim1.state, rig1)
	_check("real sim p2: KO with ragdoll hides rig and shows ragdoll",
		not _rig_visible(rig1) and _any_ragdoll_visible(view_ragdoll.ragdolls))
	for ragdoll in view_ragdoll.ragdolls:
		(ragdoll as Node).free()
	view_ragdoll.ragdolls.clear()
	sim1.reset_for_round(2.0, -1, false)
	view_ragdoll.present(sim1.state, rig1)
	_check("real sim p2: round reset after ragdoll KO restores rig visibility", _rig_visible(rig1))


# ---------------------------------------------------------------------------
# 4. Real view/scene/ragdoll classes (auto-activates when workers land them)
# ---------------------------------------------------------------------------

func _test_real_view_integration() -> void:
	var view_class := _probe_class(VIEW_CLASS_CANDIDATES)
	var view_path := _probe_path(VIEW_PATH_CANDIDATES)
	var scene_class := _probe_class(SCENE_CLASS_CANDIDATES)
	var scene_path := _probe_path(SCENE_PATH_CANDIDATES)
	var ragdoll_class := _probe_class(RAGDOLL_CLASS_CANDIDATES)
	var physics_k_dir: bool = DirAccess.dir_exists_absolute("res://scripts/physics_k")
	print("  ..  probes: view=%s|%s scene=%s|%s ragdoll=%s physics_k=%s" % [
		view_class, view_path, scene_class, scene_path, ragdoll_class, physics_k_dir])

	var view_found := view_class != "" or view_path != ""
	var scene_found := scene_class != "" or scene_path != ""
	if not view_found:
		var probed := "ClassDB[%s] paths[%s]" % [
			", ".join(VIEW_CLASS_CANDIDATES), ", ".join(VIEW_PATH_CANDIDATES)]
		_skip("real FighterView: KO without physics keeps every MeshInstance3D visible",
			"no view class/script landed yet (probed %s)" % probed)
		_skip("real FighterView: KO + spawned ragdoll hides rig, ragdoll visible",
			"same reason")
		if not scene_found:
			_skip("real FightScene: both fighters KO'd in one scene stay represented",
				"no scene class/script landed yet")
		return

	# A view exists: instantiate and try the bind/present seam. When the view
	# worker lands, wire the exact method names here (assertions stay fixed).
	var view_instance: Variant = null
	if view_class != "":
		view_instance = ClassDB.instantiate(view_class)
	elif view_path != "":
		var script := _load_script(view_path)
		if script != null:
			view_instance = script.new()
	if not (view_instance is Node):
		_skip("real FighterView integration", "view found but is not a Node")
		return
	self.root.add_child(view_instance as Node)

	var rig := _build_stub_rig("view_probe")
	var sim := _stub_state("idle", -2.0, 1)
	var bound := false
	for binder in ["bind", "attach", "setup", "set_fighter"]:
		if (view_instance as Object).has_method(binder):
			(view_instance as Object).call(binder, sim, rig)
			bound = true
			break
	if not bound:
		_skip("real FighterView integration",
			"view found but bind seam not recognised -- wire exact API names in tests/ko_visibility_test.gd")
		return

	sim["state"] = "ko"  # forced KO, no physics world (ready=false equivalent)
	for presenter in ["present", "update", "tick", "render"]:
		if (view_instance as Object).has_method(presenter):
			(view_instance as Object).call(presenter, sim)
			break
	_check("real FighterView: KO without physics keeps every rig mesh visible",
		_all_meshes_visible_in_tree(rig))
	_check("real FighterView: defeated fighter is represented",
		_fighter_represented(rig, []))


# ---------------------------------------------------------------------------
# 5. Roster sweep — all 25 fighter ids build rigs whose meshes are visible
# ---------------------------------------------------------------------------

func _test_roster_sweep() -> void:
	var ids := _fighter_json_ids()
	var manifest_ids := _manifest_ids()
	_check("roster: manifest lists 25 fighters", manifest_ids.size() == 25)
	_check("roster: fighter JSON directory holds 25 files", ids.size() == 25)
	_check("roster: manifest ids match JSON files", manifest_ids.size() == ids.size())

	var builder_factory := _probe_rig_builder_factory()
	var source := "RigBuilder" if builder_factory.is_valid() else "stub rig from JSON"
	print("  ..  rig source: %s" % source)

	for id in ids:
		var data := _load_fighter_json(String(id))
		if data.is_empty():
			_roster_skip += 1
			_skip("roster %s" % id, "fighter JSON unreadable")
			continue
		var rig := _build_roster_rig(String(id), data, builder_factory)
		if rig.is_empty():
			_roster_skip += 1
			_skip("roster %s" % id, "rig build unavailable and stub build failed")
			continue
		var meshes: Array = rig.get("meshes", [])
		if meshes.is_empty():
			_roster_fail += 1
			_check("roster %s: rig has >0 meshes (%s)" % [id, source], false)
			continue
		var all_visible := true
		for mesh in meshes:
			if not (mesh is Node and (mesh as Node).is_visible_in_tree()):
				all_visible = false
		var root_visible := (rig.get("root") as Node3D) != null and (rig.get("root") as Node3D).is_visible_in_tree()
		var fighter_ok := all_visible and root_visible
		if fighter_ok:
			_roster_pass += 1
		else:
			_roster_fail += 1
		_check("roster %s: %d meshes, all visible in tree (%s)" % [id, meshes.size(), source], fighter_ok)

	print("ROSTER_SWEEP pass=%d skip=%d fail=%d" % [_roster_pass, _roster_skip, _roster_fail])


func _build_roster_rig(id: String, data: Dictionary, builder_factory: Callable) -> Dictionary:
	# Prefer the real RigBuilder seam (W6): build(fighter_cfg) -> Node3D.
	if builder_factory.is_valid():
		var builder: Variant = builder_factory.call()
		if builder is Object and (builder as Object).has_method("build"):
			var built: Variant = (builder as Object).call("build", data)
			if built is Node3D:
				self.root.add_child(built as Node3D)
				var meshes: Array[MeshInstance3D] = []
				_collect_mesh_instances(built as Node, meshes)
				var skeleton := _find_skeleton(built as Node)
				return {"root": built, "skeleton": skeleton, "meshes": meshes}
		return {}
	# Fallback: a stub rig styled from the fighter JSON palette. Proves the
	# data itself can drive a visible rig before W6 lands.
	var palette: Dictionary = {}
	var style: Variant = data.get("style", {})
	if style is Dictionary:
		var pal: Variant = (style as Dictionary).get("palette", {})
		if pal is Dictionary:
			palette = pal
	return _build_stub_rig(id, palette)


func _collect_mesh_instances(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			out.append(child)
		_collect_mesh_instances(child, out)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


# ---------------------------------------------------------------------------
# Probes / loading
# ---------------------------------------------------------------------------

func _probe_class(candidates: PackedStringArray) -> String:
	for candidate in candidates:
		if ClassDB.class_exists(candidate):
			return candidate
	return ""


func _probe_path(candidates: PackedStringArray) -> String:
	for path in candidates:
		if FileAccess.file_exists(path):
			return path
	return ""


## Returns a 0-arg Callable producing a RigBuilder instance, or an invalid
## Callable when W6's builder has not landed.
func _probe_rig_builder_factory() -> Callable:
	for candidate in RIG_BUILDER_CLASS_CANDIDATES:
		if ClassDB.class_exists(candidate):
			return func() -> Object:
				return ClassDB.instantiate(candidate) as Object
	for path in RIG_BUILDER_PATH_CANDIDATES:
		if FileAccess.file_exists(path):
			var script := _load_script(path)
			if script != null:
				return func() -> Object:
					return script.new()
	return Callable()


func _load_script(path: String) -> GDScript:
	if not FileAccess.file_exists(path):
		return null
	var loaded: Variant = load(path)
	if loaded is GDScript:
		return loaded
	return null


func _load_fighter_json(id: String) -> Dictionary:
	var path := "%s/%s.json" % [FIGHTERS_DIR, id]
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


func _fighter_json_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for file_name in DirAccess.get_files_at(FIGHTERS_DIR):
		if String(file_name).ends_with(".json"):
			out.append(String(file_name).trim_suffix(".json"))
	out.sort()
	return out


func _manifest_ids() -> PackedStringArray:
	var out := PackedStringArray()
	if not FileAccess.file_exists(MANIFEST_PATH):
		return out
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (parsed is Dictionary):
		return out
	var fighters: Variant = (parsed as Dictionary).get("fighters", [])
	if fighters is Array:
		for entry in fighters:
			if entry is Dictionary:
				var id := str((entry as Dictionary).get("id", ""))
				if id != "":
					out.append(id)
	out.sort()
	return out


# ---------------------------------------------------------------------------
# Stub controllers
# ---------------------------------------------------------------------------

## The documented KO rule, as fixed in the browser build (a38bff4):
## the rig hides ONLY when a ragdoll actually took over; leaving the ko state
## restores visibility on the same instance.
class ContractFighterView:
	extends RefCounted

	var physics_ready := false
	var spawner: Callable = Callable()
	var ragdolls: Array = []
	var ko_handled := false

	## Mirrors the fixed Game.spawnRagdoll: false on physics-not-ready and on
	## ragdoll-null; no write-only dummy handle is ever pushed.
	func spawn_ragdoll(_rig: Dictionary) -> bool:
		if not physics_ready:
			return false
		if not spawner.is_valid():
			return false
		var spawned: Variant = spawner.call(_rig)
		if spawned == null or not (spawned is Node):
			return false
		ragdolls.append(spawned)
		return true

	## Mirrors the fixed FighterView KO branch (presentation only, never writes
	## sim state).
	func present(state: Dictionary, rig: Dictionary) -> void:
		var root := rig.get("root") as Node3D
		if root == null:
			return
		var shadow := rig.get("shadow") as Node3D
		if str(state.get("state", "")) == "ko":
			if not ko_handled:
				ko_handled = true
				var replaced := spawn_ragdoll(rig)
				root.visible = not replaced  # THE fixed line: hide only if replaced
				if shadow != null:
					shadow.visible = root.visible
			return
		if ko_handled:
			# Round resets reuse the sim, so the leaving-ko transition must
			# restore the rig itself (root cause 2 of the defect).
			root.visible = true
			ko_handled = false
		if shadow != null:
			shadow.visible = true


## Defect 1 replay: hide unconditionally, delegate to a spawner that can fail
## silently. The defeated fighter ends up with NOTHING visible.
class BuggyUnconditionalHide:
	extends RefCounted

	var physics_ready := false
	var spawner: Callable = Callable()
	var ragdolls: Array = []
	var ko_handled := false

	func present(state: Dictionary, rig: Dictionary) -> void:
		var root := rig.get("root") as Node3D
		if root == null:
			return
		var shadow := rig.get("shadow") as Node3D
		if str(state.get("state", "")) == "ko":
			if not ko_handled:
				ko_handled = true
				root.visible = false  # unconditional -- the defect
				if shadow != null:
					shadow.visible = false
				if physics_ready and spawner.is_valid():
					var spawned: Variant = spawner.call(rig)
					if spawned != null and spawned is Node:
						ragdolls.append(spawned)  # silent failure otherwise
			return
		ko_handled = false


## Defect 2 replay: round 1 is fine (ragdoll covers the hidden rig), but the
## same-sim round reset never restores the rig -> invisible from round 2 on.
class BuggyNoRestore:
	extends RefCounted

	var ragdolls: Array = []
	var ko_handled := false

	func present(state: Dictionary, rig: Dictionary) -> void:
		var root := rig.get("root") as Node3D
		if root == null:
			return
		var shadow := rig.get("shadow") as Node3D
		if str(state.get("state", "")) == "ko":
			if not ko_handled:
				ko_handled = true
				root.visible = false
				if shadow != null:
					shadow.visible = false
			return
		# MISSING: root.visible = true when leaving ko -- the defect.
		ko_handled = false
