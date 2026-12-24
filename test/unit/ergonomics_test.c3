// Unit tests for ergonomics upgrades: owned build allocations, tags/values,
// null builds, utility widgets, CrossAlign.STRETCH, *_elem callbacks,
// declarative TextField options, and lazy Selection initialization.
module cui_tests::ergonomics;
import cui;
import cui::widgets;
import cui_tests;
import std::core::test;
import std::math;

struct TabRef
{
	bool secondary;
	sz index;
}

struct BuildState
{
	bool show;
	int version;
	String[] options;
}

struct DynamicHost (Widget)
{
	String last_fmt;
	String last_str;
	String[] last_slice;
	bool show_child;
	bool return_null;
}

fn Element* DynamicHost.build(&self, Element* elem) @dynamic
{
	BuildState* st = elem.watch(BuildState)!!;
	if (self.return_null || !st.show) return null;
	String formatted;
	String kept;
	String[] slice_copy;
	@pool()
	{
		formatted = elem.fmt("ver-%d", st.version);
		kept = elem.keep_str(string::tformat("kept-%d", st.version));
		String[2] temp = { string::tformat("a-%d", st.version), string::tformat("b-%d", st.version) };
		slice_copy = elem.keep_slice(temp[..]);
		// Copy slice entries through elem.keep_str so they outlive @pool() too.
		slice_copy[0] = elem.keep_str(slice_copy[0]);
		slice_copy[1] = elem.keep_str(slice_copy[1]);
	};
	self.last_fmt = formatted;
	self.last_str = kept;
	self.last_slice = slice_copy;
	return @subtree(elem.ui)
	{
		@node((Rectangle) { .size = { 120, 40 } });
	};
}

struct PassthroughBox (Widget)
{
	char _placeholder;
}

fn Vec2 PassthroughBox.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return elem.layout_passthrough(constraints);
}

struct ClickCounters
{
	int clicks;
	int presses;
	int right_clicks;
	int double_clicks;
	Element* last_elem;
}

ClickCounters g_click;

fn void on_click_ui(Ui* ui) @local
{
	g_click.clicks++;
}

fn void on_press_elem(Element* elem) @local
{
	g_click.presses++;
	g_click.last_elem = elem;
}

fn void on_right_elem(Element* elem) @local
{
	g_click.right_clicks++;
	g_click.last_elem = elem;
}

fn void on_double_elem(Element* elem) @local
{
	g_click.double_clicks++;
	g_click.last_elem = elem;
}

fn Element* build_status_fn(Element* elem) @local
{
	BuildState* st = elem.watch(BuildState)!!;
	if (!st.show) return null;
	String text = elem.fmt("Status #%d", st.version);
	return @subtree(elem.ui)
	{
		@node((Label) { .text = text, .size = 14 });
	};
}

struct ElemCbLog
{
	Element* elem;
	bool bval;
	float fval;
	usz idx;
	String text;
	Vec4 vec;
	Color col;
	Key key;
	Modifiers mods;
	int count;
}

ElemCbLog g_cb;

fn void on_toggle_e(Element* elem, bool v) @local
{
	g_cb.elem = elem;
	g_cb.bval = v;
	g_cb.count++;
}

fn void on_slide_e(Element* elem, float v) @local
{
	g_cb.elem = elem;
	g_cb.fval = v;
	g_cb.count++;
}

fn void on_index_e(Element* elem, usz idx) @local
{
	g_cb.elem = elem;
	g_cb.idx = idx;
	g_cb.count++;
}

fn void on_text_e(Element* elem, String text) @local
{
	g_cb.elem = elem;
	g_cb.text = text;
	g_cb.count++;
}

fn void on_vec_e(Element* elem, Vec4 v) @local
{
	g_cb.elem = elem;
	g_cb.vec = v;
	g_cb.count++;
}

fn void on_color_e(Element* elem, Color c) @local
{
	g_cb.elem = elem;
	g_cb.col = c;
	g_cb.count++;
}

