// Element tag/user_data, subtree opacity/disabled, and new Painter primitives.
module cui_tests::core_ergonomics;
import cui;
import cui_tests;
import std::core::test;
import std::math;

struct GradientProbe (Widget)
{
	Vec2 size;
	bool radial;
	Color from;
	Color to;
}

fn Vec2 GradientProbe.layout(&self, Element* elem, Constraints c) @dynamic => c.constrain(self.size);

fn void GradientProbe.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (self.radial)
	{
		painter.radial_gradient({ 0, 0 }, elem.size, self.from, self.to);
	}
	else
	{
		painter.linear_gradient({ 0, 0 }, elem.size, self.from, self.to, 0.0f);
	}
}

struct ClickPayload
{
	int code;
}

struct HoverCountProbe (Widget)
{
	Vec2 size;
	int* enters;
	int* leaves;
	int* clicks;
}

fn Vec2 HoverCountProbe.layout(&self, Element* elem, Constraints c) @dynamic => c.constrain(self.size);

fn void HoverCountProbe.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (entered)
	{
		if (self.enters) (*self.enters)++;
		elem.set_cursor(Cursor.POINTING_HAND);
	}
	else
	{
		if (self.leaves) (*self.leaves)++;
	}
}

fn bool HoverCountProbe.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (event.kind == MouseEventKind.PRESS && self.clicks) (*self.clicks)++;
	return true;
}

struct KeyCountProbe (Widget)
{
	Vec2 size;
	int* keys;
}

fn Vec2 KeyCountProbe.layout(&self, Element* elem, Constraints c) @dynamic => c.constrain(self.size);

fn bool KeyCountProbe.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (event.down && self.keys) (*self.keys)++;
	return true;
}

fn void tag_and_user_data_roundtrip() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	ClickPayload payload = { .code = 42 };
	Element* a = ui.@node((Rectangle) { .size = { 20, 20 } }).with_tag(7).with_data(&payload);
	Element* b = ui.@node((Rectangle) { .size = { 20, 20 } });
	ui.build(ui.@node((Stack) { }, a, b));
	ui.flush();

	test::eq(a.tag, (usz)7);
	test::eq(a.data_as(ClickPayload)!!.code, 42);
	test::@error(b.data_as(ClickPayload), cui::BAD_USER_DATA);
	test::@error(a.data_as(int), cui::BAD_USER_DATA);
}

fn void subtree_opacity_multiplies_and_skips_relayout() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	int layouts;
	int paints;
	Element* grad = ui.@node(
		(GradientProbe) {
			.size = { 50, 20 },
			.from = { 1, 0, 0, 1 },
			.to = { 0, 0, 1, 0.8 },
		}
	);
	Element* probe = ui.@node((Probe) { .pref = { 50, 20 }, .layouts = &layouts, .paints = &paints });
	Element* tex = ui.@node(
		(Rectangle) {
			.size = { 20, 20 },
			.style = { .texture = (Texture)2, .uv = { 0.25, 0.25, 0.75, 0.75 } },
		}
	);
	Element* child = ui.@node((Column) { }, grad, probe, tex).with_opacity(0.5);
	Element* outer = ui.@node((Column) { }, child).with_opacity(0.5);

	ui.build(ui.@node((Stack) { }, outer));
	ui.flush();

	test::eq(layouts, 1);
	test::eq(paints, 1);

	// Effective opacity is 0.5 * 0.5 = 0.25.
	Drawing gd = ui.canvas.drawings[grad.first_drawing];
	test::eq(gd.flags, DrawingFlags.GRADIENT_LINEAR);
	test::eq_approx(gd.color.w, 0.25, 4);
	test::eq_approx(gd.extra.w, 0.20, 4); // 0.8 * 0.25

	// UV sub-rect in extra must NOT be scaled by opacity.
	Drawing td = ui.canvas.drawings[tex.first_drawing];
	test::eq_approx(td.color.w, 0.25, 4); // defaulted WHITE * opacity
	test::eq_approx(td.extra.x, 0.25, 4);
	test::eq_approx(td.extra.z, 0.75, 4);
	test::eq_approx(td.extra.w, 0.75, 4);

	// Changing opacity re-emits without relayout or repaint.
	outer.set_opacity(0.0);
	ui.flush();
	test::eq(layouts, 1);
	test::eq(paints, 1);
	test::eq(grad.drawing_count, 0);
	test::eq(tex.drawing_count, 0);
}

