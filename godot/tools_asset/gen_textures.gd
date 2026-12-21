# =============================================================================
# gen_textures.gd — Procedural theme texture generator (Godot-native path)
# =============================================================================
# Generates the original, procedural theme textures shipped in
# godot/assets/textures/ as 8-bit PNGs at 256x256. Run WITHOUT opening the
# editor or triggering the import pipeline:
#
#   godot --headless -s tools_asset/gen_textures.gd [--out assets/textures]
#
# PARITY NOTE: tools_asset/gen_textures.py generates the same five textures
# with Pillow (used when a Godot binary is unavailable). Both are
# deterministic; if one changes, regenerate both sets or update parity notes
# in godot/docs/ATTRIBUTION_GODOT.md. All output is original work — no
# external downloads, no attribution rows required beyond provenance below.
#
# Provenance: godot/tools_asset/gen_textures.py (Python/Pillow reference),
# this file (Godot Image API equivalent). See ASSET_BUDGET.md for size rules.
# =============================================================================
extends SceneTree

const SIZE := 256

## Usage: godot --headless -s tools_asset/gen_textures.gd -- --out <dir>
func _init() -> void:
	var out_dir := "res://assets/textures"
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i != -1 and i + 1 < args.size():
		out_dir = args[i + 1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))

	_save(_ink_paper_grain(), "ink_paper_grain.png", out_dir)
	_save(_halftone_dots(), "halftone_dots.png", out_dir)
	_save(_cloud_gradient(), "cloud_gradient.png", out_dir)
	_save(_radial_glow(), "radial_glow.png", out_dir)
	_save(_ground_crack(), "ground_crack.png", out_dir)
	print("gen_textures: wrote 5 textures to %s" % out_dir)
	quit(0)


func _save(img: Image, name: String, out_dir: String) -> void:
	var path := out_dir.path_join(name)
	var err := img.save_png(ProjectSettings.globalize_path(path))
	if err != OK:
		push_error("gen_textures: failed to save %s (%s)" % [path, error_string(err)])
		quit(1)


# --- ink_paper_grain.png: off-white sumi-e paper, fiber grain + mottling ----
func _ink_paper_grain() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	img.fill(Color8(236, 236, 236))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1947
	# Fiber streaks.
	for _k in range(2600):
		var x := rng.randi_range(0, SIZE - 1)
		var y := rng.randi_range(0, SIZE - 1)
		var dy := [-1, 0, 1][rng.randi_range(0, 2)]
		var shade := Color8(rng.randi_range(214, 230), 0, 0)
		for s in range(rng.randi_range(2, 7)):
			var xx := x + s
			var yy := y + s * dy
			if xx >= 0 and xx < SIZE and yy >= 0 and yy < SIZE:
				img.set_pixel(xx, yy, Color(shade.r, shade.r, shade.r))
	# Coarse mottling.
	for _k in range(240):
		var cx := rng.randi_range(0, SIZE - 1)
		var cy := rng.randi_range(0, SIZE - 1)
		var r := rng.randi_range(4, 18)
		var shade2 := rng.randi_range(226, 242) / 255.0
		for yy in range(maxi(0, cy - r), mini(SIZE, cy + r)):
			var span := int(sqrt(maxf(0.0, float(r * r - (yy - cy) * (yy - cy)))))
			for xx in range(maxi(0, cx - span), mini(SIZE, cx + span)):
				var p := img.get_pixel(xx, yy)
				img.set_pixel(xx, yy, Color(minf(p.r, shade2), minf(p.g, shade2), minf(p.b, shade2)))
	return img


# --- halftone_dots.png: 45-degree manga screen, black dots on transparent ---
func _halftone_dots() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var pitch := 8.0
	var radius := 2.4
	var diag := deg_to_rad(45.0)
	var cos_d := cos(diag)
	var sin_d := sin(diag)
	# Range covers tile corners after rotation (corner distance SIZE*sqrt(2)/2).
	var n := int(SIZE * 0.75 / pitch) + 2
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var gx := i * pitch
			var gy := j * pitch
			var cx := gx * cos_d - gy * sin_d + SIZE / 2.0
			var cy := gx * sin_d + gy * cos_d + SIZE / 2.0
			var scale := 1.0 - 0.65 * (float(i + n) / (2.0 * n))
			var r := radius * scale
			# Fade dot size across the lattice for a gradient screen.
			for yy in range(maxi(0, int(cy - r) - 1), mini(SIZE, int(cy + r) + 2)):
				for xx in range(maxi(0, int(cx - r) - 1), mini(SIZE, int(cx + r) + 2)):
					var d := Vector2(xx - cx, yy - cy).length()
					var cov := clampf(r - d, 0.0, 1.0)
					if cov > 0.0:
						var a := int(255.0 * cov)
						if a > int(img.get_pixel(xx, yy).a * 255.0):
							img.set_pixel(xx, yy, Color8(16, 16, 20, a))
	return img


