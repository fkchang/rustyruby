use_plugin '../../../rustyruby-process-stream/rustyruby/bindings/process_stream.rb'
use_plugin '../../../rustyruby-ratatui/rustyruby/bindings/widgets.rb'
use_plugin './learn_workspace.rb'
use_plugin './learn_tui_editor.rb'

# A slot keeps one optional core handle alive across compiled Ruby UI events.
# Only process mechanics live here; records and interaction state remain Ruby.
extend_surface 'os_pipe::ProcessStream' do
  operation :slot, on: :class, args: [], returns: :slot do |_receiver, _args|
    'std::rc::Rc::new(std::cell::RefCell::new(None::<r2r_process_stream::R2rProcess>))'
  end

  operation :launch, on: :slot,
    args: [:string, :string, :string, :string, :string, :string, :string, :string, :string],
    returns: :unit do |slot, args|
    core, action, root, id, compiler, workspace, revision, payload, stop_token = args
    <<~RUST.strip
      {
        let process = r2r_process_stream::Builder::new(#{core})
          .arg(#{action}).arg(#{root}).arg(#{id}).arg(#{compiler})
          .arg(#{workspace}).arg(#{revision}).arg(#{payload}).arg(#{stop_token}).start();
        *#{slot}.borrow_mut() = Some(process);
      }
    RUST
  end

  operation :poll_action, on: :slot, args: [], returns: :event do |slot, _args|
    "#{slot}.borrow_mut().as_mut().expect(\"pending core handle\").poll()"
  end

  operation :finish, on: :slot, args: [], returns: :unit do |slot, _args|
    "{ if let Some(mut process) = #{slot}.borrow_mut().take() { process.close(); } }"
  end

  # Catalog/select/source are finite queries. The argv boundary is identical
  # to actions; no shell or Ruby interpreter runs these requests.
  operation :query, on: :class,
    args: [:string, :string, :string, :string, :string, :string, :string, :string, :string],
    returns: :string do |_receiver, args|
    core, action, root, id, compiler, workspace, revision, payload, stop_token = args
    <<~RUST.strip
      {
        match std::process::Command::new(#{core})
          .arg(#{action}).arg(#{root}).arg(#{id}).arg(#{compiler})
          .arg(#{workspace}).arg(#{revision}).arg(#{payload}).arg(#{stop_token})
          .stdin(std::process::Stdio::null()).output() {
          Ok(output) if output.stdout.len() <= 100_000 => String::from_utf8_lossy(&output.stdout).into_owned(),
          Ok(_) => String::from("error\\tcore response too large\\n"),
          Err(error) => format!("error\\tCannot start learning core: {error}\\n"),
        }
      }
    RUST
  end
end

extend_surface 'ratatui::UI' do
  operation :scroll_lines, on: :paragraph, args: [:int], returns: :paragraph do |paragraph, args|
    "(#{paragraph}).scroll((u16::try_from(#{args[0]}).unwrap_or(u16::MAX), 0))"
  end
end
