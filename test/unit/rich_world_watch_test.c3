// TextSystem fallback/ascent, RichText, WorldAnchor, and WatchLabel unit tests.
module cui_tests::rich_world_watch;
import cui;
import cui::icons;
import cui::widgets;
import cui_tests;
import std::core::string;
import std::core::test;
import std::math;

struct HealthModel
{
	int hp;
}

int g_watch_layout_runs @local;

fn String health_text(Element* elem) @local
{
	g_watch_layout_runs++;
	HealthModel* m = elem.watch(HealthModel)!!;
	return string::format(mem, "%d", m.hp);
}

fn void text_system_ascent_and_fallback_chain() @test
{
	Ui* ui = cui::new_ui({ 300.0, 100.0 });
	defer ui.free();
	FontId primary = ui.load_font("test/assets/DejaVuSans.ttf")!!;
	FontId fallback = ui.load_font("test/assets/DejaVuSans.ttf")!!;

	test::@check(ui.text.ascent(primary, 16.0f) > 0.0f);
	test::eq(ui.text.ascent(99, 16.0f), 0.0f);

	Vec2 before = ui.text.measure(primary, "Hello", 16.0f);
	ui.add_font_fallback(fallback);
	ui.add_font_fallback(fallback); // deduped
	test::eq(ui.text.fallbacks.len(), 1);
	Vec2 after = ui.text.measure(primary, "Hello", 16.0f);
	test::eq_approx((double)before.x, (double)after.x, 3);

	ui.clear_font_fallbacks();
	test::eq(ui.text.fallbacks.len(), 0);
}

