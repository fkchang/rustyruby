use gpui_kit::component::{
    command::{Command, CommandItem as KitCommandItem, CommandState},
    dialog::DialogId, kbd::Kbd, label::Label,
};
use gpui_kit::base::actions::Cancel;
use std::{cell::Cell, rc::Rc};

pub fn open(request: PaletteRequest, window: &mut Window, cx: &mut App) -> DialogId {
    let state = cx.new(|cx| CommandState::new(window, cx));
    let active = Rc::new(Cell::new(None));
    let active_dialog = active.clone();
    let id = window.open_dialog(cx, move |dialog, _, cx| {
        let entries = (request.items)(cx);
        let ids = entries.iter().map(|entry| entry.id).collect::<Vec<_>>();
        let items = request.items.clone();
        let close = {
            let active = active_dialog.clone();
            let on_close = request.on_close.clone();
            Rc::new(move |window: &mut Window, cx: &mut App| {
                let Some(id) = active.take() else { return false; };
                window.close_dialog_by_id(id, cx);
                on_close(id, window, cx);
                true
            })
        };
        let dismiss = close.clone();
        let closed_dialog = active_dialog.clone();
        let on_close = request.on_close.clone();
        dialog.title("Command palette").w(px(540.))
            .on_ok(|_, _, _| false)
            .on_close(move |_, window, cx| {
                if let Some(id) = closed_dialog.take() { on_close(id, window, cx); }
            })
            .child(div().capture_action(move |_: &Cancel, window, cx| {
                if dismiss(window, cx) { cx.stop_propagation(); }
            }).child(Command::new(&state)
                .placeholder("Search commands...")
                .aria_label("Search commands")
                .bordered(false)
                .highlight_matches(true)
                .items(entries.into_iter().map(|entry| command_item(entry, cx)))
                .on_confirm(move |index, window, cx| {
                    let Some(id) = ids.get(index.row) else { return; };
                    let Some(action) = current_action(&items, id, cx) else { return; };
                    if close(window, cx) { (action.run)(window, cx); }
                })))
    });
    active.set(Some(id));
    id
}

fn command_item(entry: ActionItem, cx: &App) -> KitCommandItem {
    let item = KitCommandItem::new().label(entry.label).keywords([entry.id]).disabled(!entry.enabled);
    let Some(stroke) = entry.keystroke(cx) else { return item; };
    item.child(move |_, _| div().w_full().flex().items_center().justify_between().gap_4()
        .when(!entry.enabled, |row| row.opacity(0.55))
        .child(Label::new(entry.label)).child(Kbd::new(stroke.clone())))
}
