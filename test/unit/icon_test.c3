// SVG icons: reading the subset, and the distance field each bake makes.
module cui_tests::icons;
import cui;
import cui::widgets;
import cui_tests;
import std::core::test;
import std::math;

// The field's value at a viewBox point: above 0.5 is inside the icon.
fn float sample(String svg, Vec2 at) @local
{
	IconShape shape;
	cui::parse_svg(svg, &shape)!!;
	defer shape.free();
	uint w;
	uint h;
	Vec2 centre;
	char[] px = cui::bake_icon(&shape, 48, 8, &w, &h, &centre);
	defer free(px);
	float k = 48 / math::max(shape.view.z, shape.view.w);
	Vec2 p = centre + (at - (Vec2){ shape.view.x + shape.view.z / 2, shape.view.y + shape.view.w / 2 }) * k;
	return px[(sz)p.y * w + (sz)p.x] / 255.0f;
}

fn void a_filled_square_is_inside_and_its_corner_out() @test
{
	String svg = `<svg viewBox="0 0 12 12"><path d="M2 2 H10 V10 H2 Z"/></svg>`;
	test::@check(sample(svg, { 6, 6 }) > 0.6f, "the middle is inside");
	test::@check(sample(svg, { 1, 1 }) < 0.4f, "outside the corner");
}

fn void relative_commands_draw_the_same_square() @test
{
	IconShape a;
	IconShape b;
	cui::parse_svg(`<svg viewBox="0 0 12 12"><path d="M2 2 H10 V10 H2 Z"/></svg>`, &a)!!;
	cui::parse_svg(`<svg viewBox="0 0 12 12"><path d="m2 2 l8 0 0 8-8 0z"/></svg>`, &b)!!;
	defer a.free();
	defer b.free();
	test::eq(a.edges.len(), b.edges.len());
	foreach (i, e : a.edges)
	{
		test::@check(e.a == b.edges[i].a && e.b == b.edges[i].b, "edge %d matches", i);
	}
}

fn void an_even_odd_ring_has_a_hole() @test
{
	String svg = `<svg viewBox="0 0 12 12"><path fill-rule="evenodd" d="M6 1a5 5 0 1 1 0 10a5 5 0 1 1 0-10zM6 4a2 2 0 1 1 0 4a2 2 0 1 1 0-4z"/></svg>`;
	test::@check(sample(svg, { 6, 6 }) < 0.4f, "the hole is empty");
	test::@check(sample(svg, { 6, 2.5f }) > 0.6f, "the band is filled");
}

fn void a_stroked_line_has_its_width() @test
{
	String svg = `<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="2"><line x1="2" y1="6" x2="10" y2="6"/></svg>`;
	test::@check(sample(svg, { 6, 6 }) > 0.6f, "on the line");
	test::@check(sample(svg, { 6, 6.6f }) > 0.5f, "inside its width");
	test::@check(sample(svg, { 6, 8 }) < 0.4f, "off the line");
	test::@check(sample(svg, { 10.5f, 6 }) > 0.5f, "the cap is round, past the end");
}

fn void shapes_and_transforms_land_where_they_say() @test
{
	String svg = `<svg viewBox="-8 -8 16 16"><g transform="translate(3 0)"><circle r="2"/></g><rect x="-7" y="-7" width="3" height="3" rx="1"/></svg>`;
	test::@check(sample(svg, { 3, 0 }) > 0.6f, "the circle moved right");
	test::@check(sample(svg, { 0, 0 }) < 0.4f, "and left the middle");
	test::@check(sample(svg, { -5.5f, -5.5f }) > 0.6f, "the rect is there");
}

fn void bad_svg_is_an_error() @test
{
	IconShape shape;
	test::@check(@catch(cui::parse_svg("not svg", &shape)) == cui::BAD_SVG, "no root");
	shape.free();
}

fn void an_icon_is_one_drawing() @test
{
	Ui* ui = cui::new_ui({ 100, 100 });
	defer ui.free();
	Element* icon = ui.@node((Icon) { .svg = `<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>`, .size = 16, .color = cui::WHITE });
	ui.build(ui.@node((Stack) { }, icon));
	ui.flush();
	test::eq(icon.local_drawings.len(), 1);
	test::@check(icon.local_drawings[0].kind == GLYPH, "drawn as a glyph");
	test::eq(icon.local_drawings[0].size.x, icon.local_drawings[0].size.y);
}

fn void overlapping_fills_leave_no_seam() @test
{
	String svg = `<svg viewBox="0 0 12 12"><rect x="1" y="1" width="6" height="10"/><rect x="5" y="1" width="6" height="10"/></svg>`;
	// x = 6 is the first rect's right edge, hidden inside the second.
	test::@check(sample(svg, { 6, 6 }) > 0.6f, "the hidden edge is still inside");
}