fn void on_keybind_e(Element* elem, Key k, Modifiers m) @local
{
	g_cb.elem = elem;
	g_cb.key = k;
	g_cb.mods = m;
	g_cb.count++;
}

fn void on_bg_press(Element* elem) @local
{
	g_click.presses++;
	g_click.last_elem = elem;
}

fn void owned_build_allocs_survive_pool_and_reset_on_rebuild() @test
{
	BuildState state = { .show = true, .version = 1 };
	Ui* ui = cui::new_ui({ 300, 200 });
	defer ui.free();
	ui.provide(&state);

	Element* host_el = ui.@node((DynamicHost) { });
	ui.build(host_el);
	ui.flush();

	DynamicHost* host = host_el.widget_as(DynamicHost);
	test::eq(host.last_fmt, "ver-1");
	test::eq(host.last_str, "kept-1");
	test::eq(host.last_slice.len, (sz)2);
	test::eq(host.last_slice[0], "a-1");
	test::eq(host.last_slice[1], "b-1");
	test::@check(host_el.build_allocs.len() > 0);

	// Rebuild clears prior allocations and produces fresh owned values.
	state.version = 2;
	ui.invalidate(BuildState);
	ui.flush();
	test::eq(host.last_fmt, "ver-2");
	test::eq(host.last_str, "kept-2");
	test::eq(host.last_slice[0], "a-2");
	test::eq(host.last_slice[1], "b-2");

	// Empty helpers allocate nothing.
	host_el.clear_owned();
	test::eq(host_el.build_allocs.len(), (sz)0);
	test::eq(host_el.keep_str(""), "");
	int[] empty_ints = { };
	int[] kept_empty = host_el.keep_slice(empty_ints[..]);
	test::eq(kept_empty.len, (sz)0);
	test::eq(host_el.build_allocs.len(), (sz)0);
}

fn void find_tag_distinguishes_zero_from_unset_and_walks_ancestors() @test
{
	Ui* ui = cui::new_ui({ 300, 100 });
	defer ui.free();

	Element* untagged = ui.@node((Rectangle) { .size = { 10, 10 } });
	Element* child_a = ui.@node((Rectangle) { .size = { 10, 10 } });
	Element* child_b = ui.@node((Rectangle) { .size = { 10, 10 } });
	Element* row_zero = ui.@node((Row) { }, child_a, child_b).with_tag(0);
	Element* child_override = ui.@node((Rectangle) { .size = { 10, 10 } }).with_tag(42);
	row_zero.append(child_override);
	ui.build(ui.@node((Column) { }, untagged, row_zero));
	ui.flush();

	test::@error(untagged.find_tag(), cui::TAG_NOT_FOUND);
	test::eq(child_a.find_tag()!!, (usz)0);
	test::eq(child_b.find_tag()!!, (usz)0);
	test::eq(child_override.find_tag()!!, (usz)42);
}

fn void with_value_and_ancestor_data_survive_rebuild_and_overwrite() @test
{
	BuildState state = { .show = true, .version = 1 };
	Ui* ui = cui::new_ui({ 300, 100 });
	defer ui.free();
	ui.provide(&state);

	Element* btn = ui.@node((Button) { .size = { 40, 24 } });
	Element* host = ui.@node((DynamicHost) { }).with_value((TabRef) { .secondary = true, .index = 3 });
	Element* row = ui.@node((Row) { }, host, btn).with_value((TabRef) { .secondary = false, .index = 7 });
	ui.build(row);
	ui.flush();

	// Overwrite owned value, then overwrite with borrowed data; neither crashes.
	host.with_value((TabRef) { .secondary = true, .index = 9 });
	test::eq(host.data_as(TabRef)!!.index, (sz)9);
	test::eq(btn.ancestor_data(TabRef)!!.secondary, false);
	test::eq(btn.ancestor_data(TabRef)!!.index, (sz)7);

	// Composite rebuild preserves its own attached value.
	state.version = 2;
	ui.invalidate(BuildState);
	ui.flush();
	test::eq(host.data_as(TabRef)!!.index, (sz)9);
	test::@error(btn.ancestor_data(BuildState), cui::BAD_USER_DATA);

	TabRef borrowed = { .secondary = true, .index = 99 };
	host.with_data(&borrowed);
	test::@check(!host.owns_user_data);
	test::eq(host.data_as(TabRef)!!.index, (sz)99);
}

