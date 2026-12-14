use gpui_kit::component::resizable::{ResizableState, h_resizable, resizable_panel};

struct Split(Entity<ResizableState>);

pub fn create(cx: &mut App) -> Box<dyn ResizableControl> {
    Box::new(Split(cx.new(|_| ResizableState::default())))
}

impl ResizableControl for Split {
    fn render(&self, id: ElementId, request: ResizableRequest) -> AnyElement {
        h_resizable(id).with_state(&self.0)
            .child(resizable_panel().size(request.first_initial)
                .size_range(request.first_min..Pixels::MAX).child(fill(request.first)))
            .child(resizable_panel()
                .size_range(request.second_min..Pixels::MAX).child(fill(request.second)))
            .into_any_element()
    }
}

fn fill(slot: ContentSlot) -> impl IntoElement {
    div().id(slot.name).test_support().size_full().min_h_0().min_w_0().child(slot.content)
}