// ---------------------------------------------------------------------------
// IconButton

const String TEST_ICON @local = `<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>`;

int icon_btn_clicks @local;
Element* icon_btn_pressed @local;

fn void on_icon_click(Ui* ui) @local => icon_btn_clicks++;
fn void on_icon_press(Element* elem) @local => icon_btn_pressed = elem;

fn void reset_icon_btn() @local
{
	icon_btn_clicks = 0;
	icon_btn_pressed = null;
}

fn Drawing? find_drawing(Element* elem, DrawingKind kind) @local
{
	foreach (d : elem.local_drawings.array_view())
	{
		if (d.kind == kind) return d;
	}
	return NOT_FOUND~;
}

fn void icon_button_sizes_and_clamps() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	IconButtonStyle s = widgets::DEFAULT_ICON_BUTTON_STYLE;
	Element* def_btn  = ui.@node((IconButton) { .svg = TEST_ICON });
	Element* one_axis = ui.@node((IconButton) { .svg = TEST_ICON, .size = { 40, 0 } });
	Element* clamped  = ui.@node((IconButton) { .svg = TEST_ICON, .size = { 500, 200 } });
	ui.build(ui.@node((Stack) { }, def_btn, one_axis, clamped));
	ui.flush();

	cui_tests::eq_vec2(def_btn.size, s.size);
	cui_tests::eq_vec2(one_axis.size, { 40, s.size.y });
	cui_tests::eq_vec2(clamped.size, cui_tests::WINDOW);
}

fn void icon_buttons_in_card_column_hug_rail() @test
{
	Ui* ui = cui::new_ui({ 400, 200 });
	defer ui.free();

	IconButtonStyle s = widgets::DEFAULT_ICON_BUTTON_STYLE;
	Element* col = ui.@node(
		(Column) { .gap = 4 },
		ui.@node((IconButton) { .svg = TEST_ICON }),
		ui.@node((IconButton) { .svg = TEST_ICON }),
		ui.@node((IconButton) { .svg = TEST_ICON })
	);
	Element* rail = ui.@node((Card) { .insets = widgets::insets_all(6) }, col);
	ui.build(ui.@node((Stack) { }, rail));
	ui.flush();

	cui_tests::eq_vec2(col.size, { s.size.x, s.size.y * 3.0f + 8.0f });
	cui_tests::eq_vec2(rail.size, { s.size.x + 12.0f, s.size.y * 3.0f + 20.0f });
}

fn void icon_button_click_drag_cancel_and_right_click() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();
	reset_icon_btn();

	Element* btn = ui.@node((IconButton) { .svg = TEST_ICON, .on_click = &on_icon_click, .on_press = &on_icon_press });
	ui.build(ui.@node((Stack) { }, btn));
	ui.flush();

	// Right click is ignored.
	cui_tests::frame(ui, { 10, 10 }, right: true);
	cui_tests::frame(ui, { 10, 10 });
	test::eq(icon_btn_clicks, 0);
	test::@check(icon_btn_pressed == null);

	// Left press + release inside fires both callbacks.
	cui_tests::frame(ui, { 10, 10 }, left: true);
	cui_tests::frame(ui, { 10, 10 });
	test::eq(icon_btn_clicks, 1);
	test::@check(icon_btn_pressed == btn);

	// Drag out before release cancels click and clears held state.
	cui_tests::frame(ui, { 10, 10 }, left: true);
	cui_tests::frame(ui, { 300, 80 }, left: true);
	cui_tests::frame(ui, { 300, 80 });
	test::eq(icon_btn_clicks, 1);
	test::@check(!btn.widget_as(IconButton).held);
}

fn void icon_button_hover_press_colors_and_cursor() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	IconButtonStyle s = widgets::DEFAULT_ICON_BUTTON_STYLE;
	Element* btn = ui.@node((IconButton) { .svg = TEST_ICON });
	ui.build(ui.@node((Stack) { }, btn));
	ui.flush();

	// Resting fill is transparent, so only the glyph drawing is emitted.
	test::eq(btn.local_drawings.len(), 1);
	test::@check(btn.local_drawings[0].kind == DrawingKind.GLYPH);
	test::@check(btn.local_drawings[0].color == (Vec4)s.ink);

	// Hover emits hover rect, hover ink and pointing hand cursor.
	cui_tests::frame(ui, { 10, 10 });
	ui.flush();
	test::eq(ui.cursor, Cursor.POINTING_HAND);
	test::@check(find_drawing(btn, DrawingKind.RECT)!!.color == (Vec4)s.hover);
	test::@check(find_drawing(btn, DrawingKind.GLYPH)!!.color == (Vec4)s.hover_ink);

	// Hold emits press rect.
	cui_tests::frame(ui, { 10, 10 }, left: true);
	ui.flush();
	test::@check(find_drawing(btn, DrawingKind.RECT)!!.color == (Vec4)s.press);

	// Leaving clears hover background and cursor.
	cui_tests::frame(ui, { 300, 80 });
	ui.flush();
	test::eq(ui.cursor, Cursor.ARROW);
	test::eq(btn.local_drawings.len(), 1);
}

