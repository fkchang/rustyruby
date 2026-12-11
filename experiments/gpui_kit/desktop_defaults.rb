module GpuiSpike
  module DesktopDefaults
    def desktop_options(app)
      positional, opts = options(app, 1, ['quit'], block: true)
      quit = opts['quit']
      fail_at(quit, 'quit: expects true or false') if quit && !quit.is_a?(Prism::TrueNode) && !quit.is_a?(Prism::FalseNode)
      [string(positional.first), !quit.is_a?(Prism::FalseNode)]
    end

    def desktop_defaults
      <<~RUST
        gpui_kit::actions!(desktop, [DesktopQuit]);
        fn install_desktop_defaults(cx: &mut App, title: &'static str, quit: bool) {
          if !quit { return; }
          cx.on_action(|_: &DesktopQuit, cx| cx.quit());
          cx.bind_keys([KeyBinding::new(
            if cfg!(target_os = "macos") { "cmd-q" } else { "ctrl-q" }, DesktopQuit, None
          )]);
          cx.set_menus([Menu::new(title).items([MenuItem::action("Quit", DesktopQuit)])]);
        }
      RUST
    end
  end
end
