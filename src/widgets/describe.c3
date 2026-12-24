<*
 What the built-in widgets say about themselves to `Ui.describe_tree` and
 `Ui.find_text`: the text a person would read, and the state they would see.
*>
module cui::widgets;
import cui;
import std::core::string;

fn String on_off(bool on) @local => on ? "on" : "off";

fn void Label.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.text;
fn void LiveLabel.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.shown;
fn void Button.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.label;
fn void Tooltip.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.text;
fn void MenuTitle.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.title;
fn void SelectOption.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.text;

fn void Checkbox.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = on_off(self.checked);
}

fn void ToggleButton.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = on_off(self.on);
}

fn void IconButton.describe(&self, Element* elem, Description* out) @dynamic
{
	if (self.disabled)
	{
		out.value = "disabled";
	}
	else if (self.active)
	{
		out.value = "on";
	}
	else if (self.dimmed)
	{
		out.value = "dimmed";
	}
}

fn void Clickable.describe(&self, Element* elem, Description* out) @dynamic
{
	if (self.disabled) out.value = "disabled";
}

fn void Disclosure.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = self.expanded ? "open" : "closed";
}

fn void TextField.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.placeholder;
	out.value = string::tformat("\"%s\"", self.value());
}

fn void Slider.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = string::tformat("%.3f%s", self.value, self.disabled ? " disabled" : "");
}

fn void Select.describe(&self, Element* elem, Description* out) @dynamic
{
	if (self.selected < self.options.len) out.text = self.options[self.selected];
	out.value = self.open ? "open" : "";
}

fn void PopupMenuItem.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.item.label;
	out.value = self.item.disabled ? "disabled" : self.item.checked ? "on" : "";
}

fn void MenuItemRow.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.item.label;
	out.value = self.item.disabled ? "disabled" : self.item.checked ? "on" : "";
}

fn void Segmented.describe(&self, Element* elem, Description* out) @dynamic
{
	SegmentedStyle s = self.style.resolved_for(elem);
	if (self.selected >= 0 && self.selected < self.options.len) out.value = self.options[self.selected];
	float left = 0;
	foreach (option : self.options)
	{
		float width = s.segment_width(elem.ui, option);
		out.part(option, { left, 0 }, { width, elem.size.y });
		left += width;
	}
}

fn void IconStrip.describe(&self, Element* elem, Description* out) @dynamic
{
	IconStripStyle s = self.style.resolved_for(elem);
	foreach (usz i, cell : self.cells) out.part(cell.tip, { s.cell.x * (float)i, 0 }, s.cell);
}

fn void Steps.describe(&self, Element* elem, Description* out) @dynamic
{
	StepsStyle s = self.style.resolved_for(elem);
	foreach (usz i, step : self.steps)
	{
		out.part(step.label, { self.step_left(elem, (sz)i), 0 }, { self.step_width(elem.ui, step, s), elem.size.y });
	}
}

fn void Tree.describe(&self, Element* elem, Description* out) @dynamic
{
	TreeStyle style = self.style.resolved_for(elem);
	if (self.selected < self.rows.len) out.value = self.rows[self.selected].label;
	foreach (usz i, row : self.rows)
	{
		out.part(row.label, { 0, (float)i * style.row_height }, { elem.size.x, style.row_height });
	}
}

fn void FileBrowser.describe(&self, Element* elem, Description* out) @dynamic
{
	FileBrowserStyle style = self.style.resolved_for(elem);
	out.value = self.directory.str_view();
	for (usz row = 0; row < self.rows(); row++)
	{
		usz index = self.entry_index((int)row);
		String name = index >= self.count() ? ".." : self.entries.get((sz)index).name;
		out.part(name, { 0, (float)row * style.row_height }, { elem.size.x, style.row_height });
	}
}

fn void NodeCard.describe(&self, Element* elem, Description* out) @dynamic
{
	NodeGraph* graph = self.graph(elem);
	if (self.node < graph.nodes.len) out.text = graph.nodes[self.node].title;
}

fn void Tabs.describe(&self, Element* elem, Description* out) @dynamic
{
	TabsStyle s = self.style.resolved_for(elem);
	if (self.active < self.labels.len) out.value = self.labels[self.active];
	float x = 0.0f;
	for (usz i = 0; i < self.labels.len; i++)
	{
		float w = self.tab_width(elem.ui, s, i, elem.size.x);
		out.part(self.labels[i], { x, 0.0f }, { w, s.height });
		x += w;
	}
}

fn void ProgressBar.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = string::tformat("%.0f%%", self.value * 100.0f);
}

fn void RadialGauge.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = string::tformat("%.0f%%", self.value * 100.0f);
}

fn void DragFloat.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	out.value = string::tformat("%.3f%s", self.value, self.disabled ? " disabled" : "");
}

fn void WatchLabel.describe(&self, Element* elem, Description* out) @dynamic => out.text = self.shown;

fn void VecField.describe(&self, Element* elem, Description* out) @dynamic
{
	out.text = self.label;
	switch (self.count())
	{
		case 2: out.value = string::tformat("(%.2f, %.2f)", self.value.x, self.value.y);
		case 3: out.value = string::tformat("(%.2f, %.2f, %.2f)", self.value.x, self.value.y, self.value.z);
		default: out.value = string::tformat("(%.2f, %.2f, %.2f, %.2f)", self.value.x, self.value.y, self.value.z, self.value.w);
	}
}

fn void ColorPicker.describe(&self, Element* elem, Description* out) @dynamic
{
	char[16] buf;
	String hex = format_hex_color(self.value, buf[..], !self.hide_alpha);
	out.value = string::tformat("%s", hex);
}

fn void KeybindButton.describe(&self, Element* elem, Description* out) @dynamic
{
	char[64] buf;
	String text = self.display_text(buf[..]);
	out.text = string::tformat("%s", text);
	if (self.listening) out.value = "listening";
}

fn void ToastStack.describe(&self, Element* elem, Description* out) @dynamic
{
	out.value = string::tformat("%d toast(s)", self.entries.len());
}

fn void RichText.describe(&self, Element* elem, Description* out) @dynamic
{
	if (self.typewriter)
	{
		out.value = string::tformat("%d/%d chars", self.visible_chars, self.total_chars());
	}
	else
	{
		out.value = string::tformat("%d span(s)", self.spans.len);
	}
}

fn void VirtualList.describe(&self, Element* elem, Description* out) @dynamic
{
	if (self.has_selection && self.selected < self.item_count)
	{
		out.value = string::tformat("%d items (selected %d)", self.item_count, self.selected);
	}
	else
	{
		out.value = string::tformat("%d items", self.item_count);
	}
}

fn void Table.describe(&self, Element* elem, Description* out) @dynamic
{
	out.value = string::tformat("%d rows x %d cols", self.row_count, self.columns.len);
	TableStyle s = self.style.resolved_for(elem);
	float hx = -self.scroll_offset_x;
	for (usz c = 0; c < self.columns.len; c++)
	{
		float cw = self.column_width(c);
		out.part(self.columns[c].title, { hx, 0.0f }, { cw, s.header_height });
		hx += cw;
	}
}
