class_name IconsGen
extends SceneTree
## W42 — Procedural icon generator for the Godot 4.8 rebuild.
##
## Run headless:
##   godot --headless --path godot -s scripts/ui_ext/icons_gen.gd
##
## Draws the shared fighting-game HUD icon set into PNGs (transparent
## background, 2px-class dark outline, gold/ember palette) plus a packed
## atlas + JSON frame map. Pure Image drawing — no viewport, no assets,
## fully reproducible. Shapes are authored in a 64x64 coordinate space and
## scaled, so 64px and 128px outputs share silhouette and stroke ratios.

const GOLD: Color = Color("ffcf5c")
const EMBER: Color = Color("e8541e")
const DARK: Color = Color("0d0c14")

const SIZES: Array[int] = [64, 128]
const ICON_DIR := "res://assets/icons"
const ATLAS_SIZE := 1024
const ATLAS_CELL := 128

## 8-direction dilation offsets used to fake a uniform outline around fills.
const OFFSETS: Array[Vector2] = [
	Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	Vector2(0.7071, 0.7071), Vector2(0.7071, -0.7071),
	Vector2(-0.7071, 0.7071), Vector2(-0.7071, -0.7071), Vector2.ZERO,
]

var _reg: Dictionary = {}


## Shared loader for W10/W11: loads a generated icon with a graceful fallback
## (ember square with dark border) so UI never crashes on a missing texture.
static func load_icon(icon_name: String, size: int = 64) -> Texture2D:
	var tex := load("res://assets/icons/%s_%d.png" % [icon_name, size]) as Texture2D
	if tex != null:
		return tex
	push_warning("IconsGen: missing icon '%s' (%d), using fallback square" % [icon_name, size])
	var s := maxi(size, 16)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.fill_rect(Rect2i(2, 2, s - 4, s - 4), Color("0d0c14"))
	img.fill_rect(Rect2i(4, 4, s - 8, s - 8), Color("e8541e"))
	return ImageTexture.create_from_image(img)


