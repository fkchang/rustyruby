type ComponentChange = std::rc::Rc<dyn Fn(Value, &mut App)>;

type RecordDetails = Vec<(&'static str, String)>;
type RecordHighlights = Vec<(&'static str, Tone)>;
type RecordErrors = Vec<(&'static str, &'static str)>;

trait FieldControl {
    fn set_value(&mut self, value: &Value, window: &mut Window, cx: &mut App);
    fn set_editing(&self, _enabled: bool, _cx: &mut App) {}
    fn render(&self, enabled: bool, window: &mut Window, cx: &mut App) -> AnyElement;
}

#[derive(Clone, Default)]
struct Activity { running: bool, current: usize, total: usize, label: String }

impl Activity {
    fn percent(&self) -> f32 {
        if self.total == 0 { 0. } else { (self.current as f32 / self.total as f32 * 100.).clamp(0., 100.) }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Tone { Neutral, Info, Success, Warning, Danger }
struct DisplayValue { title: String, text: String, tone: Tone }
type DialogAction = std::rc::Rc<dyn Fn(&mut Window, &mut App)>;
#[derive(Clone)]
struct DialogRequest {
    title: String,
    confirm_label: String,
    can_confirm: bool,
    body: std::rc::Rc<dyn Fn(&mut Window, &mut App) -> AnyElement>,
    on_confirm: DialogAction,
    on_cancel: DialogAction,
}

struct ActionItem {
    id: &'static str,
    label: &'static str,
    shortcut: Option<&'static str>,
    enabled: bool,
    run: DialogAction,
}

impl ActionItem {
    fn keystroke(&self, cx: &App) -> Option<Keystroke> {
        let key = native_shortcut(self.shortcut?);
        Keystroke::parse_with_os(&key, cx.platform_info().os).ok()
    }
}

fn native_shortcut(shortcut: &str) -> std::borrow::Cow<'_, str> {
    match shortcut.strip_prefix("primary-") {
        Some(key) => format!("secondary-{key}").into(),
        None => shortcut.into(),
    }
}

type ActionItems = std::rc::Rc<dyn Fn(&App) -> Vec<ActionItem>>;
type PaletteClose = std::rc::Rc<dyn Fn(gpui_kit::component::dialog::DialogId, &mut Window, &mut App)>;

fn current_action(items: &ActionItems, id: &str, cx: &App) -> Option<ActionItem> {
    items(cx).into_iter().find(|item| item.id == id && item.enabled)
}

struct PaletteRequest {
    items: ActionItems,
    on_close: PaletteClose,
}

struct ContentSlot {
    name: &'static str,
    content: AnyElement,
}

struct EmptyAction {
    element_id: ElementId,
    id: &'static str,
    label: String,
    enabled: bool,
    items: ActionItems,
}

struct EmptyRequest {
    title: String,
    description: String,
    content: Option<ContentSlot>,
    action: Option<EmptyAction>,
}

struct ResizableRequest {
    first: ContentSlot,
    second: ContentSlot,
    first_initial: Pixels,
    first_min: Pixels,
    second_min: Pixels,
}

trait ResizableControl {
    fn render(&self, id: ElementId, request: ResizableRequest) -> AnyElement;
}

#[derive(Clone, Copy)]
struct IconSpec { component: &'static str, name: &'static str }

type ListRows = std::rc::Rc<dyn Fn(std::ops::Range<usize>, &mut Window, &mut App) -> Vec<AnyElement>>;

trait VirtualListControl {
    fn render(&self, id: ElementId, count: usize, filtered: bool, rows: ListRows) -> AnyElement;
    fn reveal(&self, index: usize, filtered: bool);
    fn reset_search_scroll(&self);
}