fn void icon_button_states_active_danger_dimmed_disabled() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();
	reset_icon_btn();

	IconButtonStyle s = widgets::DEFAULT_ICON_BUTTON_STYLE;
	Element* active_btn   = ui.@node((IconButton) { .svg = TEST_ICON, .active = true });
	Element* danger_btn   = ui.@node((IconButton) { .svg = TEST_ICON, .danger = true });
	Element* dimmed_btn   = ui.@node((IconButton) { .svg = TEST_ICON, .dimmed = true, .on_click = &on_icon_click });
	Element* disabled_btn = ui.@node((IconButton) { .svg = TEST_ICON, .disabled = true, .on_click = &on_icon_click, .on_press = &on_icon_press });
	Element* row = ui.@node((Row) { .gap = 4 }, active_btn, danger_btn, dimmed_btn, disabled_btn);
	ui.build(ui.@node((Stack) { }, row));
	ui.flush();

	// Active rest + held colors.
	test::@check(find_drawing(active_btn, DrawingKind.RECT)!!.color == (Vec4)s.active);
	test::@check(find_drawing(active_btn, DrawingKind.GLYPH)!!.color == (Vec4)s.active_ink);
	cui_tests::frame(ui, active_btn.absolute + (Vec2) { 10, 10 }, left: true);
	ui.flush();
	test::@check(find_drawing(active_btn, DrawingKind.RECT)!!.color == (Vec4)s.active.dim(0.85f));
	cui_tests::frame(ui, active_btn.absolute + (Vec2) { 10, 10 });

	// Danger rest, hover and press colors.
	test::@check(find_drawing(danger_btn, DrawingKind.GLYPH)!!.color == (Vec4)s.danger_ink);
	cui_tests::frame(ui, danger_btn.absolute + (Vec2) { 10, 10 });
	ui.flush();
	test::@check(find_drawing(danger_btn, DrawingKind.RECT)!!.color == (Vec4)s.danger_hover);
	cui_tests::frame(ui, danger_btn.absolute + (Vec2) { 10, 10 }, left: true);
	ui.flush();
	test::@check(find_drawing(danger_btn, DrawingKind.RECT)!!.color == (Vec4)s.danger_press);
	cui_tests::frame(ui, danger_btn.absolute + (Vec2) { 10, 10 });

	// Dimmed uses dim_ink but remains clickable.
	test::@check(find_drawing(dimmed_btn, DrawingKind.GLYPH)!!.color == (Vec4)s.dim_ink);
	cui_tests::frame(ui, dimmed_btn.absolute + (Vec2) { 10, 10 }, left: true);
	cui_tests::frame(ui, dimmed_btn.absolute + (Vec2) { 10, 10 });
	test::eq(icon_btn_clicks, 1);

	// Disabled uses dim_ink, no hover fill, ARROW cursor, and ignores click callbacks.
	cui_tests::frame(ui, disabled_btn.absolute + (Vec2) { 10, 10 });
	ui.flush();
	test::eq(ui.cursor, Cursor.ARROW);
	test::eq(disabled_btn.local_drawings.len(), 1);
	test::@check(disabled_btn.local_drawings[0].color == (Vec4)s.dim_ink);
	cui_tests::frame(ui, disabled_btn.absolute + (Vec2) { 10, 10 }, left: true);
	cui_tests::frame(ui, disabled_btn.absolute + (Vec2) { 10, 10 });
	test::eq(icon_btn_clicks, 1);
	test::@check(icon_btn_pressed == null);
}

fn void icon_button_describe_reports_state() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	Element* plain    = ui.@node((IconButton) { .svg = TEST_ICON });
	Element* active   = ui.@node((IconButton) { .svg = TEST_ICON, .active = true });
	Element* dimmed   = ui.@node((IconButton) { .svg = TEST_ICON, .dimmed = true });
	Element* disabled = ui.@node((IconButton) { .svg = TEST_ICON, .disabled = true });
	ui.build(ui.@node((Stack) { }, plain, active, dimmed, disabled));

	Description d_plain;
	Description d_active;
	Description d_dimmed;
	Description d_disabled;
	plain.widget.describe(plain, &d_plain);
	active.widget.describe(active, &d_active);
	dimmed.widget.describe(dimmed, &d_dimmed);
	disabled.widget.describe(disabled, &d_disabled);

	test::eq(d_plain.value, "");
	test::eq(d_active.value, "on");
	test::eq(d_dimmed.value, "dimmed");
	test::eq(d_disabled.value, "disabled");
}
