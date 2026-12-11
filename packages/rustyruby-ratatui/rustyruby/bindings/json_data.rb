use_plugin './interactive.rb'

extend_surface 'ratatui::UI' do
  dependency 'serde_json', version: '=1.0.151'
  operation :pairs, on: :class, args: [], returns: :pairs do |_receiver, _args|
    'std::collections::BTreeMap::<String, String>::new()'
  end

  operation :save, on: :pairs, args: [:string, :string], returns: :unit do |pairs, args|
    "{ #{pairs}.insert(#{args[0]}, #{args[1]}); }"
  end

  operation :length, on: :pairs, args: [], returns: :int do |pairs, _args|
    "i64::try_from(#{pairs}.len()).expect(\"pair count exceeds i64\")"
  end

  operation :key_at, on: :pairs, args: [:int], returns: :string do |pairs, args|
    "#{pairs}.iter().nth(usize::try_from(#{args[0]}).expect(\"pair index must be nonnegative\")).expect(\"pair index out of bounds\").0.clone()"
  end

  operation :value_at, on: :pairs, args: [:int], returns: :string do |pairs, args|
    "#{pairs}.iter().nth(usize::try_from(#{args[0]}).expect(\"pair index must be nonnegative\")).expect(\"pair index out of bounds\").1.clone()"
  end

  # Ruby owns whether to output; serde_json handles the actual serialization.
  operation :json, on: :class, args: [:pairs], returns: :string do |_receiver, args|
    "serde_json::to_string(&#{args[0]}).expect(\"serializing string pairs cannot fail\")"
  end
end
