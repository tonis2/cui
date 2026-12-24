// Key formatting, KeybindButton, VecField, and ColorPicker unit tests.
module cui_tests::inspector_widgets;
import cui;
import cui::widgets;
import cui_tests;
import std::core::test;
import std::math;

int g_kb_changes @local;
Key g_kb_key @local;
Modifiers g_kb_mods @local;

fn void on_kb_change(Ui* ui, Key key, Modifiers mods) @local
{
	g_kb_changes++;
	g_kb_key = key;
	g_kb_mods = mods;
}

int g_vec_changes @local;
int g_vec_commits @local;
Vec4 g_vec_last @local;

fn void on_vec_change(Ui* ui, Vec4 v) @local
{
	g_vec_changes++;
	g_vec_last = v;
}

fn void on_vec_commit(Ui* ui, Vec4 v) @local
{
	g_vec_commits++;
	g_vec_last = v;
}

int g_col_changes @local;
int g_col_commits @local;
Color g_col_last @local;

fn void on_col_change(Ui* ui, Color c) @local
{
	g_col_changes++;
	g_col_last = c;
}

fn void on_col_commit(Ui* ui, Color c) @local
{
	g_col_commits++;
	g_col_last = c;
}

fn void key_formatting_handles_plain_chords_modifiers_and_empty() @test
{
	char[64] buf;
	test::eq(cui::key_name(Key.ESCAPE), "Esc");
	test::eq(cui::key_name(Key.RETURN), "Enter");
	test::eq(cui::key_name(Key.KP_RETURN), "Num Enter");
	test::eq(cui::key_name(Key.EMPTY), "");

	test::eq(cui::format_chord(Key.EMPTY, { }, buf[..]), "Unbound");
	test::eq(cui::format_chord(Key.EMPTY, { }, buf[..], "None"), "None");
	test::eq(cui::format_chord(Key.K, { .ctrl = true, .shift = true }, buf[..]), "Ctrl+Shift+K");
	test::eq(cui::format_chord(Key.LEFT_SHIFT, { .shift = true }, buf[..]), "LShift");
}

