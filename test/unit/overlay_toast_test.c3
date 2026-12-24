// OverlayStack, OverlayItem, and ToastStack unit tests.
module cui_tests::overlay_toast;
import cui;
import cui::widgets;
import cui_tests;
import std::core::string;
import std::core::test;
import std::math;

int g_base_clicks @local;
fn void on_base_click(Ui* ui) @local => g_base_clicks++;

fn void overlay_stack_sorts_layers_and_respects_pointer_blocking() @test
{
	g_base_clicks = 0;

	Ui* ui = cui::new_ui({ 400.0, 300.0 });
	defer ui.free();

	Element* toast = ui.@node((OverlayItem) { .layer = OverlayLayer.TOAST });
	Element* hud = ui.@node((OverlayItem) { .layer = OverlayLayer.HUD });
	Element* base_btn = ui.@node((Button) { .size = { 100, 40 }, .on_click = &on_base_click });
	Element* modal = ui.@node((OverlayItem) { .layer = OverlayLayer.MODAL, .blocks_pointer = false });
	Element* stack = ui.@node((OverlayStack) { }, toast, hud, base_btn, modal);

	ui.build(stack);
	ui.flush();

	// Stable order: BASE (base_btn), HUD, MODAL, TOAST.
	test::eq(stack.children[0], base_btn);
	test::eq(stack.children[1], hud);
	test::eq(stack.children[2], modal);
	test::eq(stack.children[3], toast);

	// Non-blocking layers pass click through to base button.
	ui.click({ 20.0, 20.0 });
	test::eq(g_base_clicks, 1);

	// Blocking modal swallows clicks.
	modal.widget_as(OverlayItem).blocks_pointer = true;
	modal.request_layout();
	ui.flush();
	ui.click({ 20.0, 20.0 });
	test::eq(g_base_clicks, 1);
}

fn void toast_stack_copies_temp_strings_passthrough_and_expires() @test
{
	g_base_clicks = 0;

	Ui* ui = cui::new_ui({ 600.0, 400.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* base_btn = ui.@node((Button) { .size = { 120, 40 }, .on_click = &on_base_click });
	Element* ts_elem = ui.@node((ToastStack) { .corner = ToastCorner.BOTTOM_RIGHT });
	ToastStack* ts = ts_elem.widget_as(ToastStack);
	ui.build(ui.@node((Stack) { }, base_btn, ts_elem));
	ui.flush();

	@pool()
	{
		ts.push(ts_elem, string::tformat("Temp #%d", 42), string::tformat("Detail %s", "ok"), ToastKind.SUCCESS, duration: 0.5f);
	};
	ui.flush();

	test::eq(ts.count(), (usz)1);
	test::eq(ts.entries[0].title, "Temp #42");
	test::eq(ts.entries[0].message, "Detail ok");

	// Empty top-left corner passes through to base button.
	ui.click({ 20.0, 20.0 });
	test::eq(g_base_clicks, 1);

	// Tray anchored at bottom-right.
	Element* tray = ts_elem.children[0];
	test::@check(tray.offset.x > 200.0f && tray.offset.y > 200.0f);

	// Hover pauses expiry (elapsed stops advancing beyond its pre-hover value).
	float before_hover = ts.entries[0].elapsed;
	Vec2 tray_center = tray.drive_target().center();
	ui.process_input({ .mouse = tray_center }, 0.3f);
	ui.flush();
	test::eq_approx((double)ts.entries[0].elapsed, (double)before_hover, 3);

	// Leave tray and let toast expire.
	ui.process_input({ .mouse = { 0.0, 0.0 } }, 0.6f);
	ui.flush();
	test::eq(ts.count(), (usz)0);

	// Idle empty stack does not keep waking frame loop.
	ui.frame_requested = false;
	ui.process_input({ .mouse = { 0.0, 0.0 } }, 0.1f);
	test::@check(!ui.frame_requested);
}

fn void toast_stack_click_dismiss_and_sticky_idle() @test
{
	Ui* ui = cui::new_ui({ 600.0, 400.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* ts_elem = ui.@node((ToastStack) { .corner = ToastCorner.TOP_LEFT });
	ToastStack* ts = ts_elem.widget_as(ToastStack);
	ui.build(ui.@node((Stack) { }, ts_elem));
	ui.flush();

	ts.push(ts_elem, "Sticky", sticky: true);
	ui.flush();
	test::eq(ts.count(), (usz)1);

	// Sticky toast stays idle without requesting frames.
	ui.frame_requested = false;
	ui.process_input({ .mouse = { 500.0, 300.0 } }, 1.0f);
	test::eq(ts.count(), (usz)1);
	test::@check(!ui.frame_requested);

	// Top-left placement and click-to-dismiss.
	Element* tray = ts_elem.children[0];
	test::eq_approx((double)tray.offset.x, 16.0, 2);
	test::eq_approx((double)tray.offset.y, 16.0, 2);
	ui.click(tray.drive_target().center());
	test::eq(ts.count(), (usz)0);
}