fn void layout_passthrough_handles_zero_and_one_child() @test
{
	Ui* ui = cui::new_ui({ 200, 100 });
	defer ui.free();

	Element* empty_wrap = ui.@node((PassthroughBox) { });
	Element* child = ui.@node((Rectangle) { .size = { 80, 30 } });
	Element* full_wrap = ui.@node((PassthroughBox) { }, child);
	ui.build(ui.@node((Column) { }, empty_wrap, full_wrap));
	ui.flush();

	test::eq(empty_wrap.size.x, 0.0f);
	test::eq(empty_wrap.size.y, 0.0f);
	test::eq(full_wrap.size.x, 80.0f);
	test::eq(full_wrap.size.y, 30.0f);
	test::eq(child.offset.x, 0.0f);
	test::eq(child.offset.y, 0.0f);
}

fn void build_returning_null_sizes_zero_and_passes_clicks_through() @test
{
	g_click = { };
	BuildState state = { .show = false, .version = 1 };
	Ui* ui = cui::new_ui({ 200, 100 });
	defer ui.free();
	ui.provide(&state);

	Element* bg = ui.@node((Button) { .size = { 200, 100 }, .on_press = &on_bg_press });
	Element* overlay = ui.@node((DynamicHost) { });
	ui.build(ui.@node((Stack) { }, bg, overlay));
	ui.flush();

	test::eq(overlay.children.len(), (sz)0);
	test::eq(overlay.size.x, 0.0f);
	test::eq(overlay.size.y, 0.0f);

	ui.click({ 10, 10 });
	test::eq(g_click.presses, 1);
	test::eq(g_click.last_elem, bg);

	// Flipping to non-null materializes subtree cleanly.
	state.show = true;
	ui.invalidate(BuildState);
	ui.flush();
	test::eq(overlay.children.len(), (sz)1);
	test::eq(overlay.size.x, 120.0f);
	test::eq(overlay.size.y, 40.0f);
}