fn void keybind_button_captures_chords_blocks_tab_cancels_and_clears() @test
{
	g_kb_changes = 0;
	g_kb_key = Key.EMPTY;
	g_kb_mods = { };

	Ui* ui = cui::new_ui({ 300.0, 100.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* kb_elem = ui.@node(
		(KeybindButton) {
			.key = Key.SPACE,
			.chord = true,
			.clearable = true,
			.size = { 120, 26 },
			.on_change = &on_kb_change,
		}
	);
	Element* other = ui.@node((Button) { .label = "Other", .size = { 60, 26 } });
	KeybindButton* kb = kb_elem.widget_as(KeybindButton);
	ui.build(ui.@node((Row) { .gap = 10 }, kb_elem, other));
	ui.flush();

	// Click enters listening mode.
	ui.click({ 40.0, 13.0 });
	test::@check(kb.listening);

	// Tab is captured instead of advancing focus.
	ui.press_keys({ Key.TAB });
	test::@check(!kb.listening);
	test::eq(kb.key, Key.TAB);
	test::eq(ui.focused, kb_elem);
	test::eq(g_kb_changes, 1);

	// Escape cancels without changing binding.
	ui.click({ 40.0, 13.0 });
	test::@check(kb.listening);
	ui.press_keys({ Key.ESCAPE });
	test::@check(!kb.listening);
	test::eq(kb.key, Key.TAB);
	test::eq(g_kb_changes, 1);

	// Modifier alone stays listening; adding K captures Ctrl+Shift+K.
	ui.click({ 40.0, 13.0 });
	ui.synth({ .mouse = { 40.0, 13.0 }, .keys_down = { Key.LEFT_CTRL } });
	test::@check(kb.listening);
	ui.synth({ .mouse = { 40.0, 13.0 }, .keys_down = { Key.LEFT_CTRL, Key.LEFT_SHIFT, Key.K } });
	ui.synth({ .mouse = { 40.0, 13.0 } });
	test::@check(!kb.listening);
	test::eq(g_kb_key, Key.K);
	test::@check(g_kb_mods.ctrl && g_kb_mods.shift && !g_kb_mods.alt);

	// Backspace clears binding when clearable.
	ui.click({ 40.0, 13.0 });
	ui.press_keys({ Key.BACKSPACE });
	test::@check(!kb.listening);
	test::eq(kb.key, Key.EMPTY);
	test::@check(kb.mods.none());
}

fn void vec_field_builds_axes_scrubs_and_patches_in_place() @test
{
	g_vec_changes = 0;
	g_vec_commits = 0;
	g_vec_last = { };

	Ui* ui = cui::new_ui({ 400.0, 100.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* vf_elem = ui.@node(
		(VecField) {
			.label = "Pos",
			.label_width = 40.0,
			.value = { 1.0, 2.0, 3.0, 0.0 },
			.speed = 0.5,
			.size = { 340.0, 24.0 },
			.on_change = &on_vec_change,
			.on_commit = &on_vec_commit,
		}
	);
	VecField* vf = vf_elem.widget_as(VecField);
	test::eq(vf.count(), 3u);

	ui.build(ui.@node((Stack) { }, vf_elem));
	ui.flush();

	Element* row = vf_elem.children[0];
	test::eq(row.children.len(), 4); // caption + 3 Expanded DragFloats
	Element* x_df = row.children[1].children[0];
	Vec2 x_center = x_df.drive_target().center();

	ui.drag(x_center, x_center + (Vec2){ 20.0, 0.0 }, steps: 4);
	test::eq_approx((double)vf.value.x, 11.0, 3);
	test::eq_approx((double)vf.value.y, 2.0, 3);
	test::eq_approx((double)vf.value.z, 3.0, 3);
	test::@check(g_vec_changes > 0);
	test::eq(g_vec_commits, 1);

	vf.set_value(vf_elem, { 5.0, 6.0, 7.0, 0.0 });
	test::eq_approx((double)x_df.widget_as(DragFloat).value, 5.0, 3);
	test::eq_approx((double)row.children[2].children[0].widget_as(DragFloat).value, 6.0, 3);
	test::eq_approx((double)row.children[3].children[0].widget_as(DragFloat).value, 7.0, 3);
}

fn void color_helpers_roundtrip_and_validate_hex() @test
{
	Color src = { 0.8f, 0.3f, 0.5f, 0.75f };
	Vec3 hsv = widgets::rgb_to_hsv(src);
	Color back = widgets::hsv_to_rgb(hsv.x, hsv.y, hsv.z, 0.75f);
	test::eq_approx((double)((Vec4)back).x, 0.8, 3);
	test::eq_approx((double)((Vec4)back).y, 0.3, 3);
	test::eq_approx((double)((Vec4)back).z, 0.5, 3);

	char[16] buf;
	test::eq(widgets::format_hex_color({ 1.0, 0.0, 0.5, 1.0 }, buf[..], false), "#FF0080");
	test::eq(widgets::format_hex_color({ 1.0, 0.0, 0.5, 0.5 }, buf[..], true), "#FF008080");

	Color c3 = widgets::parse_hex_color("#f0a")!!;
	test::eq_approx((double)((Vec4)c3).x, 1.0, 3);
	test::eq_approx((double)((Vec4)c3).y, 0.0, 3);
	test::eq_approx((double)((Vec4)c3).z, 170.0 / 255.0, 3);

	Color c8 = widgets::parse_hex_color("112233ff")!!;
	test::eq_approx((double)((Vec4)c8).x, 17.0 / 255.0, 3);
	test::eq_approx((double)((Vec4)c8).w, 1.0, 3);

	test::@error(widgets::parse_hex_color("#12"), widgets::INVALID_COLOR);
	test::@error(widgets::parse_hex_color("#zzzzzz"), widgets::INVALID_COLOR);
}

fn void color_picker_sv_drag_preserves_hue_and_hex_edits() @test
{
	g_col_changes = 0;
	g_col_commits = 0;

	Ui* ui = cui::new_ui({ 300.0, 300.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* cp_elem = ui.@node(
		(ColorPicker) {
			.value = { 0.0, 1.0, 0.0, 1.0 }, // hue 120 deg
			.on_change = &on_col_change,
			.on_commit = &on_col_commit,
		}
	);
	ColorPicker* cp = cp_elem.widget_as(ColorPicker);
	ui.build(ui.@node((Stack) { }, cp_elem));
	ui.flush();

	test::eq_approx((double)cp.hue, 120.0, 1);

	// Drag SV handle to bottom-left corner (sat=0, val=0): hue must stay at 120 deg.
	ui.drag({ 100.0, 50.0 }, { 10.0, 150.0 }, steps: 4);
	test::eq_approx((double)cp.hue, 120.0, 1);
	test::eq_approx((double)cp.val, 0.0, 2);
	test::@check(g_col_changes > 0);
	test::eq(g_col_commits, 1);

	// Click hex box near bottom row and enter #FF0000FF.
	float hex_y = cp_elem.size.y - 22.0f;
	ui.click({ 140.0, hex_y });
	test::@check(cp.editing);
	ui.type_text("#FF0000FF");
	ui.press_keys({ Key.RETURN });
	test::@check(!cp.editing);
	test::eq_approx((double)((Vec4)cp.value).x, 1.0, 2);
	test::eq_approx((double)((Vec4)cp.value).y, 0.0, 2);
	test::eq_approx((double)((Vec4)cp.value).z, 0.0, 2);

	// Cancel hex edit with Escape.
	ui.click({ 140.0, hex_y });
	ui.type_text("#0000FFFF");
	ui.press_keys({ Key.ESCAPE });
	test::eq_approx((double)((Vec4)cp.value).x, 1.0, 2);
	test::eq_approx((double)((Vec4)cp.value).z, 0.0, 2);
}
