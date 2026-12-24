//! Construct the same view in an arbitrary GPUI window. Call once per
//! attachment, outside render, and keep the entity in the host's state.
use crate::{Herdr, attach};
use gpui_kit::{App, AppContext, Entity};
use gpui_terminal::{GridSize, Result, TerminalStyle, TerminalView};

pub type HerdrView = Entity<TerminalView<Herdr>>;

pub fn terminal_view(
    session: &str,
    address: &str,
    grid: GridSize,
    style: TerminalStyle,
    cx: &mut App,
) -> Result<HerdrView> {
    let terminal = attach(session, address, grid)?;
    Ok(cx.new(|cx| TerminalView::new(terminal, style, cx)))
}
