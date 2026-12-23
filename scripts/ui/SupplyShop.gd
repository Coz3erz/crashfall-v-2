extends Control
class_name SupplyShop
## The morning supply request, drawn as a paper form clipped to a desk.
## Pure view + input: every rule (weight, limits, refunds) lives in GameManager,
## every item comes from ShopCatalog. Add items as data, not code.

signal deploy_confirmed

const DESK := Color(0.075, 0.06, 0.055)
const PAPER := Color(0.94, 0.91, 0.84)
const CARD := Color(0.97, 0.95, 0.9)
const INK := Color(0.17, 0.15, 0.14)
const INK_SOFT := Color(0.45, 0.41, 0.37)
const RULE := Color(0.55, 0.68, 0.82, 0.45)
const MARGIN_RED := Color(0.85, 0.35, 0.32, 0.55)
const MARKER := Color(1.0, 0.86, 0.25, 0.42)
const STAMP := Color(0.78, 0.16, 0.14)

var font: Font
var items: Array[ShopItem] = []
var selected_index := 0
var focus_on_bottom := false
var selected_bottom_index := 0      ## 0 = send, 1 = clear, 2 = reroll
var is_closing := false

var _t := 0.0
var _open := 0.0
var _hl := 0.0                      ## highlighter swipe progress for the selected row
var _bump: Array[float] = []        ## quantity "pop" per row
var _shake: Array[float] = []       ## denied wiggle per row
var _stamp := 0.0
var _row_hits: Array[Rect2] = []
var _minus_hits: Array[Rect2] = []
var _plus_hits: Array[Rect2] = []
var _bottom_hits: Array[Rect2] = []
var _sfx: AudioStreamPlayer
var _scroll := 0.0
var _scroll_target := 0.0
var _content_h := 0.0
var _view := Rect2()
var _sel_span := Vector2.ZERO          ## selected row [top, height] in content space (incl. its header)
var _head_hits: Array = []             ## [Rect2, dir] for the special-order arrows
var _close_k := 0.0
var _prefilled := false
var _free_scroll := false

func _ready() -> void:
	add_to_group("shop_ui")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	font = GameFont.get_font()
	_refresh_items()
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX"
	_sfx.volume_db = -12.0
	_sfx.stream = SynthSfx.beep_wav()
	add_child(_sfx)

## Today's sheet: core items + the rotating offer (GameManager.roll_offer).
func _refresh_items() -> void:
	if GameManager.offer.is_empty():
		GameManager.roll_offer()
	if not _prefilled:
		_prefilled = true
		GameManager.prefill_order()   # the last order this run comes back pre-ticked
	items = GameManager.offer_items()
	if items.is_empty():
		items = ShopCatalog.items()
	_bump.resize(items.size())
	_bump.fill(0.0)
	_shake.resize(items.size())
	_shake.fill(0.0)
	selected_index = clampi(selected_index, 0, maxi(0, items.size() - 1))

const SECTION_TITLES := {"core": "ESSENTIALS - ALWAYS STOCKED", "rot": "TODAY'S ROTATION", "brew": "APOTHECARY - BREWS & GARDEN", "special": "SPECIAL ORDER - ANY ONE ITEM"}

func _section(id: String) -> String:
	if GameManager.sec_core.has(id):
		return "core"
	if GameManager.sec_rot.has(id):
		return "rot"
	if GameManager.sec_brew.has(id):
		return "brew"
	return "special"