fn void rich_text_wrap_icons_and_layout_stable_typewriter() @test
{
	Ui* ui = cui::new_ui({ 200.0, 200.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	TextSpan[3] spans = {
		{ .text = "Hello ", .color = { 1, 1, 1, 1 } },
		{ .icon = icons::CHECK, .icon_size = 14.0f, .color = { 0, 1, 0, 1 } },
		{ .text = "\nSecond line", .color = { 1, 0.8, 0.2, 1 } },
	};

	Element* rt_elem = ui.@node((RichText) { .spans = spans[..], .size = 14.0f });
	RichText* rt = rt_elem.widget_as(RichText);
	ui.build(ui.@node((Column) { }, rt_elem));
	ui.flush();

	Vec2 full_size = rt_elem.size;
	usz full_drawings = (usz)rt_elem.drawing_count;
	test::@check(full_size.y > 20.0f);
	test::@check(full_drawings > 5);
	test::eq(rt.total_chars(), (usz)18); // "Hello " (6) + icon (1) + "Second line" (11)

	// Start typewriter: layout size stays identical while drawing count drops to 0.
	rt.start_typewriter(rt_elem, chars_per_sec: 10.0f);
	ui.flush();
	test::eq_approx((double)rt_elem.size.x, (double)full_size.x, 3);
	test::eq_approx((double)rt_elem.size.y, (double)full_size.y, 3);
	test::eq(rt_elem.drawing_count, 0);
	test::@check(!rt.is_revealed());

	// Advance 0.5s => 5 chars revealed.
	ui.process_input({ }, 0.5f);
	ui.flush();
	test::eq(rt.visible_chars, (usz)5);
	test::@check(rt_elem.drawing_count > 0 && (usz)rt_elem.drawing_count < full_drawings);

	rt.reveal_all(rt_elem);
	ui.flush();
	test::@check(rt.is_revealed());
	test::eq((usz)rt_elem.drawing_count, full_drawings);
}

fn void project_world_point_front_behind_and_clamp() @test
{
	Matrix4f proj = matrix::perspective{float}(math::deg_to_rad(60.0f), 16.0f / 9.0f, 0.1f, 100.0f);
	Matrix4f view = matrix::look_at{float}({ 0, 0, 5 }, { 0, 0, 0 }, { 0, 1, 0 });
	Matrix4f vp = proj * view;
	Vec2 vp_sz = { 800.0, 600.0 };

	ProjectedPoint center = widgets::project_world_point({ 0, 0, 0 }, vp, vp_sz);
	test::@check(center.in_front && !center.off_screen);
	test::eq_approx((double)center.screen.x, 400.0, 1);
	test::eq_approx((double)center.screen.y, 300.0, 1);

	ProjectedPoint up_yup = widgets::project_world_point({ 0, 1, 0 }, vp, vp_sz, ndc_y_down: false);
	ProjectedPoint up_ydown = widgets::project_world_point({ 0, 1, 0 }, vp, vp_sz, ndc_y_down: true);
	test::@check(up_yup.screen.y < 300.0f);
	test::@check(up_ydown.screen.y > 300.0f);

	// Behind the camera and to the right (+X): clamping must stick to RIGHT edge (not invert left).
	ProjectedPoint behind_hidden = widgets::project_world_point({ 3, 0, 10 }, vp, vp_sz, clamp_to_edge: false);
	test::@check(!behind_hidden.in_front && behind_hidden.off_screen);

	ProjectedPoint behind_clamped = widgets::project_world_point({ 3, 0, 10 }, vp, vp_sz, clamp_to_edge: true, edge_margin: 16.0f);
	test::@check(!behind_clamped.in_front && behind_clamped.off_screen);
	test::eq_approx((double)behind_clamped.screen.x, 800.0 - 16.0, 1);
}

fn void world_anchor_watches_camera_and_hides_behind() @test
{
	Ui* ui = cui::new_ui({ 800.0, 600.0 });
	defer ui.free();

	Matrix4f proj = matrix::perspective{float}(math::deg_to_rad(60.0f), 4.0f / 3.0f, 0.1f, 100.0f);
	WorldCamera cam = { .view_proj = proj * matrix::look_at{float}({ 0, 0, 5 }, { 0, 0, 0 }, { 0, 1, 0 }) };
	ui.provide(&cam);

	Element* marker = ui.@node((Rectangle) { .size = { 20, 20 } });
	Element* anchor = ui.@node((WorldAnchor) { .world_pos = { 0, 0, 0 } }, marker);
	ui.build(ui.@node((Stack) { }, anchor));
	ui.flush();

	test::@check(!marker.hidden);
	test::eq_approx((double)marker.offset.x, 390.0, 1);
	test::eq_approx((double)marker.offset.y, 290.0, 1);

	// Move camera past world_pos so marker is now behind camera.
	cam.view_proj = proj * matrix::look_at{float}({ 0, 0, -5 }, { 0, 0, -10 }, { 0, 1, 0 });
	ui.invalidate(WorldCamera);
	ui.flush();
	test::@check(marker.hidden);
}

fn void watch_label_updates_reactively_without_polling_and_repaints_same_width() @test
{
	g_watch_layout_runs = 0;

	Ui* ui = cui::new_ui({ 300.0, 100.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	HealthModel model = { .hp = 80 };
	ui.provide(&model);

	Element* wl_elem = ui.@node((WatchLabel) { .text_of = &health_text, .size = 16.0f });
	WatchLabel* wl = wl_elem.widget_as(WatchLabel);
	ui.build(ui.@node((Stack) { }, wl_elem));
	ui.flush();

	test::eq(wl.shown, "80");
	test::eq(g_watch_layout_runs, 1);

	// No per-frame polling: ticking input frames does NOT re-run text_of.
	cui_tests::frame(ui, { 0, 0 });
	ui.flush();
	test::eq(g_watch_layout_runs, 1);

	// Same-width text change triggers both layout re-evaluation and repaint.
	model.hp = 70;
	ui.invalidate(HealthModel);
	test::@check(wl_elem.dirty.layout);
	ui.flush();
	test::eq(wl.shown, "70");
	test::eq(g_watch_layout_runs, 2);
	test::@check(wl_elem.drawing_count > 0);
}
