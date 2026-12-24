// VirtualList and Table unit tests.
module cui_tests::virtual_table;
import cui;
import cui::widgets;
import cui_tests;
import std::core::dstring;
import std::core::string;
import std::core::test;
import std::math;

int g_vl_painted @local;
int g_vl_built @local;
int g_vl_selected @local;
int g_vl_activated @local;

fn void paint_vrow(Painter* painter, usz index, Vec2 pos, Vec2 size, VirtualRowState state, any ctx) @local
{
	g_vl_painted++;
	painter.rect(pos + (Vec2){ 4, 2 }, { 60, size.y - 4 }, { .color = state.selected ? (Color){ 1, 1, 1, 1 } : (Color){ 0.5, 0.5, 0.6, 1 } });
}

fn Element* build_vrow(Ui* ui, usz index, any ctx) @local
{
	g_vl_built++;
	return ui.@node((Rectangle) { .size = { 0, 20 } }).with_tag(index);
}

fn void on_vl_select(Ui* ui, usz idx) @local => g_vl_selected = (int)idx;
fn void on_vl_activate(Ui* ui, usz idx) @local => g_vl_activated = (int)idx;

int g_tbl_cells_painted @local;
int g_tbl_sort_col @local;
SortDir g_tbl_sort_dir @local;
int g_tbl_selected @local;
int g_tbl_dbl @local;

fn String tbl_cell_text(usz row, usz col, any ctx) @local
{
	g_tbl_cells_painted++;
	return string::tformat("R%d C%d", row, col);
}

fn void on_tbl_sort(Ui* ui, usz col, SortDir dir) @local
{
	g_tbl_sort_col = (int)col;
	g_tbl_sort_dir = dir;
}

fn void on_tbl_select(Ui* ui, usz row) @local => g_tbl_selected = (int)row;
fn void on_tbl_dbl(Ui* ui, usz row) @local => g_tbl_dbl = (int)row;

fn void virtual_list_paint_mode_is_o_visible_and_interactive() @test
{
	g_vl_painted = 0;
	g_vl_selected = -1;
	g_vl_activated = -1;

	Ui* ui = cui::new_ui({ 300.0, 200.0 });
	defer ui.free();

	Element* vl_elem = ui.@node(
		(VirtualList) {
			.item_count = 10000,
			.row_height = 20.0,
			.paint_row = &paint_vrow,
			.on_select = &on_vl_select,
			.on_activate = &on_vl_activate,
			.size = { 240, 100 },
		}
	);
	VirtualList* vl = vl_elem.widget_as(VirtualList);
	ui.build(ui.@node((Stack) { }, vl_elem));
	ui.flush();

	// 100px / 20px = 5 visible rows (not 10,000!).
	test::eq(g_vl_painted, 5);

	// Click row 2 (y = 50).
	ui.click({ 40.0, 50.0 });
	test::eq(g_vl_selected, 2);
	test::@check(vl.has_selection && vl.selected == 2);

	// Keyboard navigation and activation.
	ui.press_keys({ Key.DOWN_ARROW });
	test::eq(vl.selected, (usz)3);
	ui.press_keys({ Key.END });
	test::eq(vl.selected, (usz)9999);
	test::@check(vl.scroll_offset > 199000.0f);
	ui.press_keys({ Key.RETURN });
	test::eq(g_vl_activated, 9999);
}

fn void virtual_list_build_mode_pools_window_and_invalidates() @test
{
	g_vl_built = 0;

	Ui* ui = cui::new_ui({ 300.0, 200.0 });
	defer ui.free();

	Element* vl_elem = ui.@node(
		(VirtualList) {
			.item_count = 1000,
			.row_height = 20.0,
			.overscan = 2,
			.build_row = &build_vrow,
			.size = { 240, 100 },
		}
	);
	VirtualList* vl = vl_elem.widget_as(VirtualList);
	ui.build(ui.@node((Stack) { }, vl_elem));
	ui.flush();

	// Visible rows [0..5) + overscan 2 => [0..7) = 7 mounted slots.
	test::eq(vl_elem.children.len(), 7);
	test::eq(g_vl_built, 7);

	// Scroll within mounted overscan window: zero new builds!
	vl.set_scroll(vl_elem, 20.0f);
	ui.flush();
	test::eq(g_vl_built, 7);

	// Jump far down: slides window while keeping child count bounded.
	vl.set_scroll(vl_elem, 10000.0f);
	ui.flush();
	test::@check(vl_elem.children.len() <= 10);
	test::@check(g_vl_built > 7);

	// invalidate_rows rebuilds mounted slots.
	int before = g_vl_built;
	vl.invalidate_rows(vl_elem);
	ui.flush();
	test::@check(g_vl_built > before);
}

fn void table_is_o_visible_sorts_resizes_and_describes() @test
{
	g_tbl_cells_painted = 0;
	g_tbl_sort_col = -1;
	g_tbl_sort_dir = SortDir.NONE;
	g_tbl_selected = -1;
	g_tbl_dbl = -1;

	Ui* ui = cui::new_ui({ 500.0, 200.0 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	TableColumn[3] cols = {
		{ .title = "Name", .width = 140.0, .min_width = 60.0, .sortable = true },
		{ .title = "Type", .width = 100.0, .sortable = true },
		{ .title = "Size", .align = CellAlign.RIGHT, .sortable = false },
	};

	Element* tbl_elem = ui.@node(
		(Table) {
			.columns = cols[..],
			.row_count = 5000,
			.cell_text = &tbl_cell_text,
			.on_sort = &on_tbl_sort,
			.on_select = &on_tbl_select,
			.on_double_click = &on_tbl_dbl,
			.size = { 420.0, 148.0 }, // 28 header + 120 body (5 rows @ 24px)
		}
	);
	Table* tbl = tbl_elem.widget_as(Table);
	ui.build(ui.@node((Stack) { }, tbl_elem));
	ui.flush();

	// 5 visible rows x 3 columns = 15 cells (not 15,000!).
	test::eq(g_tbl_cells_painted, 15);
	test::eq_approx((double)tbl.column_width(0), 140.0, 2);
	test::eq_approx((double)tbl.column_width(2), 172.0, 2); // 420 - 8 scrollbar - 240 fixed

	// Click sortable header 0 => ASC, click again => DESC.
	ui.click({ 50.0, 14.0 });
	test::eq(g_tbl_sort_col, 0);
	test::eq(g_tbl_sort_dir, SortDir.ASC);
	ui.click({ 50.0, 14.0 });
	test::eq(g_tbl_sort_dir, SortDir.DESC);

	// Drag divider between col 0 and col 1 (x = 140) right by +40px.
	ui.drag({ 140.0, 14.0 }, { 180.0, 14.0 }, steps: 4);
	test::eq_approx((double)tbl.column_width(0), 180.0, 2);

	// Drag divider far left clamps to min_width = 60.
	ui.drag({ 180.0, 14.0 }, { 20.0, 14.0 }, steps: 4);
	test::eq_approx((double)tbl.column_width(0), 60.0, 2);

	// Click and double-click row 1 (y = 28 + 24 + 12 = 64).
	ui.click({ 50.0, 64.0 }, count: 2);
	test::eq(g_tbl_selected, 1);
	test::eq(g_tbl_dbl, 1);

	// describe emits column header parts.
	DString desc;
	desc.init(mem);
	defer desc.free();
	ui.describe_tree(&desc)!!;
	test::@check(desc.str_view().contains("part \"Name\""));
	test::@check(desc.str_view().contains("part \"Type\""));
}