fn void utility_widgets_empty_builder_center_constrained_card() @test
{
	BuildState state = { .show = true, .version = 5 };
	Ui* ui = cui::new_ui({ 400, 300 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;
	ui.provide(&state);

	Element* empty_el = ui.@node((Empty) { });
	Element* builder_el = ui.@node((Builder) { .build_fn = &build_status_fn });
	Element* centered_child = ui.@node((Rectangle) { .size = { 40, 20 } });
	Element* center_el = ui.@node((Center) { .size = { 100, 60 } }, centered_child);
	Element* constrained_child = ui.@node((Rectangle) { .size = { 300, 10 } });
	Element* constrained_el = ui.@node(
		(Constrained) { .min_size = { 0, 30 }, .max_size = { 120, 0 } },
		constrained_child
	);
	Element* card_child = ui.@node((Rectangle) { .size = { 50, 20 } });
	Element* card_el = ui.@node(
		(Card) { .min_size = { 140, 50 }, .max_size = { 200, 80 }, .insets = widgets::insets_all(10) },
		card_child
	);
	Element* card_big_child = ui.@node((Rectangle) { .size = { 260, 100 } });
	Element* card_capped = ui.@node(
		(Card) { .max_size = { 180, 60 }, .insets = widgets::insets_all(10) },
		card_big_child
	);

	ui.build(ui.@node((Column) { }, empty_el, builder_el, center_el, constrained_el, card_el, card_capped));
	ui.flush();

	test::eq(empty_el.size.x, 0.0f);
	test::eq(empty_el.size.y, 0.0f);
	test::@check(empty_el.ignores_pointer);

	test::eq(builder_el.children.len(), (sz)1);
	test::eq(builder_el.children[0].widget_as(Label).text, "Status #5");
	state.version = 6;
	ui.invalidate(BuildState);
	ui.flush();
	test::eq(builder_el.children[0].widget_as(Label).text, "Status #6");
	state.show = false;
	ui.invalidate(BuildState);
	ui.flush();
	test::eq(builder_el.children.len(), (sz)0);

	test::eq_approx(centered_child.offset.x, 30.0, delta: 0.01);
	test::eq_approx(centered_child.offset.y, 20.0, delta: 0.01);

	test::eq(constrained_el.size.x, 120.0f);
	test::eq(constrained_el.size.y, 30.0f);

	test::eq(card_el.size.x, 140.0f);
	test::eq(card_el.size.y, 50.0f);
	test::eq(card_capped.size.x, 180.0f);
	test::eq(card_capped.size.y, 60.0f);
}

fn void clickable_handles_left_right_double_keys_and_disabled() @test
{
	g_click = { };
	Ui* ui = cui::new_ui({ 300, 120 });
	defer ui.free();

	Element* target = ui.@node(
		(Clickable) {
			.on_click = &on_click_ui,
			.on_press = &on_press_elem,
			.on_right_click = &on_right_elem,
			.on_double_click = &on_double_elem,
		},
		ui.@node((Rectangle) { .size = { 100, 40 } })
	);
	Element* disabled_el = ui.@node(
		(Clickable) { .disabled = true, .on_click = &on_click_ui, .on_press = &on_press_elem },
		ui.@node((Rectangle) { .size = { 100, 40 } })
	);
	ui.build(ui.@node((Column) { .gap = 10 }, target, disabled_el));
	ui.flush();

	// Single left click.
	ui.click({ 20, 20 });
	test::eq(g_click.clicks, 1);
	test::eq(g_click.presses, 1);
	test::eq(g_click.last_elem, target);

	// Double click (second press within threshold).
	ui.click({ 20, 20 });
	test::eq(g_click.double_clicks, 1);

	// Right click.
	ui.synth({ .mouse = { 20, 20 }, .buttons = { false, true, false } });
	ui.synth({ .mouse = { 20, 20 } });
	test::eq(g_click.right_clicks, 1);

	// Keyboard activation when focused.
	target.request_focus();
	ui.press_keys({ Key.RETURN });
	ui.press_keys({ Key.SPACE });
	test::eq(g_click.clicks, 4);
	test::eq(g_click.presses, 4);

	// Disabled swallows clicks without firing callbacks.
	ui.click({ 20, 70 });
	test::eq(g_click.clicks, 4);
	test::eq(g_click.presses, 4);
}

fn void cross_align_stretch_works_for_column_and_row() @test
{
	Ui* ui = cui::new_ui({ 400, 400 });
	defer ui.free();

	// Column with fixed width stretches children and leaves Spacer at 0 width.
	Element* c1 = ui.@node((Rectangle) { .size = { 80, 30 } });
	Element* sp1 = ui.@node((Spacer) { .flex = 1.0, .min_size = 10 });
	Element* c2 = ui.@node((Expanded) { .flex = 1.0 }, ui.@node((Rectangle) { .size = { 40, 20 } }));
	Element* col_fixed = ui.@node(
		(Column) { .size = { 200, 150 }, .cross_align = CrossAlign.STRETCH },
		c1, sp1, c2
	);

	// Column with loose width stretches narrower child to widest sibling.
	Element* lw_narrow = ui.@node((Rectangle) { .size = { 50, 20 } });
	Element* lw_wide = ui.@node((Rectangle) { .size = { 160, 20 } });
	Element* col_wrap = ui.@node(
		(Column) { .cross_align = CrossAlign.STRETCH },
		lw_narrow, lw_wide
	);

	// Row with loose height stretches shorter child to tallest sibling.
	Element* r_short = ui.@node((Rectangle) { .size = { 40, 20 } });
	Element* r_tall = ui.@node((Rectangle) { .size = { 40, 70 } });
	Element* row_wrap = ui.@node(
		(Row) { .cross_align = CrossAlign.STRETCH },
		r_short, r_tall
	);

	// Row with fixed height stretches Expanded and leaves Spacer height 0.
	Element* r_sp = ui.@node((Spacer) { .flex = 1.0 });
	Element* r_exp = ui.@node((Expanded) { .flex = 1.0 }, ui.@node((Rectangle) { .size = { 20, 10 } }));
	Element* row_fixed = ui.@node(
		(Row) { .size = { 200, 50 }, .cross_align = CrossAlign.STRETCH },
		r_sp, r_exp
	);

	ui.build(ui.@node((Column) { .gap = 4 }, col_fixed, col_wrap, row_wrap, row_fixed));
	ui.flush();

	test::eq(c1.size.x, 200.0f);
	test::eq(sp1.size.x, 0.0f);
	test::eq(c2.size.x, 200.0f);
	test::eq(col_wrap.size.x, 160.0f);
	test::eq(lw_narrow.size.x, 160.0f);
	test::eq(row_wrap.size.y, 70.0f);
	test::eq(r_short.size.y, 70.0f);
	test::eq(r_sp.size.y, 0.0f);
	test::eq(r_exp.size.y, 50.0f);
}

fn void element_callbacks_deliver_owning_element_across_widgets() @test
{
	Ui* ui = cui::new_ui({ 600, 600 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	String[3] opts = { "One", "Two", "Three" };
	Element* cb_el = ui.@node((Checkbox) { .label = "Check", .on_change_elem = &on_toggle_e }).with_tag(1);
	Element* tg_el = ui.@node((ToggleButton) { .label = "Tog", .on_change_elem = &on_toggle_e }).with_tag(2);
	Element* ds_el = ui.@node((Disclosure) { .label = "Sec", .width = 160, .on_change_elem = &on_toggle_e },
		ui.@node((Rectangle) { .size = { 100, 20 } })).with_tag(3);
	Element* sl_el = ui.@node((Slider) { .min = 0, .max = 10, .value = 2, .size = { 240, 22 }, .on_change_elem = &on_slide_e, .on_commit_elem = &on_slide_e }).with_tag(4);
	Element* tf_el = ui.@node((TextField) { .width = 160, .on_change_elem = &on_text_e, .on_submit_elem = &on_text_e }).with_tag(5);
	Element* sg_el = ui.@node((Segmented) { .options = opts[..], .selected = 0, .on_change_elem = &on_index_e }).with_tag(6);
	Element* sel_el = ui.@node((Select) { .options = opts[..], .selected = 0, .width = 120, .on_change_elem = &on_index_e }).with_tag(7);
	Element* tab_el = ui.@node((Tabs) { .labels = opts[..], .active = 0, .size = { 200, 30 }, .on_change_elem = &on_index_e }).with_tag(8);
	Element* vf_el = ui.@node((VecField) { .components = 2, .value = { 1, 2, 0, 0 }, .size = { 200, 24 }, .on_change_elem = &on_vec_e }).with_tag(9);
	Element* cp_el = ui.@node((ColorPicker) { .value = { 1, 0, 0, 1 }, .on_change_elem = &on_color_e, .on_commit_elem = &on_color_e }).with_tag(10);
	Element* kb_el = ui.@node((KeybindButton) { .key = Key.A, .size = { 100, 26 }, .on_change_elem = &on_keybind_e }).with_tag(11);

	ui.build(ui.@node((Column) { .gap = 6 }, cb_el, tg_el, ds_el, sl_el, tf_el, sg_el, sel_el, tab_el, vf_el, cp_el, kb_el));
	ui.flush();

	g_cb = { };
	ui.click(cb_el.absolute + { 8, 8 });
	test::eq(g_cb.elem, cb_el);
	test::eq(g_cb.bval, true);

	g_cb = { };
	ui.click(tg_el.absolute + { 10, 10 });
	test::eq(g_cb.elem, tg_el);
	test::eq(g_cb.bval, true);

	g_cb = { };
	ui.click(ds_el.absolute + { 20, 12 });
	test::eq(g_cb.elem, ds_el);
	test::eq(g_cb.bval, true);

	g_cb = { };
	sl_el.request_focus();
	ui.press_keys({ Key.RIGHT_ARROW });
	test::eq(g_cb.elem, sl_el);
	test::@check(g_cb.count >= 1);

	g_cb = { };
	tf_el.request_focus();
	ui.type_text("hi");
	ui.press_keys({ Key.RETURN });
	test::eq(g_cb.elem, tf_el);
	test::eq(g_cb.text, "hi");
	test::eq(g_cb.count, 2);

	g_cb = { };
	sg_el.request_focus();
	ui.press_keys({ Key.RIGHT_ARROW });
	test::eq(g_cb.elem, sg_el);
	test::eq(g_cb.idx, (usz)1);

	// Select must pass the Select host element, not the transient SelectOption.
	g_cb = { };
	ui.click(sel_el.absolute + sel_el.size * 0.5f);
	DriveTarget opt_two = ui.find_text("Two")!!;
	ui.click(opt_two.center());
	test::eq(g_cb.elem, sel_el);
	test::eq(g_cb.idx, (usz)1);

	g_cb = { };
	tab_el.request_focus();
	ui.press_keys({ Key.RIGHT_ARROW });
	test::eq(g_cb.elem, tab_el);
	test::eq(g_cb.idx, (usz)1);

	// VecField must pass the VecField host element, not the inner DragFloat.
	g_cb = { };
	Vec2 x_center = vf_el.absolute + { 30, 12 };
	ui.drag(x_center, x_center + { 20, 0 });
	test::eq(g_cb.elem, vf_el);
	test::@check(g_cb.count >= 1);

	g_cb = { };
	cp_el.request_focus();
	ui.press_keys({ Key.LEFT_ARROW });
	test::eq(g_cb.elem, cp_el);
	test::@check(g_cb.count >= 1);

	g_cb = { };
	ui.click(kb_el.absolute + kb_el.size * 0.5f);
	ui.press_keys({ Key.B });
	test::eq(g_cb.elem, kb_el);
	test::eq(g_cb.key, Key.B);
}

fn void text_field_initial_text_auto_focus_and_select_on_focus() @test
{
	Ui* ui = cui::new_ui({ 300, 120 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* auto_el = ui.@node(
		(TextField) { .initial_text = "hello", .auto_focus = true, .select_on_focus = true, .width = 180 }
	);
	Element* second_el = ui.@node(
		(TextField) { .initial_text = "world", .select_on_focus = true, .width = 180 }
	);
	ui.build(ui.@node((Column) { .gap = 10 }, auto_el, second_el));
	ui.flush();

	TextField* auto_tf = auto_el.widget_as(TextField);
	TextField* second_tf = second_el.widget_as(TextField);
	test::eq(ui.focused, auto_el);
	test::eq(auto_tf.value(), "hello");
	test::@check(auto_tf.has_selection());
	test::eq(auto_tf.selected(), "hello");

	// Typing replaces selected initial text.
	ui.type_text("x");
	test::eq(auto_tf.value(), "x");

	// Clicking unfocused select_on_focus field selects all instead of placing caret.
	ui.click(second_el.absolute + { 20, 12 });
	test::eq(ui.focused, second_el);
	test::eq(second_tf.selected(), "world");

	// Second click while already focused places caret normally (collapses selection).
	ui.click(second_el.absolute + { 4, 12 });
	test::@check(!second_tf.has_selection());

	// Tabbing back onto auto_el re-selects all text.
	ui.press_keys({ Key.LEFT_SHIFT, Key.TAB });
	test::eq(ui.focused, auto_el);
	test::eq(auto_tf.selected(), "x");
}

fn void selection_lazy_init_survives_pool() @test
{
	Selection sel;
	@pool()
	{
		ulong[2] ids = { 10, 20 };
		sel.apply(SelectMode.REPLACE, ids[..]);
	};
	defer sel.free();
	test::eq(sel.len(), (usz)2);
	test::@check(sel.has(10));
	test::@check(sel.has(20));
}
