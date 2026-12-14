use gpui_kit::component::{v_virtual_list, VirtualListScrollHandle};

const ROW_HEIGHT: Pixels = px(34.);

struct ListRenderer;

impl Render for ListRenderer {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        Empty
    }
}

struct Control {
    renderer: Entity<ListRenderer>,
    records: VirtualListScrollHandle,
    search: VirtualListScrollHandle,
}

pub fn create(cx: &mut App) -> Box<dyn VirtualListControl> {
    Box::new(Control {
        renderer: cx.new(|_| ListRenderer),
        records: VirtualListScrollHandle::new(),
        search: VirtualListScrollHandle::new(),
    })
}

impl Control {
    fn handle(&self, filtered: bool) -> &VirtualListScrollHandle {
        if filtered {
            &self.search
        } else {
            &self.records
        }
    }
}

impl VirtualListControl for Control {
    fn render(&self, id: ElementId, count: usize, filtered: bool, rows: ListRows) -> AnyElement {
        let sizes = std::rc::Rc::new(vec![size(px(0.), ROW_HEIGHT); count]);
        v_virtual_list(
            self.renderer.clone(),
            id,
            sizes,
            move |_, range, window, cx| rows(range, window, cx),
        )
        .track_scroll(self.handle(filtered))
        .flex_1()
        .min_h_0()
        .into_any_element()
    }

    fn reveal(&self, index: usize, filtered: bool) {
        self.handle(filtered)
            .scroll_to_item(index, ScrollStrategy::Nearest);
    }

    fn reset_search_scroll(&self) {
        self.search.base_handle().set_offset(point(px(0.), px(0.)));
    }
}