fn void disabled_subtree_dims_once_and_blocks_interaction_but_lets_scroll_bubble() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	int enters;
	int leaves;
	int clicks;
	int parent_clicks;
	int key_hits;

	EventRecord parent_rec;
	Element* btn = ui.@node(
		(HoverCountProbe) {
			.size = { 80, 40 },
			.enters = &enters,
			.leaves = &leaves,
			.clicks = &clicks,
		}
	);
	Element* key_box = ui.@node((KeyCountProbe) { .size = { 80, 40 }, .keys = &key_hits });
	Element* rect_inner = ui.@node((Rectangle) { .size = { 80, 40 }, .style = { .color = cui::WHITE } }).with_disabled(true);
	Element* group = ui.@node((Column) { }, btn, key_box, rect_inner);
	Element* parent = ui.@node((EventProbe) { .pref = { 200, 120 }, .rec = &parent_rec }, group);
	Scroll scroll = { .size = { 200, 60 } };
	ui.build(ui.@node((Stack) { }, ui.@node(&scroll, parent)));
	ui.flush();

	// Hover and focus before disabling.
	cui_tests::frame(ui, { 10, 10 });
	test::eq(enters, 1);
	test::eq(ui.cursor, Cursor.POINTING_HAND);
	key_box.request_focus();

	// Disabling notifies hovered widget with on_hover(false) and forgets focus.
	group.set_disabled(true);
	ui.flush();
	test::eq(leaves, 1);
	test::@check(ui.focused == parent);
	// Nested disabled child must NOT double-dim.
	Drawing inner_draw = ui.canvas.drawings[rect_inner.first_drawing];
	test::eq_approx(inner_draw.color.w, cui::DISABLED_OPACITY, 4);

	// Clicks on disabled button do not fire button or leak to EventProbe parent.
	parent_clicks = parent_rec.presses;
	cui_tests::frame(ui, { 10, 10 }, left: true);
	cui_tests::frame(ui, { 10, 10 }, left: false);
	test::eq(clicks, 0);
	test::eq(parent_rec.presses, parent_clicks);
	test::eq(ui.cursor, Cursor.ARROW);

	// Hover remains tracked on disabled element so enclosing Tooltip can still read it.
	test::@check(ui.hovered == btn);

	// Wheel scroll still bubbles past disabled elements to Scroll.
	float before_scroll = scroll.scroll_offset;
	cui_tests::frame(ui, { 10, 10 }, scroll: -1.0);
	test::@check(scroll.scroll_offset > before_scroll);

	// Focused disabled key probe receives no key events.
	key_box.request_focus();
	cui_tests::frame(ui, { 10, 10 }, keys: { Key.A });
	test::eq(key_hits, 0);
}

fn void text_outline_and_shadow_emit_expected_drawings() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* label = ui.@node(
		(Label) {
			.text = "A",
			.size = 24.0,
			.color = cui::WHITE,
			.outline_width = 2.0,
			.outline_color = { 0, 0, 0, 1 },
			.shadow_offset = { 2, 3 },
			.shadow_color = { 0, 0, 0, 0.5 },
		}
	);
	ui.build(ui.@node((Stack) { }, label));
	ui.flush();

	test::eq(label.drawing_count, 2);
	Drawing shadow = ui.canvas.drawings[label.first_drawing];
	Drawing fg     = ui.canvas.drawings[label.first_drawing + 1];

	test::eq(shadow.kind, DrawingKind.GLYPH);
	test::eq(fg.kind, DrawingKind.GLYPH);
	test::eq_approx(shadow.color.w, 0.5, 4);
	test::eq_approx((double)shadow.corner.x - (double)fg.corner.x, 2.0, 3);
	test::eq_approx((double)shadow.corner.y - (double)fg.corner.y, 3.0, 3);
	test::@check(fg.border_width > 0.0f);
	test::@check(fg.border_width <= 0.45f);
	test::eq_approx(fg.border_color.w, 1.0, 4);
}

fn void textured_rect_and_ellipse_support_tint_and_uv_subrect() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	Color tint = { 1.0, 0.5, 0.25, 0.8 };
	Vec4 sub   = { 0.0, 0.5, 0.5, 1.0 };
	Element* rect = ui.@node((Rectangle) { .size = { 40, 40 }, .style = { .texture = (Texture)3, .color = tint, .uv = sub } });
	Element* plain = ui.@node((Rectangle) { .size = { 40, 40 }, .style = { .texture = (Texture)3 } });
	ui.build(ui.@node((Stack) { }, rect, plain));
	ui.flush();

	Drawing rd = ui.canvas.drawings[rect.first_drawing];
	test::eq_approx(rd.color.x, 1.0, 4);
	test::eq_approx(rd.color.y, 0.5, 4);
	test::eq_approx(rd.color.w, 0.8, 4);
	test::eq_approx(rd.extra.y, 0.5, 4);
	test::eq_approx(rd.extra.z, 0.5, 4);

	Drawing pd = ui.canvas.drawings[plain.first_drawing];
	test::eq(pd.color, (Vec4)cui::WHITE);
}
