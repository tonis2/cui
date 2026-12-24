// Focus traversal (Tab / Shift+Tab), 2D spatial navigation, NavAction,
// focus ring visibility, modal focus traps, and auto-scroll on focus.
module cui_tests::focus_nav;
import cui;
import cui_tests;
import std::core::test;

int g_btn_hits @local;
fn void on_btn(Ui* ui) @local => g_btn_hits++;

fn Element* dialog_body(Ui* ui) @local
{
	return @subtree(ui)
	{
		@tree((Row) { .gap = 8 })
		{
			@node((Button) { .size = { 60, 24 }, .label = "No" }).with_id("dlg_no");
			@node((Button) { .size = { 60, 24 }, .label = "Yes" }).with_id("dlg_yes");
		};
	};
}

fn void tab_traversal_wraps_and_skips_hidden_or_disabled() @test
{
	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	Element* a = ui.@node((Button) { .size = { 60, 24 } });
	Element* h = ui.@node((Button) { .size = { 60, 24 } });
	h.set_hidden(true);
	Element* d = ui.@node((Button) { .size = { 60, 24 } }).with_disabled(true);
	Element* b = ui.@node((Button) { .size = { 60, 24 } });
	Element* c = ui.@node((Checkbox) { .label = "Opt", .size = { 60, 24 } });
	ui.build(ui.@node((Row) { .gap = 8 }, a, h, d, b, c));
	ui.flush();

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == a);
	test::@check(ui.focus_visible);

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == b); // skipped h and d

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == c);

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == a); // wrapped forward

	ui.press_keys({ Key.LEFT_SHIFT, Key.TAB });
	test::@check(ui.focused == c); // wrapped backward

	// Mouse click clears focus_visible.
	ui.click({ 10.0, 10.0 });
	test::@check(ui.focused == a);
	test::@check(!ui.focus_visible);
}

fn void text_field_tab_inserts_blocks_tab_traversal() @test
{
	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	Element* single = ui.@node((TextField) { .width = 100 });
	Element* multi  = ui.@node((TextField) { .width = 100, .multiline = true, .tab_inserts = true });
	Element* btn    = ui.@node((Button) { .size = { 60, 24 } });
	ui.build(ui.@node((Column) { .gap = 8 }, single, multi, btn));
	ui.flush();

	single.request_focus();
	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == multi); // single-line field yields Tab

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == multi); // multiline tab_inserts consumes Tab
	test::eq(multi.widget_as(TextField).value(), "  ");
}

fn void spatial_nav_grid_and_widget_activation() @test
{
	g_btn_hits = 0;
	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	String[*] opts = { "A", "B", "C" };
	Element* b00 = ui.@node((Button) { .size = { 80, 30 }, .on_click = &on_btn });
	Element* b01 = ui.@node((Checkbox) { .size = { 80, 30 } });
	Element* sl  = ui.@node((Slider) { .size = { 120, 24 }, .value = 0.5, .min = 0.0, .max = 1.0, .step = 0.25 });
	Element* seg = ui.@node((Segmented) { .options = opts[..], .selected = 0 });

	ui.build(
		ui.@node(
			(Column) { .gap = 12 },
			ui.@node((Row) { .gap = 12 }, b00, b01),
			sl,
			seg
		)
	);
	ui.flush();

	ui.synth({ .nav = NavAction.NEXT });
	test::@check(ui.focused == b00);
	ui.synth({ .nav = NavAction.ACCEPT });
	test::eq(g_btn_hits, 1);

	ui.synth({ .nav = NavAction.RIGHT });
	test::@check(ui.focused == b01);
	ui.synth({ .nav = NavAction.ACCEPT });
	test::@check(b01.widget_as(Checkbox).checked);

	ui.synth({ .nav = NavAction.DOWN });
	test::@check(ui.focused == sl);
	ui.synth({ .nav = NavAction.RIGHT });
	test::@check(ui.focused == sl); // Slider consumes RIGHT
	test::eq_approx(sl.widget_as(Slider).value, 0.75, 3);

	ui.synth({ .nav = NavAction.DOWN }); // Slider declines DOWN -> moves to Segmented
	test::@check(ui.focused == seg);
	ui.synth({ .nav = NavAction.RIGHT });
	test::eq(seg.widget_as(Segmented).selected, (sz)1);
}

fn void modal_dialog_traps_tab_focus() @test
{
	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	Element* behind = ui.@node((Button) { .size = { 80, 30 } });
	Element* dlg = ui.@node((Dialog) { .title = "Confirm", .body = &dialog_body, .modal = true });
	ui.build(ui.@node((Stack) { }, behind, dlg));
	ui.flush();

	dlg.widget_as(Dialog).set_open(dlg, true);
	ui.flush();

	Element* dlg_no  = ui.find_id("dlg_no")!!;
	Element* dlg_yes = ui.find_id("dlg_yes")!!;

	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == dlg_no);
	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == dlg_yes);
	ui.press_keys({ Key.TAB });
	test::@check(ui.focused == dlg_no); // trapped inside dialog
}

fn void tab_focus_scrolls_offscreen_child_into_view() @test
{
	Ui* ui = cui::new_ui({ 200.0, 100.0 });
	defer ui.free();

	Element* b0 = ui.@node((Button) { .size = { 100, 40 } });
	Element* b1 = ui.@node((Button) { .size = { 100, 40 } });
	Element* b2 = ui.@node((Button) { .size = { 100, 40 } });
	Element* b3 = ui.@node((Button) { .size = { 100, 40 } });
	Element* scroll = ui.@node((Scroll) { .size = { 200, 80 } }, ui.@node((Column) { .gap = 10 }, b0, b1, b2, b3));
	ui.build(ui.@node((Stack) { }, scroll));
	ui.flush();

	b0.request_focus();
	ui.press_keys({ Key.TAB }); // b1
	ui.press_keys({ Key.TAB }); // b2 (off-screen below)
	test::@check(ui.focused == b2);
	test::@check(scroll.widget_as(Scroll).scroll_offset > 0.0f);
}
