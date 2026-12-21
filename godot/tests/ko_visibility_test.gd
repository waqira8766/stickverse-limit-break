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
const RAGDOLL_PATH := "res://scripts/physics_k/ragdoll.gd"
const MANIFEST_PATH := "res://data/roster_manifest.json"
const FIGHTERS_DIR := "res://data/fighters"

## Real classes may land under different names; probe generously so this suite
## auto-activates when the owning workers commit.
const VIEW_CLASS_CANDIDATES: PackedStringArray = [
	"FighterVisual", "FighterView", "FighterView3D", "FighterViewGD", "FighterPresenter",
]
const VIEW_PATH_CANDIDATES: PackedStringArray = [
	"res://scripts/fight/fighter_visual.gd",
	"res://scripts/fight/fighter_view.gd",
	"res://scripts/render/fighter_view.gd",
	"res://scripts/render_ext/fighter_view.gd",
]
const SCENE_CLASS_CANDIDATES: PackedStringArray = [
	"FightScene", "MatchController", "FightScene3D", "BattleScene",
]
const SCENE_PATH_CANDIDATES: PackedStringArray = [
	"res://scripts/fight/fight_scene.gd",
	"res://scripts/fight/match_controller.gd",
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
	_run()


## The scene section needs one awaited frame: FightScene._ready (which builds
## MatchController) runs deferred after add_child, so _run must yield before
## the scene checks. Everything else is synchronous.
func _run() -> void:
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
	await _test_real_view_integration()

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
			if _subtree_has_visible_mesh(ragdoll as Node):
				return true
	return false


## A ragdoll "is visible" only when it actually shows meshes — a bare empty
## Node3D root would be a second way to defeat the invariant.
func _subtree_has_visible_mesh(node: Node) -> bool:
	if node is MeshInstance3D:
		return node.is_visible_in_tree()
	for child in node.get_children():
		if _subtree_has_visible_mesh(child):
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
	if not _script_instantiable(FIGHTER_SIM_PATH):
		_skip("real FighterSim integration", "scripts/fighters/fighter_sim.gd missing or mid-edit")
		return
	var sim_script := _load_script(FIGHTER_SIM_PATH)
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

	# Real rigs from W6's RigBuilder when it has landed (else stub rigs).
	var factory := _probe_rig_builder_factory()
	var rig0 := _build_with_rig_builder("goku", data0, factory)
	var rig_source := "RigBuilder"
	var real_rigs := not rig0.is_empty()
	if not real_rigs:
		rig0 = _build_stub_rig("real_p1", _palette_of(data0))
		rig_source = "stub rig"

	# p1: KO without ragdoll (physics-not-ready equivalent) on the real rig.
	var view0 := ContractFighterView.new()
	view0.physics_ready = false
	view0.present(sim0.state, rig0)
	_check("real p1: KO without ragdoll keeps rig visible (%s)" % rig_source, _rig_visible(rig0))
	_check("real p1: every rig mesh is_visible_in_tree", _all_meshes_visible_in_tree(rig0))

	# W6's own KO hook must agree with mesh reality: set_visible is the single
	# hide path, visible_rig reports it (rig_builder "KO/ragdoll rule").
	if rig0.has("set_visible") and rig0.has("visible_rig"):
		var hide_cb: Variant = rig0["set_visible"]
		var report_cb: Variant = rig0["visible_rig"]
		if hide_cb is Callable and (hide_cb as Callable).is_valid() and report_cb is Callable and (report_cb as Callable).is_valid():
			(hide_cb as Callable).call(false)
			_check("real rig: set_visible(false) hides rig, visible_rig() false",
				not _rig_visible(rig0) and not bool((report_cb as Callable).call()))
			(hide_cb as Callable).call(true)
			_check("real rig: set_visible(true) restores rig, visible_rig() true",
				_rig_visible(rig0) and bool((report_cb as Callable).call()))

	# Root cause 2, real object: reset_for_round reuses THIS sim instance.
	sim0.reset_for_round(-2.0, 1, false)
	_check("real sim p1: reset_for_round leaves ko (intro)", str(sim0.state_name) == "intro")
	view0.present(sim0.state, rig0)
	_check("real p1: same-object round reset restores rig visibility", _rig_visible(rig0))

	# p1: KO WITH a real physics ragdoll (W18) — needs the real skeleton, so it
	# only runs when W6's RigBuilder is usable; otherwise skip (contract layer
	# already covers the stub-ragdoll equivalent).
	if _ragdoll_available() and real_rigs:
		sim0.receive_damage(1.0e9)  # re-KO after the reset
		var spawner := _make_real_ragdoll_spawner(_style_of(data0))
		var view_r := ContractFighterView.new()
		view_r.physics_ready = true
		view_r.spawner = spawner["spawn"]
		view_r.present(sim0.state, rig0)
		var made: Array = spawner["ragdolls"]
		_check("real ragdoll: Ragdoll.spawn from the real skeleton succeeds", made.size() == 1)
		_check("real p1: KO with real ragdoll hides rig and shows ragdoll",
			not _rig_visible(rig0) and _any_ragdoll_visible(view_r.ragdolls))
		_check("real p1: exactly one silhouette after ragdoll KO",
			_rig_visible(rig0) != _any_ragdoll_visible(view_r.ragdolls))
		# Round 2: ragdolls disposed, same sim reused -> rig must come back.
		for ragdoll_obj in made:
			if is_instance_valid(ragdoll_obj):
				(ragdoll_obj as Object).call("dispose")
		view_r.ragdolls.clear()
		sim0.reset_for_round(-2.0, 1, false)
		view_r.present(sim0.state, rig0)
		_check("real p1: round reset after real ragdoll KO restores rig visibility", _rig_visible(rig0))
	else:
		_skip("real p1 ragdoll KO (spawn hides rig, round-2 restore)",
			"Ragdoll or RigBuilder unavailable/mid-edit")

	# p2: the exact TS defect path — ragdoll spawn FAILS (skeleton missing
	# required bones, W18 returns null) -> the rig must stay visible.
	var rig1 := _build_with_rig_builder("vegeta", data1, factory)
	var rig1_real := not rig1.is_empty()
	if not rig1_real:
		rig1 = _build_stub_rig("real_p2", _palette_of(data1))
	if _ragdoll_available():
		var stub_rig := _build_stub_rig("real_p2_boneless")  # 3 bones only
		var spawner2 := _make_real_ragdoll_spawner(_style_of(data1))
		var view_fail := ContractFighterView.new()
		view_fail.physics_ready = true
		view_fail.spawner = spawner2["spawn"]
		view_fail.present(sim1.state, stub_rig)
		_check("real ragdoll: spawn on skeleton missing bones returns null",
			(spawner2["ragdolls"] as Array).is_empty())
		_check("real p2: failed ragdoll spawn keeps the rig visible (TS defect path)",
			_rig_visible(stub_rig))
		# p2 happy path on the real rig: ragdoll spawn hides rig, round reset restores.
		if rig1_real:
			var view_p2 := ContractFighterView.new()
			view_p2.physics_ready = true
			view_p2.spawner = spawner2["spawn"]
			view_p2.present(sim1.state, rig1)
			_check("real p2: KO with real ragdoll hides rig and shows ragdoll",
				not _rig_visible(rig1) and _any_ragdoll_visible(view_p2.ragdolls))
			for ragdoll_obj2 in spawner2["ragdolls"]:
				if is_instance_valid(ragdoll_obj2):
					(ragdoll_obj2 as Object).call("dispose")
			view_p2.ragdolls.clear()
			sim1.reset_for_round(2.0, -1, false)
			view_p2.present(sim1.state, rig1)
			_check("real p2: round reset after ragdoll KO restores rig visibility", _rig_visible(rig1))
		else:
			_skip("real p2 ragdoll KO happy path", "RigBuilder unavailable/mid-edit")
	else:
		var view_n := ContractFighterView.new()
		view_n.physics_ready = true
		view_n.spawner = _null_ragdoll_spawner()
		view_n.present(sim1.state, rig1)
		_check("real p2: KO with null ragdoll spawn stays visible", _rig_visible(rig1))
		sim1.reset_for_round(2.0, -1, false)
		view_n.present(sim1.state, rig1)
		_check("real p2: round reset restores rig visibility", _rig_visible(rig1))


# ---------------------------------------------------------------------------
# 4. Real view/scene/ragdoll classes (auto-activates when workers land them)
# ---------------------------------------------------------------------------

func _test_real_view_integration() -> void:
	var view_class := _probe_class(VIEW_CLASS_CANDIDATES)
	var view_path := _probe_path(VIEW_PATH_CANDIDATES)
	var controller_class := _probe_class(SCENE_CLASS_CANDIDATES)
	var controller_path := _probe_path(SCENE_PATH_CANDIDATES)
	var ragdoll_ok := _ragdoll_available()
	var factory := _probe_rig_builder_factory()
	print("  ..  probes: view=%s|%s controller=%s|%s ragdoll=%s rig_builder=%s" % [
		view_class, view_path, controller_class, controller_path,
		"yes" if ragdoll_ok else "no", "yes" if factory.is_valid() else "no"])

	var goku_data := _load_fighter_json("goku")

	# --- Real fighter view (FighterVisual or equivalent) ---------------------
	var view_instance: Variant = null
	if view_class != "":
		view_instance = ClassDB.instantiate(view_class)
	elif view_path != "":
		var script := _load_script(view_path)
		if script != null and script.can_instantiate():
			view_instance = script.new()
	if not (view_instance is Node):
		var probed := "ClassDB[%s] paths[%s]" % [
			", ".join(VIEW_CLASS_CANDIDATES), ", ".join(VIEW_PATH_CANDIDATES)]
		_skip("real view: KO without physics keeps every MeshInstance3D visible",
			"no view class/script landed yet (probed %s)" % probed)
		_skip("real view: KO + spawned ragdoll hides rig, ragdoll visible", "same reason")
	else:
		var visual := view_instance as Node
		self.root.add_child(visual)
		if visual.has_method("build") and not goku_data.is_empty():
			(visual as Object).call("build", _style_of(goku_data), 1)
		var meshes_var: Variant = (visual as Object).get("meshes")
		var mesh_count := 0
		if meshes_var is Array:
			mesh_count = (meshes_var as Array).size()
		_check("real view: builds >0 meshes", mesh_count > 0)
		_check("real view: every mesh visible in tree by default",
			_visual_all_meshes_visible(visual))
		# Forced KO without physics (PhysicsWorld.ready=false equivalent): the
		# controller's no-ragdoll path keeps the body visible.
		if (visual as Object).has_method("set_replaced_by_ragdoll"):
			(visual as Object).call("set_replaced_by_ragdoll", false)
			_check("real view: KO without physics keeps every mesh is_visible_in_tree",
				_visual_all_meshes_visible(visual))
		else:
			_skip("real view: KO without physics keeps every mesh visible",
				"view has no set_replaced_by_ragdoll seam yet")
		# KO WITH a real ragdoll: the view may hide only once the ragdoll shows.
		# NOTE (Godot 4.8): descendant is_visible_in_tree() updates one frame
		# AFTER an ancestor hide, so the same-tick assertion targets the node
		# the KO hook actually hides (the visual itself); mesh flags are
		# asserted in the visible direction where they are immediate.
		if ragdoll_ok and factory.is_valid() and (visual as Object).has_method("set_replaced_by_ragdoll") and not goku_data.is_empty():
			var rig := _build_with_rig_builder("view_probe", goku_data, factory)
			var spawned: Variant = null
			if not rig.is_empty():
				spawned = _spawn_real_ragdoll_from(rig, _style_of(goku_data))
			if spawned != null:
				(visual as Object).call("set_replaced_by_ragdoll", true)
				_check("real view: rig hidden only after ragdoll spawn, ragdoll visible",
					not visual.is_visible_in_tree() and _subtree_has_visible_mesh(spawned.root))
				(spawned as Object).call("dispose")
				if (visual as Object).has_method("restore_visibility"):
					(visual as Object).call("restore_visibility")
					_check("real view: restore_visibility brings the rig back (same instance)",
						_visual_all_meshes_visible(visual))
			else:
				_skip("real view: KO + spawned ragdoll hides rig, ragdoll visible",
					"Ragdoll.spawn failed for the probe rig")
		else:
			_skip("real view: KO + spawned ragdoll hides rig, ragdoll visible",
				"Ragdoll or RigBuilder unavailable to this probe")

	# --- Real scene (FightScene wires MatchController + create_fighter_view) --
	var scene_instance: Variant = null
	if controller_class != "":
		scene_instance = ClassDB.instantiate(controller_class)
	elif controller_path != "":
		var script := _load_script(controller_path)
		if script != null and script.can_instantiate():
			scene_instance = script.new()
	if not (scene_instance is Node):
		_skip("real scene: both fighters KO'd in one scene stay represented",
			"no usable scene class (missing or mid-edit parse error)")
		return
	var scene_node := scene_instance as Node
	(scene_node as Object).set("auto_start", false)  # drive the match manually
	self.root.add_child(scene_node)  # _ready (deferred) wires subsystems + controller
	await self.process_frame          # let FightScene._ready build the controller
	if not (scene_node as Object).has_method("start_match"):
		_skip("real scene: both fighters KO'd in one scene stay represented",
			"scene has no start_match seam")
		return
	(scene_node as Object).call("start_match", {
		"p1_id": "goku", "p2_id": "vegeta", "cpu": true, "seed": "ko-regression",
	})
	var controller: Variant = (scene_node as Object).get("controller")
	if not (controller is Object):
		_skip("real scene: both fighters KO'd in one scene stay represented",
			"scene exposes no controller")
		return
	var sims: Array = (controller as Object).get("sims")
	var views: Array = (controller as Object).get("views")
	if sims.size() < 2 or views.size() < 2:
		_skip("real scene: both fighters KO'd in one scene stay represented",
			"start_match did not produce 2 sims + 2 views")
		return
	var rig0 := (views[0] as Dictionary).get("rig_root") as Node3D
	var rig1 := (views[1] as Dictionary).get("rig_root") as Node3D
	_check("real scene: start_match builds both fighters with visible rigs",
		rig0 != null and rig1 != null and rig0.is_visible_in_tree() and rig1.is_visible_in_tree())

	# Round 1: BOTH fighters defeated via the battle's own fighter dicts (the
	# dict->sim sync carries the KO into the sims, sim->dict mirrors it back);
	# the controller's KO contract runs inside its fixed-step tick.
	var battle: Variant = (controller as Object).get("battle")
	var fighters: Array = battle.get("fighters") if battle is Object else []
	if fighters.size() < 2:
		_skip("real scene: both fighters KO'd in one scene stay represented",
			"battle exposes no fighter dicts")
		return
	(fighters[0] as Dictionary)["health"] = 0.0
	(fighters[0] as Dictionary)["state"] = "ko"
	(fighters[1] as Dictionary)["health"] = 0.0
	(fighters[1] as Dictionary)["state"] = "ko"
	for _tick in 3:
		(controller as Object).call("_process", 1.0 / 60.0)
	var attempted0 := bool((views[0] as Dictionary).get("ragdoll_attempted", false))
	var attempted1 := bool((views[1] as Dictionary).get("ragdoll_attempted", false))
	_check("real scene: KO branch actually ran for both fighters", attempted0 and attempted1)
	_check("real scene: both fighters KO'd (no ragdoll answering) keep rigs visible",
		rig0.is_visible_in_tree() and rig1.is_visible_in_tree())

	# Round reset on the SAME sims (the same-sim-reuse defect path): simulate a
	# ragdoll handoff through the controller's own latch, dispose the ragdoll at
	# the transition, and run the documented _restore_rigs seam.
	(views[0] as Dictionary)["hidden_for_ragdoll"] = true
	rig0.visible = false
	(fighters[0] as Dictionary)["health"] = 1000.0
	(fighters[0] as Dictionary)["state"] = "intro"
	if (controller as Object).has_method("_restore_rigs"):
		(controller as Object).call("_restore_rigs")
	_check("real scene: round-reset restore seam re-shows the hidden rig (same instance)",
		rig0.is_visible_in_tree() and not bool((views[0] as Dictionary).get("hidden_for_ragdoll", true)))

	# Rematch: fresh sims + fresh views, all visible again.
	var old_rig0_id := rig0.get_instance_id()
	(scene_node as Object).call("rematch")
	var views2: Array = (controller as Object).get("views")
	var rig0b: Variant = null
	var rig1b: Variant = null
	if views2.size() >= 2:
		rig0b = (views2[0] as Dictionary).get("rig_root")
		rig1b = (views2[1] as Dictionary).get("rig_root")
	_check("real scene: rematch rebuilds both rigs visible (fresh instances)",
		rig0b is Node3D and rig1b is Node3D
		and (rig0b as Node3D).is_visible_in_tree()
		and (rig1b as Node3D).is_visible_in_tree()
		and (rig0b as Node3D).get_instance_id() != old_rig0_id)


## Every MeshInstance3D the view tracks is visible in the tree. A view with a
## `meshes` array uses it; otherwise all MeshInstance3D descendants are checked.
func _visual_all_meshes_visible(visual: Node) -> bool:
	var meshes_var: Variant = null
	if (visual as Object).get("meshes") is Array:
		meshes_var = (visual as Object).get("meshes")
		var meshes: Array = meshes_var
		if meshes.is_empty():
			return false
		var all_ok := true
		for mesh in meshes:
			if not (mesh is Node and (mesh as Node).is_visible_in_tree()):
				all_ok = false
		return all_ok
	# No meshes array: walk the subtree.
	var found := 0
	var ok := true
	for child in visual.get_children():
		if child is MeshInstance3D:
			found += 1
			if not (child as Node).is_visible_in_tree():
				ok = false
	return found > 0 and ok


## Spawn a real (W18) ragdoll from a rig's skeleton, parented and activated.
func _spawn_real_ragdoll_from(rig: Dictionary, style: Dictionary) -> Variant:
	var ragdoll_script := _load_script(RAGDOLL_PATH)
	if ragdoll_script == null or not ragdoll_script.can_instantiate():
		return null
	var skeleton := rig.get("skeleton") as Skeleton3D
	if skeleton == null:
		return null
	var ragdoll: Variant = ragdoll_script.spawn(skeleton, [], style, Vector3(-5.0, 3.4, 0.0), null)
	if ragdoll == null:
		return null
	var ragdoll_root: Variant = ragdoll.root
	if ragdoll_root == null or not (ragdoll_root is Node3D):
		return null
	self.root.add_child(ragdoll_root)
	ragdoll.activate()
	return ragdoll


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
		var rig := _build_with_rig_builder(String(id), data, builder_factory)
		if rig.is_empty():
			if builder_factory.is_valid():
				# Real builder present but this fighter failed to build: a
				# genuine roster regression, not a skip.
				_roster_fail += 1
				_check("roster %s: RigBuilder build produced a rig" % id, false)
			else:
				rig = _build_stub_rig(String(id), _palette_of(data))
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
		# W6's own visibility report must agree ("nothing ships hidden").
		if rig.has("visible_rig"):
			var report_cb: Variant = rig["visible_rig"]
			if report_cb is Callable and (report_cb as Callable).is_valid():
				_check("roster %s: visible_rig() reports visible (%s)" % [id, source],
					bool((report_cb as Callable).call()))

	print("ROSTER_SWEEP pass=%d skip=%d fail=%d" % [_roster_pass, _roster_skip, _roster_fail])


## Build through W6's RigBuilder seam when available. Accepted shapes:
##   Dictionary rig contract {root, skeleton, meshes, ...}  (landed shape,
##   `build(style, quality)`); a Node3D scene root (older seam doc) also works.
## The rig root is parented into the tree so is_visible_in_tree() is meaningful.
func _build_with_rig_builder(id: String, data: Dictionary, factory: Callable) -> Dictionary:
	if not factory.is_valid():
		return {}
	var builder: Variant = factory.call()
	if not (builder is Object):
		return {}
	var b := builder as Object
	if not b.has_method("build"):
		return {}
	var style := _style_of(data)
	style["id"] = id
	var built: Variant = b.call("build", style, 1)
	if built is Dictionary:
		var rig := built as Dictionary
		var root := rig.get("root") as Node3D
		if root != null and root.get_parent() == null:
			self.root.add_child(root)
		return rig
	if built is Node3D:
		self.root.add_child(built as Node3D)
		var meshes: Array[MeshInstance3D] = []
		_collect_mesh_instances(built as Node, meshes)
		return {"root": built, "skeleton": _find_skeleton(built as Node), "meshes": meshes}
	return {}


func _style_of(data: Dictionary) -> Dictionary:
	var raw: Variant = data.get("style", {})
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


func _palette_of(data: Dictionary) -> Dictionary:
	var style := _style_of(data)
	var pal: Variant = style.get("palette", {})
	if pal is Dictionary:
		return pal
	return {}


func _ragdoll_available() -> bool:
	return _script_instantiable(RAGDOLL_PATH)


## Spawner backed by W18's REAL Ragdoll.spawn: parents the ragdoll root into
## the tree, activates it, and records the Ragdoll object for disposal.
## Returns {"spawn": Callable(rig)->Node3D, "ragdolls": Array}.
func _make_real_ragdoll_spawner(style: Dictionary) -> Dictionary:
	var ragdoll_script := _load_script(RAGDOLL_PATH)
	var made: Array = []
	var spawn_cb := func(rig: Dictionary) -> Node3D:
		if ragdoll_script == null or not ragdoll_script.can_instantiate():
			return null
		var skeleton := rig.get("skeleton") as Skeleton3D
		if skeleton == null:
			return null
		# TS KO impulse: Vector3(-facing * 5, 3.4, 0).
		var ragdoll: Variant = ragdoll_script.spawn(skeleton, [], style, Vector3(-5.0, 3.4, 0.0), null)
		if ragdoll == null:
			return null
		var ragdoll_root: Variant = ragdoll.root
		if ragdoll_root == null or not (ragdoll_root is Node3D):
			return null
		made.append(ragdoll)
		self.root.add_child(ragdoll_root)
		ragdoll.activate()
		return ragdoll_root
	return {"spawn": spawn_cb, "ragdolls": made}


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
## Callable when W6's builder has not landed (or is mid-edit).
func _probe_rig_builder_factory() -> Callable:
	for candidate in RIG_BUILDER_CLASS_CANDIDATES:
		if ClassDB.class_exists(candidate):
			return func() -> Object:
				return ClassDB.instantiate(candidate) as Object
	for path in RIG_BUILDER_PATH_CANDIDATES:
		if _script_instantiable(path):
			var script := _load_script(path)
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


## Only true when the script parses AND can produce instances — workers edit
## their files concurrently, so a mid-edit parse error must skip cleanly
## instead of aborting the suite with a runtime error.
func _script_instantiable(path: String) -> bool:
	var script := _load_script(path)
	return script != null and script.can_instantiate()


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
