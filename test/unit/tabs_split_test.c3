// Tabs and SplitPane widget tests.
module cui_tests::tabs_split;
import cui;
import cui_tests;
import std::core::test;

String[*] tab_labels = { "Scene", "Assets", "Log" };

int g_tab_changes @local;
usz g_last_tab @local;
fn void on_tab_changed(Ui* ui, usz index) @local
{
	g_tab_changes++;
	g_last_tab = index;
}

float g_split_ratio @local;
fn void on_split_changed(Ui* ui, float ratio) @local
{
	g_split_ratio = ratio;
}

fn void tabs_switch_pages_and_preserve_state() @test
{
	g_tab_changes = 0;
	g_last_tab = 99;

	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* page0 = ui.@node((Checkbox) { .label = "Wireframe", .checked = true });
	Element* page1 = ui.@node((Rectangle) { .size = { 200, 80 } });
	Element* page2 = ui.@node((Rectangle) { .size = { 200, 120 } });
	Element* tabs  = ui.@node(
		(Tabs) {
			.labels = tab_labels[..],
			.on_change = &on_tab_changed,
		},
		page0,
		page1,
		page2
	);
	ui.build(ui.@node((Stack) { }, tabs));
	ui.flush();

	test::@check(!page0.hidden);
	test::@check(page1.hidden);
	test::@check(page2.hidden);

	// Locate "Assets" tab via describe / find_text and click it.
	DriveTarget target = ui.find_text("Assets")!!;
	ui.click(target.center());
	test::eq(g_tab_changes, 1);
	test::eq(g_last_tab, (usz)1);
	test::@check(page0.hidden);
	test::@check(!page1.hidden);
	test::@check(page2.hidden);

	// Switching back preserves page0 widget state.
	DriveTarget back = ui.find_text("Scene")!!;
	ui.click(back.center());
	test::eq(g_tab_changes, 2);
	test::eq(g_last_tab, (usz)0);
	test::@check(page0.widget_as(Checkbox).checked);
}

fn void tabs_strip_only_mode() @test
{
	g_tab_changes = 0;

	Ui* ui = cui::new_ui({ 400.0, 100.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	Element* tabs = ui.@node((Tabs) { .labels = tab_labels[..], .on_change = &on_tab_changed });
	ui.build(ui.@node((Stack) { }, tabs));
	ui.flush();

	test::eq_approx(tabs.size.y, widgets::DEFAULT_TABS_STYLE.height, 3);
	DriveTarget log_tab = ui.find_text("Log")!!;
	ui.click(log_tab.center());
	test::eq(tabs.widget_as(Tabs).active, (usz)2);
	test::eq(g_tab_changes, 1);
}

fn void split_pane_horizontal_drag_and_clamp() @test
{
	g_split_ratio = -1.0;

	Ui* ui = cui::new_ui({ 405.0, 200.0 });
	defer ui.free();

	Element* a = ui.@node((Rectangle) { });
	Element* b = ui.@node((Rectangle) { });
	Element* split = ui.@node(
		(SplitPane) {
			.axis = SplitAxis.HORIZONTAL,
			.ratio = 0.5,
			.min_first = 100.0,
			.min_second = 100.0,
			.on_change = &on_split_changed,
		},
		a,
		b
	);
	ui.build(ui.@node((Stack) { }, split));
	ui.flush();

	// 405 - 5px splitter = 400 total -> 200 | 5 | 200
	test::eq_approx(a.size.x, 200.0, 3);
	test::eq_approx(b.size.x, 200.0, 3);
	test::eq_approx(b.offset.x, 205.0, 3);

	// Drag divider past minimum to x = 20 -> clamped at 100.
	ui.drag({ 202.0, 100.0 }, { 20.0, 100.0 });
	test::eq_approx(a.size.x, 100.0, 3);
	test::eq_approx(b.size.x, 300.0, 3);
	test::eq_approx(g_split_ratio, 0.25, 3);
}

fn void split_pane_fixed_first_survives_resize() @test
{
	Ui* ui = cui::new_ui({ 505.0, 200.0 });
	defer ui.free();

	Element* sidebar = ui.@node((Rectangle) { });
	Element* main    = ui.@node((Rectangle) { });
	Element* split   = ui.@node(
		(SplitPane) {
			.axis = SplitAxis.HORIZONTAL,
			.fixed_first = true,
			.first_px = 180.0,
		},
		sidebar,
		main
	);
	ui.build(ui.@node((Stack) { }, split));
	ui.flush();

	test::eq_approx(sidebar.size.x, 180.0, 3);
	test::eq_approx(main.size.x, 320.0, 3);

	ui.resize({ 705.0, 200.0 });
	ui.flush();
	test::eq_approx(sidebar.size.x, 180.0, 3);
	test::eq_approx(main.size.x, 520.0, 3);
}

fn void split_pane_vertical_layout() @test
{
	Ui* ui = cui::new_ui({ 300.0, 205.0 });
	defer ui.free();

	Element* top = ui.@node((Rectangle) { });
	Element* bot = ui.@node((Rectangle) { });
	Element* split = ui.@node(
		(SplitPane) {
			.axis = SplitAxis.VERTICAL,
			.ratio = 0.25,
			.min_first = 40.0,
			.min_second = 40.0,
		},
		top,
		bot
	);
	ui.build(ui.@node((Stack) { }, split));
	ui.flush();

	test::eq_approx(top.size.y, 50.0, 3);
	test::eq_approx(bot.size.y, 150.0, 3);
	test::eq_approx(bot.offset.y, 55.0, 3);
}