# --- cloud_gradient.png: vertical sky gradient, tileable wisps (X axis) -----
func _cloud_gradient() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var top := Color8(188, 214, 236)
	var mid := Color8(226, 238, 246)
	var bottom := Color8(248, 250, 252)
	for y in range(SIZE):
		var t := float(y) / float(SIZE - 1)
		var c: Color
		if t < 0.55:
			c = top.lerp(mid, t / 0.55)
		else:
			c = mid.lerp(bottom, (t - 0.55) / 0.45)
		for x in range(SIZE):
			img.set_pixel(x, y, c)
	# Tileable horizontal wisps (integer wavelengths in X).
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	for _k in range(26):
		var base_y := rng.randi_range(40, 220)
		var amp := rng.randi_range(2, 6)
		var wl: int = [SIZE, SIZE / 2, SIZE / 4][rng.randi_range(0, 2)]
		var phase := rng.randf_range(0.0, TAU)
		var bright := rng.randi_range(6, 14)
		for x in range(SIZE):
			var yy := int(base_y + amp * sin(TAU * float(x) / float(wl) + phase))
			if yy >= 0 and yy < SIZE:
				var p := img.get_pixel(x, yy)
				img.set_pixel(x, yy, Color8(mini(255, int(p.r * 255.0) + bright),
					mini(255, int(p.g * 255.0) + bright), mini(255, int(p.b * 255.0) + bright)))
	return img


# --- radial_glow.png: warm-white radial glow on transparent (additive) ------
func _radial_glow() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := (SIZE - 1) / 2.0
	for y in range(SIZE):
		for x in range(SIZE):
			var d := Vector2(x - c, y - c).length() / c
			if d >= 1.0:
				continue
			var a := pow(1.0 - d, 2.4)
			img.set_pixel(x, y, Color(1.0, clampf(236.0 / 255.0 + 19.0 / 255.0 * (1.0 - d), 0.0, 1.0),
				224.0 / 255.0, clampf(a, 0.0, 1.0)))
	return img


# --- ground_crack.png: branching fissure decal on transparent ---------------
func _ground_crack() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var c := SIZE / 2.0

	var paint := func(x: float, y: float, r: float, a: int) -> void:
		for yy in range(int(y - r) - 1, int(y + r) + 2):
			for xx in range(int(x - r) - 1, int(x + r) + 2):
				if xx >= 0 and xx < SIZE and yy >= 0 and yy < SIZE:
					var d := Vector2(xx - x, yy - y).length()
					var cov := clampf(r - d, 0.0, 1.0)
					var alpha := int(a * cov)
					if alpha > int(img.get_pixel(xx, yy).a * 255.0):
						img.set_pixel(xx, yy, Color8(24, 22, 26, alpha))

	# GDScript lambdas cannot self-reference, so branching fissures use an
	# explicit stack instead of recursion. Frames: [x, y, angle, length, width, depth].
	var paint_fn := paint
	var stack: Array = []
	# Impact core.
	paint.call(c, c, 9.0, 235)
	# Seed radial fissures as stack frames: [x, y, angle, length, width, depth].
	for k in range(9):
		var angle := TAU * k / 9.0 + rng.randf_range(-0.15, 0.15)
		stack.append([c, c, angle, rng.randi_range(70, 108), rng.randf_range(1.6, 2.6), 2])
	while not stack.is_empty():
		var f: Array = stack.pop_back()
		var x: float = f[0]
		var y: float = f[1]
		var angle: float = f[2]
		var length: int = f[3]
		var width: float = f[4]
		var depth: int = f[5]
		for s in range(length):
			var t := float(s) / maxf(1.0, float(length - 1))
			x += cos(angle)
			y += sin(angle)
			paint_fn.call(x, y, width * (1.0 - 0.75 * t), 235)
			if depth > 0 and rng.randf() < 0.035:
				var branch := angle + (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.5, 1.1)
				stack.append([x, y, branch, int(length * rng.randf_range(0.3, 0.55)), maxf(0.8, width * 0.6), depth - 1])
			angle += rng.randf_range(-0.12, 0.12)
	# Faint dust halo.
	for _k in range(420):
		var x2 := rng.randf_range(0.0, float(SIZE))
		var y2 := rng.randf_range(0.0, float(SIZE))
		if Vector2(x2 - c, y2 - c).length() < 118.0 and rng.randf() < 0.5:
			paint_fn.call(x2, y2, rng.randf_range(0.5, 1.4), 46)
	return img
