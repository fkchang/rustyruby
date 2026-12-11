type ComponentChange = std::rc::Rc<dyn Fn(Value, &mut App)>;

trait FieldControl {
    fn set_value(&mut self, value: &Value, window: &mut Window, cx: &mut App);
    fn render(&self, enabled: bool, window: &mut Window, cx: &mut App) -> AnyElement;
}

#[derive(Clone, Default)]
struct Activity { running: bool, current: usize, total: usize, label: String }

impl Activity {
    fn percent(&self) -> f32 {
        if self.total == 0 { 0. } else { (self.current as f32 / self.total as f32 * 100.).clamp(0., 100.) }
    }
}
