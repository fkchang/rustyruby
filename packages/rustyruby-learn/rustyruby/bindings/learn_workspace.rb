native_surface 'base64::LearnWorkspace', version: '=0.22.1' do
  dependency 'sha2', version: '=0.10.9'
  dependency 'rustix', version: '=1.1.6', features: %w[fs process]
  rust_items File.read(File.join(__dir__, '_learn_workspace.rs'))

  operation :preview_input, on: :class, args: [:string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::preview_input(&#{args[0]})"
  end
  operation :preview_expired, on: :class, args: [], returns: :bool do |_receiver, _args|
    "r2r_learn_workspace::preview_expired()"
  end
  operation :byte_count, on: :class, args: [:string], returns: :int do |_receiver, args|
    "(#{args[0]}).len() as i64"
  end
  operation :preview_diagnostic, on: :class, args: [:string, :string, :string], returns: :string do |_receiver, args|
    "(#{args[0]}).replace(&(#{args[1]}), &(#{args[2]}))"
  end

  operation :open, on: :class, args: [:string, :string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::open(&#{args[0]}, &#{args[1]}, &#{args[2]})"
  end
  operation :save, on: :class, args: [:string, :string, :string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::save(&#{args[0]}, &#{args[1]}, &#{args[2]}, &#{args[3]})"
  end
  operation :reset, on: :class, args: [:string, :string, :string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::reset(&#{args[0]}, &#{args[1]}, &#{args[2]}, &#{args[3]})"
  end
  operation :snapshot, on: :class, args: [:string, :string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::snapshot(&#{args[0]}, &#{args[1]}, &#{args[2]})"
  end
  operation :finish_snapshot, on: :class, args: [:string, :string, :bool], returns: :unit do |_receiver, args|
    "r2r_learn_workspace::finish_snapshot(&#{args[0]}, &#{args[1]}, #{args[2]})"
  end
  operation :stage, on: :class, args: [:string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::stage(&#{args[0]})"
  end
  operation :cleanup_stage, on: :class, args: [:string], returns: :unit do |_receiver, args|
    "r2r_learn_workspace::cleanup_stage(&#{args[0]})"
  end
  operation :stop_requested, on: :class, args: [:string], returns: :bool do |_receiver, args|
    "r2r_learn_workspace::stop_requested(&#{args[0]})"
  end
  operation :valid_stop_token, on: :class, args: [:string], returns: :bool do |_receiver, args|
    "r2r_learn_workspace::valid_stop_token(&#{args[0]})"
  end
  operation :create_stop_token, on: :class, args: [], returns: :string do |_receiver, _args|
    "r2r_learn_workspace::create_stop_token()"
  end
  operation :request_stop, on: :class, args: [:string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::request_stop(&#{args[0]})"
  end
  operation :cleanup_stop_token, on: :class, args: [:string], returns: :unit do |_receiver, args|
    "r2r_learn_workspace::cleanup_stop_token(&#{args[0]})"
  end
  operation :begin_job, on: :class, args: [], returns: :unit do |_receiver, _args|
    "r2r_learn_workspace::begin_job()"
  end
  operation :job_expired, on: :class, args: [], returns: :bool do |_receiver, _args|
    "r2r_learn_workspace::job_expired()"
  end
  operation :job_tick, on: :class, args: [], returns: :unit do |_receiver, _args|
    "r2r_learn_workspace::job_tick()"
  end
  operation :encode, on: :class, args: [:string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::encode(&#{args[0]})"
  end
  operation :university_progress, on: :class, args: [:string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::university_progress(&#{args[0]}, &#{args[1]})"
  end
  operation :complete_university, on: :class, args: [:string, :string, :string], returns: :string do |_receiver, args|
    "r2r_learn_workspace::complete_university(&#{args[0]}, &#{args[1]}, &#{args[2]})"
  end
end
