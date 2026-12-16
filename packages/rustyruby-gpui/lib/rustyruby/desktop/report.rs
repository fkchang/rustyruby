use gpui_kit::component::radio::{Radio, RadioGroup};

#[derive(Clone, Copy)]
struct ReportSpec {
    title: &'static str,
    component: &'static str,
    group_label: &'static str,
    filter_label: &'static str,
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
enum ReportMode {
    #[default]
    All,
    Overtime,
    Regular,
}

impl ReportMode {
    const MODES: [Self; 3] = [Self::All, Self::Overtime, Self::Regular];

    fn key(self) -> &'static str {
        match self { Self::All => "all", Self::Overtime => "overtime", Self::Regular => "regular" }
    }
}

#[derive(Clone, Copy, Default)]
struct ReportState { mode: ReportMode, grouped: bool }

impl EditorApp {
    fn report_state(&self, model: &str) -> ReportState {
        self.reports.get(model).copied().unwrap_or_default()
    }

    fn set_report_mode(&mut self, model: &'static str, mode: ReportMode, cx: &mut Context<Self>) {
        if self.locked() || EDITORS[self.selected_model].model != model || self.report_state(model).mode == mode { return; }
        self.reports.entry(model).or_default().mode = mode;
        self.reset_virtual_search_scroll();
        self.refresh_tables(cx);
        cx.notify();
    }

    fn render_report(&self, model: &'static str, report: ReportSpec, cx: &mut Context<Self>) -> AnyElement {
        use gpui_kit::component::label::Label;

        let state = self.report_state(model);
        let rows: Vec<_> = self.matching_records(model, cx).map(|record| &record.values).collect();
        let mut lines = report_lines(report.component, &rows, state.grouped).into_iter();
        let total = lines.next();
        let modes = RadioGroup::horizontal("report-mode").disabled(self.locked())
            .selected_index(ReportMode::MODES.iter().position(|mode| *mode == state.mode))
            .child(Radio::new("report-all").label("All"))
            .child(Radio::new("report-overtime").label(report.filter_label))
            .child(Radio::new("report-regular").label("Regular"))
            .on_change(cx.listener(move |app, index: &usize, _, cx| {
                if let Some(mode) = ReportMode::MODES.get(*index) { app.set_report_mode(model, *mode, cx); }
            }));
        let grouping = Checkbox::new("report-group").label(format!("Group by {}", report.group_label))
            .checked(state.grouped).disabled(self.locked())
            .on_change(cx.listener(move |app, grouped: &bool, _, cx| {
                if !app.locked() && EDITORS[app.selected_model].model == model {
                    app.reports.entry(model).or_default().grouped = *grouped;
                    cx.notify();
                }
            }));
        div().id("shift-report").flex().flex_col().gap_2().pt_2().border_t_1().border_color(cx.theme().border)
            .child(Label::new(report.title).id("report-title").font_semibold())
            .child(div().flex().items_center().justify_between().gap_3().child(modes).child(grouping))
            .children(total.map(|line| Label::new(line).id("report-total").font_semibold()))
            .when(lines.len() > 0, |panel| panel.child(div().id("report-groups").flex().flex_col().gap_1()
                .max_h(px(92.)).overflow_y_scroll()
                .children(lines.enumerate().map(|(index, line)| Label::new(line).id(("report-group-line", index))))))
            .into_any_element()
    }
}