func _draw_header(sec: String, r: Rect2, fs: int) -> void:
	var hfs := maxi(fs - 4, 11)
	var t: String = SECTION_TITLES.get(sec, sec)
	if not GameManager.endless:
		t = "ROVER SUPPLIES"
	var y := r.position.y + r.size.y * 0.72
	draw_string(font, Vector2(r.position.x, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, STAMP)
	var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
	draw_line(Vector2(r.position.x + tw + 10.0, y - hfs * 0.3), Vector2(r.end.x, y - hfs * 0.3), Color(STAMP, 0.35), 1.0)
	if sec == "special":
		var lab := "< CHANGE >  TAB"
		var lw := font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
		var lx := r.end.x - lw
		draw_rect(Rect2(lx - 6.0, y - hfs - 2.0, lw + 12.0, hfs + 8.0), PAPER)
		draw_string(font, Vector2(lx, y), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, INK)
		_head_hits.append([Rect2(lx - 8.0, y - hfs - 6.0, lw * 0.5 + 8.0, hfs + 14.0), -1])
		_head_hits.append([Rect2(lx + lw * 0.5, y - hfs - 6.0, lw * 0.5 + 8.0, hfs + 14.0), 1])

func _cycle_special(dir: int) -> void:
	GameManager.cycle_special(dir)
	_refresh_items()
	for i in items.size():
		if _section(items[i].id) == "special":
			selected_index = i
	_free_scroll = false
	_beep(1.25)
	SaveManager.request_checkpoint("shop")

func _process(delta: float) -> void:
	_t += delta
	if _view.size.y > 0.0 and not focus_on_bottom and not _free_scroll:   # keep the selected row visible
		if _sel_span.x < _scroll_target:
			_scroll_target = _sel_span.x
		elif _sel_span.x + _sel_span.y > _scroll_target + _view.size.y:
			_scroll_target = _sel_span.x + _sel_span.y - _view.size.y
	_scroll_target = clampf(_scroll_target, 0.0, maxf(0.0, _content_h - _view.size.y))
	if _open < 1.0:
		_scroll = _scroll_target   # settle instantly while the sheet slides in: no visible "loading" scroll
	else:
		_scroll = lerpf(_scroll, _scroll_target, 1.0 - exp(-14.0 * delta))
	if is_closing:
		_close_k = move_toward(_close_k, 1.0, delta * 2.4)
	_open = move_toward(_open, 1.0, delta * 2.2)
	_hl = move_toward(_hl, 1.0, delta * 5.0)
	for i in items.size():
		_bump[i] = move_toward(_bump[i], 0.0, delta * 5.0)
		_shake[i] = move_toward(_shake[i], 0.0, delta * 3.5)
	if _stamp > 0.0:
		_stamp = move_toward(_stamp, 0.0, delta * 2.0)
	queue_redraw()

static func _out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)

## Screen rects of the sheet parts, for tutorial spotlights.
func region(part: String) -> Rect2:
	var L := _layout()
	var sheet: Rect2 = L.sheet
	match part:
		"list":
			return Rect2(sheet.position + Vector2(0, sheet.size.y * 0.18), Vector2(sheet.size.x, sheet.size.y * 0.6))
		"load":
			return Rect2(sheet.position + Vector2(0, sheet.size.y * 0.76), Vector2(sheet.size.x, sheet.size.y * 0.24))
		"card":
			return L.card
	return sheet

# ------------------------------------------------------------------ layout
func _layout() -> Dictionary:
	var vs := size
	var m := clampf(vs.y * 0.05, 18.0, 44.0)
	var sheet := Rect2(m, m, vs.x * 0.57 - m, vs.y - m * 2.0)
	var card_w := vs.x - sheet.end.x - m * 2.0
	var card := Rect2(sheet.end.x + m, m + 22.0, card_w, minf(vs.y - m * 2.0 - 22.0, card_w * 1.25))
	return {"sheet": sheet, "card": card, "m": m}

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var vs := size
	var L := _layout()
	draw_rect(Rect2(Vector2.ZERO, vs), DESK)
	for i in 5:   # soft desk scuffs so the background isn't a flat fill
		var p := Vector2(fmod(i * 337.0, vs.x), fmod(i * 211.0 + 90.0, vs.y))
		draw_circle(p, 120.0 + i * 30.0, Color(1, 1, 1, 0.012))
	var sheet: Rect2 = L.sheet
	sheet.position.y += (1.0 - _out(_open * 1.4)) * vs.y * 0.35 + roundf(sin(_t * 1.1) * 2.0) - _out(_close_k) * vs.y * 1.1
	var card: Rect2 = L.card
	card.position.x += (1.0 - _out(_open * 1.4 - 0.25)) * vs.x * 0.45 + _out(_close_k * 1.3) * vs.x * 0.6
	card.position.y += roundf(sin(_t * 0.9 + 1.0) * 2.0)
	_draw_sheet(sheet)
	_draw_card(card)
	if _close_k > 0.0:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, _close_k * 0.6))

