// ProgressBar, RadialGauge, and DragFloat widget tests.
module cui_tests::progress_drag;
import cui;
import cui_tests;
import std::core::test;
import std::math;

int g_drag_changes @local;
int g_drag_commits @local;
float g_drag_last @local;

fn void on_drag_change(Ui* ui, float v) @local
{
	g_drag_changes++;
	g_drag_last = v;
}

fn void on_drag_commit(Ui* ui, float v) @local
{
	g_drag_commits++;
	g_drag_last = v;
}

fn void progress_bar_continuous_ghost_gradient_and_segmented() @test
{
	Ui* ui = cui::new_ui({ 300.0, 200.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* cont = ui.@node((ProgressBar) { .size = { 200, 20 }, .value = 0.4, .ghost = 0.75 });
	Element* segs = ui.@node((ProgressBar) { .size = { 200, 16 }, .value = 0.5, .ghost = 0.75, .segments = 4 });
	Element* clamped = ui.@node((ProgressBar) { .size = { 100, 12 }, .value = 2.0 });
	ui.build(ui.@node((Column) { .gap = 4 }, cont, segs, clamped));
	ui.flush();

	// Continuous: track + ghost + gradient fill
	test::eq(cont.drawing_count, 3);
	test::eq_approx(ui.canvas.drawings[cont.first_drawing + 1].size.x, 150.0, 3);
	Drawing fill = ui.canvas.drawings[cont.first_drawing + 2];
	test::eq_approx(fill.size.x, 80.0, 3);
	test::eq(fill.flags, DrawingFlags.GRADIENT_LINEAR);

	// Segmented: 4 pips (2 filled, 2 ghost/track)
	test::eq(segs.drawing_count, 4);
	test::eq(ui.canvas.drawings[segs.first_drawing].color, (Vec4)widgets::DEFAULT_PROGRESS_BAR_STYLE.fill);
	test::eq(ui.canvas.drawings[segs.first_drawing + 2].color, (Vec4)widgets::DEFAULT_PROGRESS_BAR_STYLE.ghost);
	test::eq(ui.canvas.drawings[segs.first_drawing + 3].color, (Vec4)widgets::DEFAULT_PROGRESS_BAR_STYLE.track);

	// Clamped to 1.0
	test::eq_approx(ui.canvas.drawings[clamped.first_drawing + 1].size.x, 100.0, 3);
}

fn void radial_gauge_draws_track_and_arc_sweep() @test
{
	Ui* ui = cui::new_ui({ 200.0, 200.0 });
	defer ui.free();

	Element* def_g = ui.@node((RadialGauge) { .value = 0.25 });
	Element* cus_g = ui.@node((RadialGauge) { .value = 0.5, .custom_start = true, .start_angle = 0.0 });
	ui.build(ui.@node((Row) { .gap = 8 }, def_g, cus_g));
	ui.flush();

	test::eq(def_g.drawing_count, 2);
	Drawing d_arc = ui.canvas.drawings[def_g.first_drawing + 1];
	test::eq(d_arc.kind, DrawingKind.ARC);
	test::eq_approx(d_arc.params.y, -math::HALF_PI, 4);
	test::eq_approx(d_arc.params.z, math::HALF_PI, 4);

	Drawing c_arc = ui.canvas.drawings[cus_g.first_drawing + 1];
	test::eq_approx(c_arc.params.y, 0.0, 4);
	test::eq_approx(c_arc.params.z, math::PI, 4);
}

fn void drag_float_scrub_shift_ctrl_and_escape_cancel() @test
{
	g_drag_changes = 0;
	g_drag_commits = 0;

	Ui* ui = cui::new_ui({ 300.0, 100.0 });
	defer ui.free();

	Element* field = ui.@node(
		(DragFloat) {
			.label = "X",
			.value = 10.0,
			.speed = 0.5,
			.size = { 160, 24 },
			.on_change = &on_drag_change,
			.on_commit = &on_drag_commit,
		}
	);
	DragFloat* df = field.widget_as(DragFloat);
	ui.build(ui.@node((Stack) { }, field));
	ui.flush();

	// Scrub +20 px at speed 0.5 => +10.0 => 20.0
	ui.drag({ 40.0, 12.0 }, { 60.0, 12.0 }, steps: 4);
	test::eq_approx(df.value, 20.0, 3);
	test::@check(g_drag_changes > 0);
	test::eq(g_drag_commits, 1);

	// Shift fine scrub: +20 px * 0.05 => +1.0 => 21.0
	ui.drag({ 40.0, 12.0 }, { 60.0, 12.0 }, steps: 4, held: { Key.LEFT_SHIFT });
	test::eq_approx(df.value, 21.0, 3);

	// Ctrl snap to integer step (1.0): +23 px * 0.5 = 11.5 -> 32.5 -> snaps to 33.0
	ui.drag({ 40.0, 12.0 }, { 63.0, 12.0 }, steps: 4, held: { Key.LEFT_CTRL });
	test::eq_approx(df.value, 33.0, 3);

	// Esc during drag cancels and restores pre-drag value without committing.
	int commits_before = g_drag_commits;
	ui.synth({ .mouse = { 40.0, 12.0 }, .buttons = { true, false, false } });
	ui.synth({ .mouse = { 80.0, 12.0 }, .buttons = { true, false, false } });
	test::@check(df.value > 33.0f);
	ui.synth({ .mouse = { 80.0, 12.0 }, .buttons = { true, false, false }, .keys_down = { Key.ESCAPE } });
	ui.synth({ .mouse = { 80.0, 12.0 } });
	test::eq_approx(df.value, 33.0, 3);
	test::eq(g_drag_commits, commits_before);
}

fn void drag_float_click_to_edit_commit_cancel_and_blur() @test
{
	g_drag_changes = 0;
	g_drag_commits = 0;

	Ui* ui = cui::new_ui({ 300.0, 100.0 });
	defer ui.free();

	Element* other = ui.@node((Rectangle) { .size = { 40, 24 } });
	Element* field = ui.@node(
		(DragFloat) {
			.value = 5.0,
			.min = 0.0,
			.max = 100.0,
			.size = { 120, 24 },
			.on_change = &on_drag_change,
			.on_commit = &on_drag_commit,
		}
	);
	DragFloat* df = field.widget_as(DragFloat);
	ui.build(ui.@node((Row) { .gap = 10 }, field, other));
	ui.flush();

	// Single click enters edit mode with value selected; typing replaces it.
	ui.click({ 40.0, 12.0 });
	test::@check(df.editing);
	ui.type_text("42.5abc"); // non-numeric chars filtered
	ui.press_keys({ Key.RETURN });
	test::@check(!df.editing);
	test::eq_approx(df.value, 42.5, 3);
	test::eq(g_drag_commits, 1);

	// Escape cancels edits.
	ui.click({ 40.0, 12.0 });
	ui.type_text("99");
	ui.press_keys({ Key.ESCAPE });
	test::@check(!df.editing);
	test::eq_approx(df.value, 42.5, 3);

	// Clicking elsewhere blurs and commits, clamping to max = 100.
	ui.click({ 40.0, 12.0 });
	ui.type_text("150");
	ui.click({ 145.0, 12.0 });
	test::@check(!df.editing);
	test::eq_approx(df.value, 100.0, 3);
	test::eq(g_drag_commits, 2);
}
