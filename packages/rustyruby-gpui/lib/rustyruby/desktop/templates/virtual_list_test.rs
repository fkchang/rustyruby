use super::super::{ListRows, VirtualListControl};
use gpui_kit::test::TestWindowExt;
use gpui_kit::{
    div, px, Context, IntoElement, ParentElement, Render, Styled, TestAppContext,
    Window,
};
use std::{cell::RefCell, ops::Range, rc::Rc};

const COUNT: usize = 10_000;

struct Preview {
    list: Box<dyn VirtualListControl>,
    ranges: Rc<RefCell<Vec<Range<usize>>>>,
    filtered: bool,
}

impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let ranges = self.ranges.clone();
        let rows: ListRows = Rc::new(move |range, _, _| {
            ranges.borrow_mut().push(range.clone());
            range
                .map(|row| {
                    div()
                        .h(super::ROW_HEIGHT)
                        .child(format!("Row {row}"))
                        .into_any_element()
                })
                .collect()
        });
        div()
            .w(px(240.))
            .h(px(180.))
            .flex()
            .flex_col()
            .child(self.list.render("list".into(), COUNT, self.filtered, rows))
    }
}

#[gpui_kit::test]
fn builds_only_viewport_rows_and_retains_a_separate_search_scroll(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let ranges = Rc::new(RefCell::new(Vec::new()));
    let (view, cx) = cx.add_window_view(|_, cx| Preview {
        list: super::create(cx),
        ranges: ranges.clone(),
        filtered: false,
    });
    let contains = |index| ranges.borrow().iter().any(|range| range.contains(&index));
    cx.update(|window, cx| window.render_frame(cx));
    assert!(contains(0));
    assert!(!contains(7000));

    ranges.borrow_mut().clear();
    cx.update(|window, cx| {
        view.update(cx, |view, cx| {
            view.list.reveal(7000, false);
            cx.notify();
        });
        window.render_frame(cx);
    });
    assert!(contains(7000));
    assert!(ranges.borrow().iter().map(Range::len).sum::<usize>() < 40);

    ranges.borrow_mut().clear();
    cx.update(|window, cx| {
        view.update(cx, |view, cx| {
            view.filtered = true;
            cx.notify();
        });
        window.render_frame(cx);
    });
    assert!(contains(0) && !contains(7000));

    ranges.borrow_mut().clear();
    cx.update(|window, cx| {
        view.update(cx, |view, cx| {
            view.filtered = false;
            cx.notify();
        });
        window.render_frame(cx);
    });
    assert!(contains(7000));
}
