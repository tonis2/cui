// Flex layout (Expanded / Spacer in Row & Column) and NineSlice panel tests.
module cui_tests::flex;
import cui;
import cui_tests;
import std::core::test;

fn void row_expanded_and_spacer_share_remaining_space() @test
{
	Ui* ui = cui::new_ui({ 400.0, 100.0 });
	defer ui.free();

	Element* left  = ui.@node((Rectangle) { .size = { 80, 40 } });
	Element* mid   = ui.@node((Rectangle) { .size = { 0, 40 } });
	Element* gap   = ui.@node((Spacer) { .flex = 1 });
	Element* exp   = ui.@node((Expanded) { .flex = 2 }, mid);
	Element* right = ui.@node((Rectangle) { .size = { 60, 40 } });

	ui.build(ui.@node((Row) { .gap = 10.0, .size = { 400, 40 } }, left, gap, exp, right));
	ui.flush();

	// 400 - (80 + 60) - 3 * 10 = 230 free -> gap gets 230/3, exp gets 460/3
	test::eq_approx(left.size.x, 80.0, 3);
	test::eq_approx(right.size.x, 60.0, 3);
	test::eq_approx(gap.size.x, 230.0 / 3.0, 3);
	test::eq_approx(exp.size.x, 460.0 / 3.0, 3);
	test::eq_approx(mid.size.x, exp.size.x, 3);
	test::eq_approx(left.offset.x, 0.0, 3);
	test::eq_approx(gap.offset.x, 90.0, 3);
	test::eq_approx(exp.offset.x, 90.0 + gap.size.x + 10.0, 3);
	test::eq_approx(right.offset.x, 340.0, 3);
}

fn void column_expanded_and_spacer_share_remaining_height() @test
{
	Ui* ui = cui::new_ui({ 200.0, 300.0 });
	defer ui.free();

	Element* top    = ui.@node((Rectangle) { .size = { 200, 40 } });
	Element* body   = ui.@node((Rectangle) { .size = { 200, 0 } });
	Element* fill   = ui.@node((Expanded) { }, body); // default flex = 1
	Element* spacer = ui.@node((Spacer) { .flex = 1, .min_size = 20.0 });
	Element* foot   = ui.@node((Rectangle) { .size = { 200, 40 } });

	ui.build(ui.@node((Column) { .gap = 10.0, .size = { 200, 300 } }, top, fill, spacer, foot));
	ui.flush();

	// 300 - (40 + 40) - 3 * 10 = 190 free -> fill = 95, spacer = 95
	test::eq_approx(fill.size.y, 95.0, 3);
	test::eq_approx(body.size.y, 95.0, 3);
	test::eq_approx(spacer.size.y, 95.0, 3);
	test::eq_approx(foot.offset.y, 260.0, 3);
}

fn void spacer_inside_unbounded_scroll_uses_min_size() @test
{
	Ui* ui = cui::new_ui({ 200.0, 100.0 });
	defer ui.free();

	Element* a   = ui.@node((Rectangle) { .size = { 100, 30 } });
	Element* gap = ui.@node((Spacer) { .min_size = 25.0 });
	Element* b   = ui.@node((Rectangle) { .size = { 100, 30 } });
	Element* col = ui.@node((Column) { }, a, gap, b);

	ui.build(ui.@node((Scroll) { }, col));
	ui.flush();

	test::eq_approx(gap.size.y, 25.0, 3);
	test::eq_approx(col.size.y, 85.0, 3);
}

fn void nine_slice_emits_nine_quads_and_clamps_small_boxes() @test
{
	Ui* ui = cui::new_ui({ 200.0, 200.0 });
	defer ui.free();

	NineSliceStyle ns = {
		.texture = (Texture)1,
		.tex_size = { 64, 64 },
		.uv = { 0.5, 0.0, 1.0, 0.5 }, // 32x32 sprite in a 64x64 atlas
		.left = 8,
		.top = 8,
		.right = 8,
		.bottom = 8,
	};
	Element* big   = ui.@node((NineSlice) { .size = { 100, 60 }, .style = ns });
	Element* small = ui.@node((NineSlice) { .size = { 10, 10 }, .style = ns });

	ui.build(ui.@node((Stack) { }, big, small));
	ui.flush();

	test::eq(big.drawing_count, 9);
	// Top-left corner quad keeps pixel size 8x8 and atlas UV {0.5, 0.0, 0.625, 0.125}.
	Drawing tl = ui.canvas.drawings[big.first_drawing];
	test::eq_approx(tl.size.x, 8.0, 3);
	test::eq_approx(tl.size.y, 8.0, 3);
	test::eq_approx(tl.extra.x, 0.5, 4);
	test::eq_approx(tl.extra.y, 0.0, 4);
	test::eq_approx(tl.extra.z, 0.625, 4);
	test::eq_approx(tl.extra.w, 0.125, 4);
	test::eq_approx(tl.color.w, 1.0, 4); // defaulted to WHITE

	// Center quad fills remaining 84x44.
	Drawing mid = ui.canvas.drawings[big.first_drawing + 4];
	test::eq_approx(mid.size.x, 84.0, 3);
	test::eq_approx(mid.size.y, 44.0, 3);

	// Tiny box scales corners proportionally (5x5 each) and skips empty center/edges.
	test::eq(small.drawing_count, 4);
	Drawing stl = ui.canvas.drawings[small.first_drawing];
	test::eq_approx(stl.size.x, 5.0, 3);
	test::eq_approx(stl.size.y, 5.0, 3);
}