func _initialize() -> void:
	_register()
	var dir := ProjectSettings.globalize_path(ICON_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var made: Array[String] = []
	for icon_name: String in _reg:
		for s in SIZES:
			var img := _canvas(s)
			_reg[icon_name].call(img, s)
			var path := "%s/%s_%d.png" % [dir, icon_name, s]
			var err := img.save_png(path)
			if err != OK:
				push_error("IconsGen: failed %s (%s)" % [path, error_string(err)])
			else:
				made.append(path)
	var atlas := make_atlas()
	print("IconsGen: wrote %d PNGs (%d icons x %s sizes)" % [made.size(), _reg.size(), str(SIZES)])
	print("IconsGen: atlas %dx%d + atlas.json (%d frames)" % [
		atlas["size"][0], atlas["size"][1], (atlas["icons"] as Dictionary).size()])
	quit(0)


## Packs every 128px icon into a grid atlas (1024x1024, 8 columns) and writes
## godot/assets/icons/atlas.json. Returns the frame map for tests/tools.
func make_atlas() -> Dictionary:
	var dir := ProjectSettings.globalize_path(ICON_DIR)
	var atlas := Image.create(ATLAS_SIZE, ATLAS_SIZE, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var frames: Dictionary = {}
	var names: Array = _reg.keys()
	names.sort()
	var cols := ATLAS_SIZE / ATLAS_CELL
	for i in names.size():
		var icon_name: String = names[i]
		var cell := Vector2i(i % cols, i / cols)
		var img := _canvas(ATLAS_CELL)
		_reg[icon_name].call(img, ATLAS_CELL)
		var dst := cell * ATLAS_CELL
		atlas.blit_rect(img, Rect2i(0, 0, ATLAS_CELL, ATLAS_CELL), dst)
		frames[icon_name] = {
			"x": dst.x, "y": dst.y, "w": ATLAS_CELL, "h": ATLAS_CELL,
		}
	atlas.save_png(dir + "/atlas.png")
	var doc := {
		"image": "atlas.png",
		"size": [ATLAS_SIZE, ATLAS_SIZE],
		"cell": ATLAS_CELL,
		"columns": cols,
		"icons": frames,
	}
	var f := FileAccess.open(dir + "/atlas.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(doc, "\t"))
	f.close()
	return doc


# ---------------------------------------------------------------- registry --

func _register() -> void:
	_reg = {
		# actions
		"light": _ic_light, "heavy": _ic_heavy,
		"special1": _ic_special1, "special2": _ic_special2,
		"special3": _ic_special3, "special4": _ic_special4,
		"ultimate": _ic_ultimate, "transform": _ic_transform,
		"block": _ic_block, "dash": _ic_dash, "jump": _ic_jump,
		"charge": _ic_charge, "pause": _ic_pause,
		# systems
		"mastery_star": _ic_mastery_star, "xp_bar": _ic_xp_bar,
		"currency": _ic_currency, "unlock_lock": _ic_unlock_lock,
		"form_orb": _ic_form_orb, "upgrade_chevron_up": _ic_upgrade_chevron_up,
		"challenge_scroll": _ic_challenge_scroll, "trophy": _ic_trophy,
		# ui
		"arrow_left": _ic_arrow_left, "arrow_right": _ic_arrow_right,
		"arrow_up": _ic_arrow_up, "arrow_down": _ic_arrow_down,
		"confirm": _ic_confirm, "back": _ic_back,
		"settings_gear": _ic_settings_gear, "fullscreen": _ic_fullscreen,
		"touch_toggle": _ic_touch_toggle, "sound_on": _ic_sound_on,
		"sound_off": _ic_sound_off,
	}


# ---------------------------------------------------------------- helpers ---
# Pure-GDScript rasterizer on Image (headless-safe, deterministic; Image has
# no vector draw API in 4.8 and viewports render nothing under --headless).

func _canvas(s: int) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


func _shift(pts: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = pts[i] + off
	return out


## Scales a 64-space point list to the target canvas.
func _scale(pts: PackedVector2Array, k: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = pts[i] * k
	return out


## Source-over blend of an opaque color with coverage a.
func _blend(img: Image, x: int, y: int, c: Color, a: float) -> void:
	if a <= 0.0:
		return
	a = minf(a, 1.0)
	var dst := img.get_pixel(x, y)
	var na := a + dst.a * (1.0 - a)
	if na <= 0.0:
		return
	var d := dst.a * (1.0 - a)
	img.set_pixel(x, y, Color(
		(c.r * a + dst.r * d) / na,
		(c.g * a + dst.g * d) / na,
		(c.b * a + dst.b * d) / na,
		na))


func _bbox(pts: PackedVector2Array) -> Rect2i:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2i(lo, hi - lo).grow(1)


func _inside(pts: PackedVector2Array, p: Vector2) -> bool:
	var inside := false
	var j := pts.size() - 1
	for i in pts.size():
		var pi: Vector2 = pts[i]
		var pj: Vector2 = pts[j]
		if (pi.y > p.y) != (pj.y > p.y):
			var xint: float = (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y) + pi.x
			if p.x < xint:
				inside = not inside
		j = i
	return inside


func _fill_poly(img: Image, pts: PackedVector2Array, c: Color) -> void:
	var box := _bbox(pts)
	var sub: Array[float] = [0.25, 0.75]
	for y in range(maxi(box.position.y, 0), mini(box.end.y, img.get_height())):
		for x in range(maxi(box.position.x, 0), mini(box.end.x, img.get_width())):
			var cov := 0.0
			for dy in sub:
				for dx in sub:
					if _inside(pts, Vector2(x + dx, y + dy)):
						cov += 0.25
			if cov > 0.0:
				_blend(img, x, y, c, cov)


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Thick line with AA coverage falloff.
func _stroke_line(img: Image, a: Vector2, b: Vector2, w: float, c: Color) -> void:
	var half := w * 0.5
	var lo := a.min(b) - Vector2.ONE * (half + 1.0)
	var hi := a.max(b) + Vector2.ONE * (half + 1.0)
	var box := Rect2i(lo, hi - lo).grow(1)
	for y in range(maxi(box.position.y, 0), mini(box.end.y, img.get_height())):
		for x in range(maxi(box.position.x, 0), mini(box.end.x, img.get_width())):
			var cov: float = clampf(half + 0.5 - _seg_dist(Vector2(x + 0.5, y + 0.5), a, b), 0.0, 1.0)
			if cov > 0.0:
				_blend(img, x, y, c, cov)


## Annulus stroke (arc) with angular window [from, to] in radians.
func _stroke_ring(img: Image, center: Vector2, r: float, w: float, c: Color,
		from := 0.0, to := TAU) -> void:
	var half := w * 0.5
	var pad := r + half + 1.0
	var box := Rect2i(center - Vector2.ONE * pad, Vector2.ONE * pad * 2.0).grow(1)
	for y in range(maxi(box.position.y, 0), mini(box.end.y, img.get_height())):
		for x in range(maxi(box.position.x, 0), mini(box.end.x, img.get_width())):
			var d := Vector2(x + 0.5, y + 0.5) - center
			var dist := d.length()
			var cov: float = clampf(half + 0.5 - absf(dist - r), 0.0, 1.0)
			if cov <= 0.0:
				continue
			if to - from < TAU - 0.001:
				var ang := atan2(d.y, d.x)
				while ang < from:
					ang += TAU
				if ang > to:
					cov *= clampf(1.0 - (ang - to), 0.0, 1.0)
			if cov > 0.0:
				_blend(img, x, y, c, cov)


func _dot(img: Image, center: Vector2, r: float, c: Color) -> void:
	var pad := r + 1.0
	var box := Rect2i(center - Vector2.ONE * pad, Vector2.ONE * pad * 2.0).grow(1)
	for y in range(maxi(box.position.y, 0), mini(box.end.y, img.get_height())):
		for x in range(maxi(box.position.x, 0), mini(box.end.x, img.get_width())):
			var cov: float = clampf(r + 0.5 - Vector2(x + 0.5, y + 0.5).distance_to(center), 0.0, 1.0)
			if cov > 0.0:
				_blend(img, x, y, c, cov)


## Filled polygon with dark outline (dilated copies underneath).
func _poly(img: Image, pts: PackedVector2Array, fill: Color, ow: float) -> void:
	if ow > 0.0:
		for off in OFFSETS:
			_fill_poly(img, _shift(pts, off * ow), DARK)
	_fill_poly(img, pts, fill)


func _line(img: Image, a: Vector2, b: Vector2, w: float, c: Color, ow: float) -> void:
	if ow > 0.0:
		_stroke_line(img, a, b, w + ow * 2.0, DARK)
	_stroke_line(img, a, b, w, c)


func _pline(img: Image, pts: PackedVector2Array, w: float, c: Color, ow: float) -> void:
	if ow > 0.0:
		for i in pts.size() - 1:
			_stroke_line(img, pts[i], pts[i + 1], w + ow * 2.0, DARK)
	for i in pts.size() - 1:
		_stroke_line(img, pts[i], pts[i + 1], w, c)


func _ring(img: Image, center: Vector2, r: float, w: float, c: Color, ow: float,
		from := 0.0, to := TAU, _seg := 48) -> void:
	if ow > 0.0:
		_stroke_ring(img, center, r, w + ow * 2.0, DARK, from, to)
	_stroke_ring(img, center, r, w, c, from, to)


func _dot_o(img: Image, center: Vector2, r: float, c: Color, ow: float) -> void:
	if ow > 0.0:
		_dot(img, center, r + ow, DARK)
	_dot(img, center, r, c)


func _star(center: Vector2, big: float, small: float, points: int, rot: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in points * 2:
		var r := big if i % 2 == 0 else small
		var a := rot + TAU * float(i) / float(points * 2)
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	return pts


## Per-spike triangle for sunbursts / bursts.
func _spikes(center: Vector2, r_inner: float, r_outer: float, count: int, half: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for i in count:
		var a := TAU * float(i) / float(count)
		var tip := center + Vector2(cos(a), sin(a)) * r_outer
		var b1 := center + Vector2(cos(a - half), sin(a - half)) * r_inner
		var b2 := center + Vector2(cos(a + half), sin(a + half)) * r_inner
		out.append(PackedVector2Array([b1, tip, b2]))
	return out


# ----------------------------------------------------------------- actions --

## Light: quick short sword with speed tick — fast jab read.
func _ic_light(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_line(img, Vector2(20, 34) * k, Vector2(14, 34) * k, sw * 0.7, EMBER, ow) # speed tick
	_line(img, Vector2(16, 48) * k, Vector2(44, 20) * k, sw, GOLD, ow) # blade
	_line(img, Vector2(37, 13) * k, Vector2(51, 27) * k, sw * 0.8, GOLD, ow) # guard
	_line(img, Vector2(13, 51) * k, Vector2(19, 45) * k, sw * 0.8, EMBER, ow) # grip


## Heavy: axe — big committed swing.
func _ic_heavy(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_line(img, Vector2(16, 52) * k, Vector2(44, 20) * k, sw, GOLD, ow) # shaft
	_poly(img, _scale(PackedVector2Array([
		Vector2(30, 10), Vector2(54, 18), Vector2(52, 34), Vector2(38, 26),
	]), k), EMBER, ow) # axe head


## Special 1: lightning bolt.
func _ic_special1(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _scale(PackedVector2Array([
		Vector2(37, 6), Vector2(19, 34), Vector2(29, 34), Vector2(23, 58),
		Vector2(45, 27), Vector2(34, 27),
	]), k), GOLD, ow)


## Special 2: flame.
func _ic_special2(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _scale(PackedVector2Array([
		Vector2(32, 6), Vector2(42, 20), Vector2(48, 30), Vector2(46, 44),
		Vector2(32, 56), Vector2(18, 44), Vector2(16, 30), Vector2(24, 20),
	]), k), GOLD, ow)
	_poly(img, _scale(PackedVector2Array([
		Vector2(32, 30), Vector2(38, 40), Vector2(32, 50), Vector2(26, 40),
	]), k), EMBER, ow)


## Special 3: four-point burst (spark).
func _ic_special3(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _star(Vector2(32, 32) * k, 26 * k, 8 * k, 4, 0.0), GOLD, ow)
	_dot_o(img, Vector2(32, 32) * k, 5 * k, EMBER, ow)


## Special 4: three-projectile fan.
func _ic_special4(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	var origin := Vector2(32, 54) * k
	for tip in [Vector2(14, 20), Vector2(32, 12), Vector2(50, 20)]:
		var t := Vector2(tip) * k
		_line(img, origin, t, sw * 0.8, GOLD, ow)
		_dot_o(img, t, sw * 0.9, EMBER, ow)


## Ultimate: sunburst — big center mass, radiating spikes.
func _ic_ultimate(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	for sp in _spikes(Vector2(32, 32) * k, 12 * k, 29 * k, 8, 0.24):
		_poly(img, sp, EMBER, ow)
	_dot_o(img, Vector2(32, 32) * k, 12 * k, GOLD, ow)


## Transform: cycle arrows — form/mode change.
func _ic_transform(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	var c := Vector2(32, 32) * k
	var r := 17.0 * k
	_ring(img, c, r, sw, GOLD, ow, -2.6, -0.5)
	_ring(img, c, r, sw, EMBER, ow, 0.55, 2.65)
	# Arrowheads at both arc ends, tangential.
	var a1 := -0.5
	var tip1 := c + Vector2(cos(a1), sin(a1)) * (r + 6.0 * k)
	_poly(img, PackedVector2Array([
		tip1,
		c + Vector2(cos(a1 - 0.5), sin(a1 - 0.5)) * (r - 4.0 * k),
		c + Vector2(cos(a1 + 0.55), sin(a1 + 0.55)) * (r - 2.0 * k),
	]), GOLD, ow)
	var a2 := 2.65
	var tip2 := c + Vector2(cos(a2), sin(a2)) * (r + 6.0 * k)
	_poly(img, PackedVector2Array([
		tip2,
		c + Vector2(cos(a2 + 0.5), sin(a2 + 0.5)) * (r - 4.0 * k),
		c + Vector2(cos(a2 - 0.55), sin(a2 - 0.55)) * (r - 2.0 * k),
	]), EMBER, ow)


## Block: shield with inner chevron.
func _ic_block(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _scale(PackedVector2Array([
		Vector2(32, 7), Vector2(49, 13), Vector2(49, 30), Vector2(32, 56),
		Vector2(15, 30), Vector2(15, 13),
	]), k), GOLD, ow)
	_pline(img, _scale(PackedVector2Array([
		Vector2(24, 26), Vector2(32, 35), Vector2(40, 26),
	]), k), sw * 0.8, EMBER, ow)


## Dash: right-pointing speed chevrons.
func _ic_dash(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	for x in [10, 24, 38]:
		var col := GOLD if x < 38 else EMBER
		_pline(img, _scale(PackedVector2Array([
			Vector2(x, 18), Vector2(x + 13, 32), Vector2(x, 46),
		]), k), sw, col, ow)


## Jump: up chevron over a ground line.
func _ic_jump(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(16, 38), Vector2(32, 20), Vector2(48, 38)]), k), sw, GOLD, ow)
	_line(img, Vector2(18, 52) * k, Vector2(46, 52) * k, sw, EMBER, ow)


## Charge: gathering energy — ring, core, inward ticks.
func _ic_charge(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	var c := Vector2(32, 34) * k
	_dot_o(img, c, 8 * k, EMBER, ow)
	_ring(img, c, 15 * k, sw, GOLD, ow)
	for i in 7:
		# Fan strictly across the top half (-150° .. -30°, y-down coords).
		var a: float = lerpf(-PI * 5.0 / 6.0, -PI / 6.0, float(i) / 6.0)
		_line(img, c + Vector2(cos(a), sin(a)) * 19.0 * k,
			c + Vector2(cos(a), sin(a)) * 26.0 * k, sw * 0.7, GOLD, ow)


## Pause: two bars.
func _ic_pause(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	for x in [20, 36]:
		var r := Rect2(Vector2(x, 15) * k, Vector2(9, 34) * k)
		img.fill_rect(Rect2i(Rect2(r.position, r.size).grow(ow)), DARK)
		img.fill_rect(Rect2i(r), GOLD)


# ----------------------------------------------------------------- systems --

## Mastery: five-point star.
func _ic_mastery_star(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _star(Vector2(32, 34) * k, 26 * k, 10.5 * k, 5, -PI / 2.0), GOLD, ow)


## XP: meter bar with ember fill.
func _ic_xp_bar(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	var frame := Rect2(Vector2(6, 23) * k, Vector2(52, 18) * k)
	img.fill_rect(Rect2i(Rect2(frame.position, frame.size).grow(ow)), DARK)
	img.fill_rect(Rect2i(frame), GOLD)
	var fill := Rect2(Vector2(9, 26) * k, Vector2(30, 12) * k)
	img.fill_rect(Rect2i(fill), EMBER)


## Currency: coin with diamond face.
func _ic_currency(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	_dot_o(img, Vector2(32, 32) * k, 22 * k, GOLD, ow)
	_poly(img, _scale(PackedVector2Array([
		Vector2(32, 19), Vector2(43, 32), Vector2(32, 45), Vector2(21, 32),
	]), k), EMBER, ow)


## Unlock: padlock.
func _ic_unlock_lock(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_ring(img, Vector2(32, 24) * k, 10 * k, sw, GOLD, ow, PI, TAU) # shackle
	var body := Rect2(Vector2(18, 27) * k, Vector2(28, 24) * k)
	img.fill_rect(Rect2i(Rect2(body.position, body.size).grow(ow)), DARK)
	img.fill_rect(Rect2i(body), GOLD)
	_dot_o(img, Vector2(32, 36) * k, 4 * k, EMBER, ow)
	_line(img, Vector2(32, 39) * k, Vector2(32, 45) * k, sw * 0.7, EMBER, ow)


## Form: orb with orbit ring.
func _ic_form_orb(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_ring(img, Vector2(32, 32) * k, 21 * k, sw * 0.7, EMBER, ow) # orbit
	_dot_o(img, Vector2(32, 32) * k, 13 * k, GOLD, ow)
	_ring(img, Vector2(32, 32) * k, 6.5 * k, sw * 0.6, DARK, 0.0, PI * 1.1, PI * 1.9) # shade


## Upgrade: double chevron up.
func _ic_upgrade_chevron_up(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(15, 36), Vector2(32, 17), Vector2(49, 36)]), k), sw, GOLD, ow)
	_pline(img, _scale(PackedVector2Array([Vector2(15, 53), Vector2(32, 34), Vector2(49, 53)]), k), sw, EMBER, ow)


## Challenge: scroll with text lines.
func _ic_challenge_scroll(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	var body := Rect2(Vector2(14, 15) * k, Vector2(36, 34) * k)
	img.fill_rect(Rect2i(Rect2(body.position, body.size).grow(ow)), DARK)
	img.fill_rect(Rect2i(body), GOLD)
	_line(img, Vector2(22, 26) * k, Vector2(42, 26) * k, sw * 0.7, EMBER, ow)
	_line(img, Vector2(22, 34) * k, Vector2(42, 34) * k, sw * 0.7, EMBER, ow)
	_line(img, Vector2(22, 42) * k, Vector2(34, 42) * k, sw * 0.7, EMBER, ow)
	# Rolled ends.
	_ring(img, Vector2(14, 32) * k, 6 * k, sw * 0.7, GOLD, ow, PI * 0.5, PI * 1.5)
	_ring(img, Vector2(50, 32) * k, 6 * k, sw * 0.7, GOLD, ow, PI * 1.5, PI * 2.5)


## Trophy: cup with handles.
func _ic_trophy(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_ring(img, Vector2(15, 20) * k, 7 * k, sw * 0.7, GOLD, ow, PI * 0.5, PI * 1.5)
	_ring(img, Vector2(49, 20) * k, 7 * k, sw * 0.7, GOLD, ow, PI * 1.5, PI * 2.5)
	_poly(img, _scale(PackedVector2Array([
		Vector2(19, 10), Vector2(45, 10), Vector2(43, 30), Vector2(32, 38),
		Vector2(21, 30),
	]), k), GOLD, ow)
	_line(img, Vector2(32, 38) * k, Vector2(32, 48) * k, sw * 0.8, GOLD, ow)
	_line(img, Vector2(22, 53) * k, Vector2(42, 53) * k, sw, EMBER, ow)


# --------------------------------------------------------------------- ui --

func _ic_arrow_right(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(23, 14), Vector2(44, 32), Vector2(23, 50)]), k), sw, GOLD, ow)


func _ic_arrow_left(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(41, 14), Vector2(20, 32), Vector2(41, 50)]), k), sw, GOLD, ow)


func _ic_arrow_up(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(14, 42), Vector2(32, 21), Vector2(50, 42)]), k), sw, GOLD, ow)


func _ic_arrow_down(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(14, 22), Vector2(32, 43), Vector2(50, 22)]), k), sw, GOLD, ow)


## Confirm: check mark.
func _ic_confirm(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_pline(img, _scale(PackedVector2Array([Vector2(13, 34), Vector2(26, 47), Vector2(51, 17)]), k), sw, GOLD, ow)


## Back: full left arrow with shaft (distinct from the chevron arrows).
func _ic_back(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_line(img, Vector2(48, 32) * k, Vector2(17, 32) * k, sw, GOLD, ow)
	_line(img, Vector2(17, 32) * k, Vector2(29, 20) * k, sw, GOLD, ow)
	_line(img, Vector2(17, 32) * k, Vector2(29, 44) * k, sw, GOLD, ow)


## Settings: gear with 8 teeth and a hole.
func _ic_settings_gear(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	var c := Vector2(32, 32) * k
	for i in 8:
		var a := TAU * float(i) / 8.0
		_line(img, c + Vector2(cos(a), sin(a)) * 15.0 * k,
			c + Vector2(cos(a), sin(a)) * 26.0 * k, sw * 1.1, GOLD, ow)
	_dot_o(img, c, 16 * k, GOLD, ow)
	_dot_o(img, c, 6 * k, DARK, ow)


## Fullscreen: four corner brackets.
func _ic_fullscreen(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	for pts in [
		[Vector2(12, 25), Vector2(12, 12), Vector2(25, 12)],
		[Vector2(39, 12), Vector2(52, 12), Vector2(52, 25)],
		[Vector2(52, 39), Vector2(52, 52), Vector2(39, 52)],
		[Vector2(25, 52), Vector2(12, 52), Vector2(12, 39)],
	]:
		var out := PackedVector2Array()
		for p in pts:
			out.append(Vector2(p) * k)
		_pline(img, out, sw, GOLD, ow)


## Touch toggle: pill with knob (right = enabled).
func _ic_touch_toggle(img: Image, s: int) -> void:
	var k := s / 64.0
	var ow := maxf(2.0, roundf(s / 32.0))
	var pill := Rect2(Vector2(9, 21) * k, Vector2(46, 22) * k)
	img.fill_rect(Rect2i(Rect2(pill.position, pill.size).grow(ow)), DARK)
	img.fill_rect(Rect2i(pill), GOLD)
	_dot_o(img, Vector2(42, 32) * k, 8 * k, EMBER, ow)
	_dot(img, Vector2(22, 32) * k, 3.5 * k, DARK)


## Sound on: speaker + two wave arcs.
func _ic_sound_on(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _scale(PackedVector2Array([
		Vector2(12, 26), Vector2(23, 26), Vector2(36, 13), Vector2(36, 51),
		Vector2(23, 38), Vector2(12, 38),
	]), k), GOLD, ow)
	var c := Vector2(36, 32) * k
	_ring(img, c, 10 * k, sw * 0.7, EMBER, ow, -0.9, 0.9)
	_ring(img, c, 17 * k, sw * 0.7, EMBER, ow, -0.9, 0.9)


## Sound off: speaker + X.
func _ic_sound_off(img: Image, s: int) -> void:
	var k := s / 64.0
	var sw := maxf(4.0, roundf(s / 13.0))
	var ow := maxf(2.0, roundf(s / 32.0))
	_poly(img, _scale(PackedVector2Array([
		Vector2(12, 26), Vector2(23, 26), Vector2(36, 13), Vector2(36, 51),
		Vector2(23, 38), Vector2(12, 38),
	]), k), GOLD, ow)
	_line(img, Vector2(42, 25) * k, Vector2(55, 39) * k, sw, EMBER, ow)
	_line(img, Vector2(55, 25) * k, Vector2(42, 39) * k, sw, EMBER, ow)