func _paper(r: Rect2, col: Color, angle := 0.0) -> void:
	draw_set_transform(r.get_center(), angle)
	var lr := Rect2(-r.size * 0.5, r.size)
	draw_rect(Rect2(lr.position + Vector2(6, 8), lr.size), Color(0, 0, 0, 0.35))
	draw_rect(lr, col)
	draw_rect(Rect2(Vector2(lr.position.x, lr.end.y - 6.0), Vector2(lr.size.x, 6.0)), Color(0, 0, 0, 0.05))
	draw_set_transform(Vector2.ZERO)

func _draw_sheet(r: Rect2) -> void:
	_paper(r, PAPER)
	var pad := clampf(r.size.x * 0.06, 18.0, 36.0)
	var x0 := r.position.x + pad + 26.0
	var x1 := r.end.x - pad
	var hfs := clampi(int(r.size.y * 0.05), 18, 30)
	var hy := r.position.y + pad + 14.0 + hfs
	var nfs := clampi(int(hfs * 0.5), 11, 14)
	var note := MarsWeather.status_text
	if GameManager.endless and not GameManager.forecast.is_empty():
		note = "FORECAST - " + GameManager.forecast_text()
	var note_h := ceilf(nfs * 2.6)
	var ffs := clampi(int(r.size.y * 0.034), 14, 20)
	var footer_h := ffs * 5.2
	var rows_top := hy + 22.0 + note_h + 10.0
	var rows_bot := r.end.y - pad - footer_h
	# Scrolling, sectioned list: fixed-height rows, headers between sections. Rows are drawn whenever they
	# overlap the view; the paper strips drawn afterwards hide the overflow, so nothing ever pops in.
	var rh := clampf((rows_bot - rows_top) / 7.5, 36.0, 54.0)
	var fs := clampi(int(rh * 0.36), 13, 21)
	var hh := rh * 0.72
	_view = Rect2(x0, rows_top, x1 - x0, rows_bot - rows_top)
	_row_hits.clear()
	_minus_hits.clear()
	_plus_hits.clear()
	_head_hits.clear()
	var y := rows_top - _scroll
	var last := ""
	for i in items.size():
		var sec := _section(items[i].id)
		var has_head := sec != last
		if has_head:
			last = sec
			if y + hh > rows_top and y < rows_bot:
				_draw_header(sec, Rect2(x0, y, x1 - x0, hh), fs)
			y += hh
		if i == selected_index:
			_sel_span = Vector2(y + _scroll - rows_top - (hh if has_head else 0.0), rh + (hh if has_head else 0.0))
		if y + rh > rows_top and y < rows_bot:
			_draw_row(i, Rect2(x0, y, x1 - x0, rh), fs)
			draw_line(Vector2(r.position.x + 6.0, y + rh), Vector2(r.end.x - 6.0, y + rh), RULE, 1.0)
			if y < rows_top or y + rh > rows_bot:   # half-hidden rows can't be clicked
				_row_hits[_row_hits.size() - 1] = Rect2()
				_minus_hits[_minus_hits.size() - 1] = Rect2()
				_plus_hits[_plus_hits.size() - 1] = Rect2()
		else:
			_row_hits.append(Rect2())
			_minus_hits.append(Rect2())
			_plus_hits.append(Rect2())
		y += rh
	_content_h = y + _scroll - rows_top
	# paper masks over the overflow, then the fixed parts of the sheet on top
	draw_rect(Rect2(r.position, Vector2(r.size.x, rows_top - r.position.y)), PAPER)
	draw_rect(Rect2(Vector2(r.position.x, rows_bot), Vector2(r.size.x, r.end.y - rows_bot - 6.0)), PAPER)
	var _hits_backup := _head_hits.filter(func(h): return (h[0] as Rect2).position.y >= rows_top - 4.0 and (h[0] as Rect2).end.y <= rows_bot + 4.0)
	_head_hits = _hits_backup
	draw_line(Vector2(x0 - 12.0, r.position.y + 22.0), Vector2(x0 - 12.0, r.end.y - 6.0), MARGIN_RED, 1.5)
	var cw := minf(160.0, r.size.x * 0.3)   # clipboard clip
	var clip := Rect2(r.get_center().x - cw * 0.5, r.position.y - 14.0, cw, 30.0)
	draw_rect(clip, Color(0.32, 0.32, 0.34))
	draw_rect(Rect2(clip.position + Vector2(8, 6), clip.size - Vector2(16, 18)), Color(0.22, 0.22, 0.24))
	draw_string(font, Vector2(x0, hy), "SUPPLY REQUEST", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, INK)
	var day := "DAY %d" % GameManager.shown_day()
	var dw := font.get_string_size(day, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
	draw_string(font, Vector2(x1 - dw, hy), day, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, STAMP)
	Diagram.stroke(self, Vector2(x0, hy + 8.0), font.get_string_size("SUPPLY REQUEST", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x, Color(INK, 0.7), 1)
	Diagram.text_box(self, font, note, Rect2(x0, hy + 16.0, x1 - x0, nfs * 2.6), INK_SOFT, nfs, 10)
	draw_line(Vector2(r.position.x + 6.0, rows_top), Vector2(r.end.x - 6.0, rows_top), RULE, 1.0)
	if _content_h > _view.size.y:   # pencil scrollbar in the margin
		var track := Rect2(r.end.x - 14.0, rows_top, 3.0, _view.size.y)
		draw_rect(track, Color(INK_SOFT, 0.18))
		var k := _view.size.y / _content_h
		var off := _scroll / maxf(1.0, _content_h - _view.size.y) * (track.size.y * (1.0 - k))
		draw_rect(Rect2(track.position + Vector2(-1, off), Vector2(5, track.size.y * k)), Color(INK, 0.55))
		if _scroll < _content_h - _view.size.y - 2.0:
			draw_string(font, Vector2(x1 - 60.0, rows_bot + 12.0), "MORE v", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(INK_SOFT, 0.7))
	_draw_footer(Rect2(x0, rows_bot + 8.0, x1 - x0, footer_h), ffs)

func _draw_row(i: int, r: Rect2, fs: int) -> void:
	var it := items[i]
	var qty := GameManager.get_item_count(it.id)
	var sel := not focus_on_bottom and i == selected_index
	var can := GameManager.can_add(it.id)
	r.position.x += sin(_shake[i] * 30.0) * 6.0 * _shake[i]
	_row_hits.append(r)
	var cy := r.position.y + r.size.y * 0.5
	var text_y := cy + font.get_ascent(fs) * 0.42
	var isz := minf(r.size.y * 0.62, 40.0)
	var ibox := Rect2(r.position.x, cy - isz * 0.5, isz, isz)
	if Field.ICONS.has(it.id):
		Field.draw_icon(self, it.id, ibox, Color.WHITE, Color.WHITE, 0.0, Color(INK, 0.85))   # monochrome ink on paper
	else:
		Diagram.draw(self, it.icon, ibox, Color(INK, 0.8), font)
	var b := clampf(r.size.y * 0.42, 18.0, 26.0)
	var plus_c := Vector2(r.end.x - b, cy)
	var minus_c := plus_c - Vector2(b * 2.0 + 74.0, 0.0)
	var kg := "%d KG" % int(it.cost)
	var sfs := maxi(fs - 6, 11)
	var kw := font.get_string_size(kg, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	var kg_x := minus_c.x - b - 14.0 - kw
	var name_x := ibox.end.x + 14.0
	var name_w := kg_x - name_x - 10.0
	var label := it.name.to_upper()
	var nfs := Diagram.fit_size(font, label, name_w, fs * 1.3, fs, 11)
	if sel:
		var tw := minf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x, name_w)
		Diagram.marker(self, Rect2(name_x - 6.0, cy - nfs * 0.75, tw + 12.0, nfs * 1.4), MARKER, i, _out(_hl))
	draw_string(font, Vector2(name_x, text_y), label, HORIZONTAL_ALIGNMENT_LEFT, name_w, nfs, INK if (can or qty > 0) else INK_SOFT)
	draw_string(font, Vector2(kg_x, text_y), kg, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, INK_SOFT)
	if GameManager.is_new(it.id):
		draw_string(font, Vector2(ibox.position.x - 4.0, ibox.position.y + 2.0), "NEW", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(sfs - 2, 10), STAMP)
	_circle_button(minus_c, b * 0.62, false, qty > 0 and GameManager.refundable(it.id) > 0, i)
	_circle_button(plus_c, b * 0.62, true, can, i + 7)
	_minus_hits.append(Rect2(minus_c - Vector2.ONE * b, Vector2.ONE * b * 2.0))
	_plus_hits.append(Rect2(plus_c - Vector2.ONE * b, Vector2.ONE * b * 2.0))
	var tc := Vector2((minus_c.x + plus_c.x) * 0.5, cy)
	_tally(tc, qty, r.size.y * 0.42 * (1.0 + _bump[i] * 0.35))
	if GameManager.at_max(it.id):
		var mfs := maxi(sfs - 1, 10)
		var mw := font.get_string_size("MAX", HORIZONTAL_ALIGNMENT_LEFT, -1, mfs).x
		draw_string(font, tc + Vector2(-mw * 0.5, r.size.y * 0.42), "MAX", HORIZONTAL_ALIGNMENT_LEFT, -1, mfs, STAMP)

## Pencil circle with a + or - drawn as strokes (no font glyphs).
func _circle_button(c: Vector2, rad: float, plus: bool, enabled: bool, seed_i: int) -> void:
	var col := Color(INK, 0.85) if enabled else Color(INK_SOFT, 0.35)
	draw_arc(c, rad, 0.3 + seed_i * 0.4, TAU + 0.55 + seed_i * 0.4, 28, col, 1.8, true)
	var s := rad * 0.5
	draw_line(c - Vector2(s, 0), c + Vector2(s, 0.5), col, 2.2, true)
	if plus:
		draw_line(c - Vector2(0.5, s), c + Vector2(0, s), col, 2.2, true)

## Tally marks in groups of five; a number once it would get crowded.
func _tally(c: Vector2, n: int, h: float) -> void:
	if n <= 0:
		draw_line(c - Vector2(8, 0), c + Vector2(8, 0), Color(INK_SOFT, 0.5), 1.5, true)
		return
	if n > 9:
		var t := str(n)
		var fs := int(h * 1.1)
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w * 0.5, fs * 0.4), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
		return
	var groups := ceili(n / 5.0)
	var x := c.x - (n * 6.0 + (groups - 1) * 8.0) * 0.5
	for i in n:
		if i % 5 == 4:
			draw_line(Vector2(x - 26.0, c.y + h * 0.35), Vector2(x - 1.0, c.y - h * 0.4), INK, 2.0, true)
			x += 8.0
			continue
		draw_line(Vector2(x + sin(i * 2.3) * 1.2, c.y - h * 0.5), Vector2(x, c.y + h * 0.5), INK, 2.0, true)
		x += 6.0

func _draw_footer(r: Rect2, fs: int) -> void:
	var cap := GameManager.budget_for_day(GameManager.current_sol)
	var used := GameManager.load_used()
	var frac := used / maxf(cap, 1.0)
	draw_string(font, Vector2(r.position.x, r.position.y + fs), "ROVER LOAD", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
	var nums := "%d / %d KG" % [int(used), int(cap)]
	var nw := font.get_string_size(nums, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(r.end.x - nw, r.position.y + fs), nums, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, STAMP if frac > 0.95 else INK)
	var bar := Rect2(r.position.x, r.position.y + fs + 8.0, r.size.x, fs * 0.9)
	Diagram.hand_rect(self, bar, Color(INK, 0.8), 3, 1.8)
	Diagram.hatch(self, bar, frac, Color(INK, 0.55))
	_bottom_hits.clear()
	var by := bar.end.y + fs * 2.1
	var bfs := fs + 2
	var send := "SEND ROVER"
	var sw := font.get_string_size(send, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
	var sc := Vector2(r.position.x + sw * 0.5 + 18.0, by - bfs * 0.35)
	draw_set_transform(sc, -0.035, Vector2.ONE * (1.0 + _stamp * 0.25))
	var srect := Rect2(Vector2(-sw * 0.5 - 14.0, -bfs * 0.95), Vector2(sw + 28.0, bfs * 1.9))
	if focus_on_bottom and selected_bottom_index == 0:
		Diagram.marker(self, srect.grow(4.0), MARKER, 11)
	Diagram.hand_rect(self, srect, STAMP, 5, 2.5)
	draw_string(font, Vector2(-sw * 0.5, bfs * 0.38), send, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, STAMP)
	draw_set_transform(Vector2.ZERO)
	_bottom_hits.append(Rect2(sc + srect.position, srect.size))
	var clear := "CLEAR LIST"
	var cw := font.get_string_size(clear, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var cpos := Vector2(sc.x + sw * 0.5 + 60.0, by)
	var clear_sel := focus_on_bottom and selected_bottom_index == 1
	if clear_sel:
		Diagram.marker(self, Rect2(cpos + Vector2(-6, -fs - 2), Vector2(cw + 12, fs + 10)), MARKER, 12)
	draw_string(font, cpos, clear, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK if clear_sel else INK_SOFT)
	_bottom_hits.append(Rect2(cpos + Vector2(-10, -fs - 8), Vector2(cw + 20, fs + 20)))
	if not GameManager.endless:
		return
	var rr := "REROLL -%dKG" % int(GameManager.reroll_cost())
	var rw := font.get_string_size(rr, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var rpos := Vector2(cpos.x + cw + 40.0, by)
	var rr_sel := focus_on_bottom and selected_bottom_index == 2
	if rr_sel:
		Diagram.marker(self, Rect2(rpos + Vector2(-6, -fs - 2), Vector2(rw + 12, fs + 10)), MARKER, 13)
	var rr_ok := GameManager.mass_budget + _rotating_refund() >= GameManager.reroll_cost()
	draw_string(font, rpos, rr, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, (INK if rr_sel else INK_SOFT) if rr_ok else Color(STAMP, 0.5))
	_bottom_hits.append(Rect2(rpos + Vector2(-10, -fs - 8), Vector2(rw + 20, fs + 20)))
	cpos.x = rpos.x + rw - cw   # hint placement below keeps clear of the reroll text
	var hint := "%s %s  CHANGE    %s  SEND" % [InputSupport.label("ui_left"), InputSupport.label("ui_right"), InputSupport.label("ui_accept")]
	if InputSupport.device_kind == "touch":
		hint = "TAP + OR - TO CHANGE"
	var hfs := maxi(fs - 6, 10)
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
	if hw < r.end.x - cpos.x - cw - 30.0:   # only when it fits; never overlaps the buttons
		draw_string(font, Vector2(r.end.x - hw, by), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, Color(INK_SOFT, 0.7))

func _draw_card(r: Rect2) -> void:
	if items.is_empty():
		return
	var it := items[clampi(selected_index, 0, items.size() - 1)]
	var ang := -0.018
	_paper(r, CARD, ang)
	draw_set_transform(r.get_center(), ang)
	var lr := Rect2(-r.size * 0.5, r.size)
	draw_rect(Rect2(Vector2(-r.size.x * 0.16, lr.position.y - 12.0), Vector2(r.size.x * 0.32, 26.0)), Color(0.93, 0.88, 0.7, 0.75))
	var pad := clampf(r.size.x * 0.08, 14.0, 28.0)
	var x := lr.position.x + pad
	var w := lr.size.x - pad * 2.0
	var y := lr.position.y + pad + 10.0
	var title := it.name.to_upper()
	var tfs := Diagram.fit_size(font, title, w, 40.0, clampi(int(r.size.x * 0.075), 16, 28), 12)
	draw_string(font, Vector2(x, y + tfs), title, HORIZONTAL_ALIGNMENT_LEFT, w, tfs, INK)
	Diagram.stroke(self, Vector2(x, y + tfs + 8.0), minf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x, w), Color(INK, 0.6), selected_index)
	y += tfs + 22.0
	var sfs := clampi(int(r.size.x * 0.042), 11, 16)
	y += Diagram.text_box(self, font, it.stat_line(), Rect2(x, y, w, sfs * 2.6), STAMP, sfs, 10) + 10.0
	var bottom := lr.end.y - pad
	if not it.diagram.is_empty():
		var dh := minf(lr.size.y * 0.3, w * 0.55)
		var box := Rect2(x, y, w, dh)
		Diagram.hand_rect(self, box, Color(INK_SOFT, 0.5), selected_index, 1.2)
		if Field.ICONS.has(it.id):
			Field.draw_icon(self, it.id, box.grow(-12.0), Color.WHITE, Color.WHITE, 0.0, Color(INK, 0.85))
		else:
			Diagram.draw(self, it.diagram, box.grow(-10.0), Color(INK, 0.85), font)
		y += dh + 14.0
	var bfs := clampi(int(r.size.x * 0.046), 11, 17)
	var remain := bottom - y
	Diagram.text_box(self, font, it.describe(), Rect2(x, y, w, remain - 10.0), INK, bfs, 10)
	draw_set_transform(Vector2.ZERO)

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not visible or is_closing or items.is_empty():
		return
	event = InputSupport.menu_event(event)
	if event is InputEventMouseMotion:
		for i in _row_hits.size():
			if _row_hits[i].has_point(event.position):
				_select_row(i)
				return
		for i in _bottom_hits.size():
			if _bottom_hits[i].has_point(event.position):
				_select_bottom(i)
				return
	elif event is InputEventMouseButton and event.pressed:
		var p: Vector2 = event.position
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_target += (-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0) * 60.0
			_free_scroll = true
			return _handled()
		if event.button_index == MOUSE_BUTTON_LEFT:
			for h in _head_hits:
				if (h[0] as Rect2).has_point(p):
					_cycle_special(int(h[1]))
					return _handled()
			for i in _plus_hits.size():
				if _plus_hits[i].has_point(p):
					_select_row(i)
					_adjust(i, 1)
					return _handled()
			for i in _minus_hits.size():
				if _minus_hits[i].has_point(p):
					_select_row(i)
					_adjust(i, -1)
					return _handled()
			for i in _bottom_hits.size():
				if _bottom_hits[i].has_point(p):
					_select_bottom(i)
					_execute_bottom(i)
					return _handled()
			for i in _row_hits.size():
				if _row_hits[i].has_point(p):
					_select_row(i)
					return _handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			for i in _row_hits.size():
				if _row_hits[i].has_point(p):
					_select_row(i)
					_adjust(i, -1)
					return _handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_Q:
				_cycle_special(1)
			KEY_UP, KEY_W:
				_select_row(items.size() - 1 if focus_on_bottom else posmod(selected_index - 1, items.size()))
			KEY_DOWN, KEY_S:
				if focus_on_bottom:
					_select_bottom(posmod(selected_bottom_index + 1, _nb()))
				elif selected_index < items.size() - 1:
					_select_row(selected_index + 1)
				else:
					_select_bottom(0)
			KEY_LEFT, KEY_A, KEY_MINUS:
				if focus_on_bottom:
					_select_bottom(posmod(selected_bottom_index - 1, _nb()))
				else:
					_adjust(selected_index, -1)
			KEY_RIGHT, KEY_D, KEY_EQUAL, KEY_PLUS:
				if focus_on_bottom:
					_select_bottom(posmod(selected_bottom_index + 1, _nb()))
				else:
					_adjust(selected_index, 1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if focus_on_bottom:
					_execute_bottom(selected_bottom_index)
				else:
					_adjust(selected_index, 1)
			_:
				return
		_handled()

func _handled() -> void:
	get_viewport().set_input_as_handled()

func _select_row(i: int) -> void:
	_free_scroll = false
	if focus_on_bottom or selected_index != i:
		focus_on_bottom = false
		selected_index = i
		_hl = 0.0
		_beep(1.05 + 0.03 * i)

func _nb() -> int:
	return 3 if GameManager.endless else 2

func _select_bottom(i: int) -> void:
	if not focus_on_bottom or selected_bottom_index != i:
		focus_on_bottom = true
		selected_bottom_index = i
		_beep(1.1)

func _adjust(i: int, dir: int) -> void:
	if i < 0 or i >= items.size():
		return
	var ok := GameManager.try_add(items[i].id) if dir > 0 else GameManager.try_remove(items[i].id)
	if ok:
		_bump[i] = 1.0
		SaveManager.request_checkpoint("shop")
		_beep(1.35 if dir > 0 else 0.9)
	else:
		_shake[i] = 1.0
		_beep(0.6)

func _rotating_refund() -> float:
	var r := 0.0
	for it in items:
		if not it.core:
			r += it.cost * GameManager.refundable(it.id)
	return r

func _execute_bottom(i: int) -> void:
	if i == 2:
		if not GameManager.endless:
			return
		if GameManager.try_reroll():
			_refresh_items()
			for k in items.size():
				_bump[k] = 0.8
			SaveManager.request_checkpoint("shop")
			_beep(1.5)
		else:
			_beep(0.5)
		return
	if i == 0:
		if is_closing:
			return
		is_closing = true
		_stamp = 1.0
		_beep(0.7)
		get_tree().create_timer(0.55).timeout.connect(func() -> void: deploy_confirmed.emit())   # stamp, then the sheet slides away
	else:
		GameManager.clear_order()
		for k in items.size():
			_bump[k] = 0.6
		_beep(0.8)

func _beep(pitch: float) -> void:
	_sfx.pitch_scale = pitch
	_sfx.play()
