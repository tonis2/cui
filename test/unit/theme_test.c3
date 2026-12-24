// Theme provision, live invalidation, and explicit style override tests.
module cui_tests::theme;
import cui;
import cui_tests;
import std::core::test;
import std::math;

fn void theme_switches_live_on_invalidate_and_preserves_overrides() @test
{
	Ui* ui = cui::new_ui({ 400.0, 300.0 });
	defer ui.free();

	Theme theme = widgets::DARK_THEME;
	ui.provide(&theme);

	Color custom_color = { 0.9, 0.1, 0.2, 1.0 };
	Element* btn      = ui.@node((Button) { .size = { 80, 28 }, .label = "Ok" });
	Element* card     = ui.@node((Card) { .size = { 120, 40 } });
	Element* label    = ui.@node((Label) { .text = "Hi" });
	Element* checkbox = ui.@node((Checkbox) { .label = "Opt" });
	Element* slider   = ui.@node((Slider) { .value = 0.5, .max = 1.0 });
	Element* tabs     = ui.@node((Tabs) { .labels = { "One", "Two" } });
	Element* bar      = ui.@node((ProgressBar) { .value = 0.5 });
	Element* drag     = ui.@node((DragFloat) { .value = 1.0 });
	Element* custom   = ui.@node((Button) { .size = { 80, 28 }, .style = { .color = custom_color } });

	ui.build(ui.@node((Column) { .gap = 4 }, btn, card, label, checkbox, slider, tabs, bar, drag, custom));
	ui.flush();

	test::eq(ui.canvas.drawings[btn.first_drawing].color, (Vec4)widgets::DARK_THEME.control);
	test::eq(ui.canvas.drawings[card.first_drawing].color, (Vec4)widgets::DARK_THEME.panel);
	test::eq(ui.canvas.drawings[tabs.first_drawing].color, (Vec4)widgets::DARK_THEME.surface);
	test::eq(ui.canvas.drawings[bar.first_drawing].color, (Vec4)widgets::DARK_THEME.control);
	test::eq(ui.canvas.drawings[drag.first_drawing].color, (Vec4)widgets::DARK_THEME.control);
	test::eq(ui.canvas.drawings[custom.first_drawing].color, (Vec4)custom_color);

	// Flip to LIGHT_THEME and invalidate only Theme.
	theme = widgets::LIGHT_THEME;
	ui.invalidate(Theme);
	ui.flush();

	test::eq(ui.canvas.drawings[btn.first_drawing].color, (Vec4)widgets::LIGHT_THEME.control);
	test::eq(ui.canvas.drawings[card.first_drawing].color, (Vec4)widgets::LIGHT_THEME.panel);
	test::eq(ui.canvas.drawings[checkbox.first_drawing].color, (Vec4)widgets::LIGHT_THEME.control);
	test::eq(ui.canvas.drawings[slider.first_drawing].color, (Vec4)widgets::LIGHT_THEME.control);
	test::eq(ui.canvas.drawings[tabs.first_drawing].color, (Vec4)widgets::LIGHT_THEME.surface);
	test::eq(ui.canvas.drawings[bar.first_drawing].color, (Vec4)widgets::LIGHT_THEME.control);
	test::eq(ui.canvas.drawings[drag.first_drawing].color, (Vec4)widgets::LIGHT_THEME.control);
	// Explicit style override stays untouched.
	test::eq(ui.canvas.drawings[custom.first_drawing].color, (Vec4)custom_color);
}
