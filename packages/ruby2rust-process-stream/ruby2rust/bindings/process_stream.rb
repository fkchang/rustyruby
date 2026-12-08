native_surface 'os_pipe::ProcessStream', version: '=1.2.4' do
  dependency 'rustix', version: '=1.1.6', features: %w[fs process]
  rust_items File.read(File.join(__dir__, '_runtime.rs'))

  operation :command, on: :class, args: [:string], returns: :command do |_receiver, args|
    "r2r_process_stream::Builder::new(#{args[0]})"
  end

  operation :arg, on: :command, args: [:string], returns: :command do |command, args|
    "(#{command}).arg(#{args[0]})"
  end

  operation :cwd, on: :command, args: [:string], returns: :command do |command, args|
    "(#{command}).cwd(#{args[0]})"
  end

  operation :env, on: :command, args: [:string, :string], returns: :command do |command, args|
    "(#{command}).env(#{args[0]}, #{args[1]})"
  end

  operation :unset_env, on: :command, args: [:string], returns: :command do |command, args|
    "(#{command}).unset_env(#{args[0]})"
  end

  operation :start, on: :command, args: [], returns: :process do |command, _args|
    "(#{command}).start()"
  end

  operation :poll, on: :process, args: [], returns: :event do |process, _args|
    "(#{process}).poll()"
  end

  operation :wait, on: :process, args: [], returns: :unit do |process, _args|
    "(#{process}).wait()"
  end

  operation :cancel, on: :process, args: [], returns: :unit do |process, _args|
    "(#{process}).cancel()"
  end

  operation :close, on: :process, args: [], returns: :unit do |process, _args|
    "(#{process}).close()"
  end

  operation :kind, on: :event, args: [], returns: :string do |event, _args|
    "(#{event}).kind.clone()"
  end

  operation :text, on: :event, args: [], returns: :string do |event, _args|
    "(#{event}).text.clone()"
  end

  operation :exit_code, on: :event, args: [], returns: :int do |event, _args|
    "(#{event}).exit_code"
  end

  operation :signal_number, on: :event, args: [], returns: :int do |event, _args|
    "(#{event}).signal_number"
  end
end
