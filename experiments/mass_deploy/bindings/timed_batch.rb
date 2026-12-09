# A small, checked declaration language for timed terminal batches. The Ruby
# source owns the plan, screen copy, and controls; the Rust runtime only runs
# the resulting typed specification.
program_entry :batch, dependencies: { "ratatui" => "=0.30.2", "serde_json" => "1" } do |declarations, compiler|
  fail_at = ->(node, message) { compiler.declaration_error(node, message) }
  fail_at.call(declarations.last, 'expected one batch declaration') unless declarations.one?

  arguments = ->(node) { node.arguments&.arguments || [] }
  named = lambda do |node, name|
    node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == name &&
      !node.safe_navigation?
  end
  statements = lambda do |node, label|
    block = node.block
    fail_at.call(node, "#{label} requires a do/end block") unless block.is_a?(Prism::BlockNode)
    fail_at.call(block, "#{label} takes no block parameters") if block.parameters
    fail_at.call(block, "#{label} requires declarations") unless block.body.is_a?(Prism::StatementsNode) &&
      !block.body.body.empty?
    block.body.body
  end
  no_block = ->(node, label) { fail_at.call(node, "#{label} does not take a block") if node.block }
  string = lambda do |node, label|
    fail_at.call(node, "#{label} must be a literal string") unless node.is_a?(Prism::StringNode)
    node.unescaped
  end
  symbol = lambda do |node, label|
    fail_at.call(node, "#{label} must be a literal symbol") unless node.is_a?(Prism::SymbolNode)
    node.unescaped.to_sym
  end
  keywords = lambda do |node, label, allowed|
    args = arguments.call(node).dup
    hash = args.last.is_a?(Prism::KeywordHashNode) ? args.pop : nil
    options = {}
    hash&.elements&.each do |pair|
      fail_at.call(pair, "#{label} requires literal keyword names") unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
      key = pair.key.unescaped.to_sym
      fail_at.call(pair.key, "unsupported #{label} option #{key}") unless allowed.include?(key)
      fail_at.call(pair.key, "duplicate #{label} option #{key}") if options.key?(key)
      options[key] = pair.value
    end
    [args, options]
  end

  app = declarations.first
  fail_at.call(app, 'batch expects one literal title') unless arguments.call(app).one?
  title = string.call(arguments.call(app).first, 'batch title')
  sections = {}
  statements.call(app, 'batch').each do |section|
    key = %i[plan view keys].find { |name| named.call(section, name) }
    fail_at.call(section, 'batch expects plan, view, and keys declarations') unless key
    fail_at.call(section, "#{key} takes no arguments") unless arguments.call(section).empty?
    fail_at.call(section, "duplicate #{key} declaration") if sections.key?(key)
    sections[key] = section
  end
  %i[plan view keys].each { |name| fail_at.call(app, "batch requires #{name}") unless sections.key?(name) }

  stages = []
  statements.call(sections.fetch(:plan), 'plan').each do |group|
    kind = %i[sequential parallel].find { |name| named.call(group, name) }
    fail_at.call(group, 'plan expects sequential or parallel groups') unless kind
    fail_at.call(group, "#{kind} takes no arguments") unless arguments.call(group).empty?
    jobs = statements.call(group, kind.to_s).map do |phase|
      fail_at.call(phase, 'group expects phase declarations') unless named.call(phase, :phase)
      no_block.call(phase, 'phase')
      args, opts = keywords.call(phase, 'phase', [:seconds])
      fail_at.call(phase, 'phase expects a literal label and seconds:') unless args.one? && opts.key?(:seconds)
      label = string.call(args.first, 'phase label')
      seconds = opts.fetch(:seconds)
      fail_at.call(seconds, 'phase seconds: must be a positive integer literal') unless
        seconds.is_a?(Prism::IntegerNode) && seconds.value.positive?
      fail_at.call(seconds, 'phase seconds: exceeds the supported duration') if seconds.value > (2**64 - 1) / 1000
      [label, seconds.value * 1000]
    end
    kind == :sequential ? jobs.each { |job| stages << [job] } : stages << jobs
  end

  view = {}
  fields = { note: 1, confirm: 1, spinner: 1, success: 1, cancelled: 1, table: 3, statuses: 3 }
  statements.call(sections.fetch(:view), 'view').each do |line|
    name = fields.keys.find { |field| named.call(line, field) }
    fail_at.call(line, "view expects #{fields.keys.join(', ')}") unless name
    no_block.call(line, name.to_s)
    fail_at.call(line, "duplicate #{name} declaration") if view.key?(name)
    args = arguments.call(line)
    fail_at.call(line, "#{name} expects #{fields.fetch(name)} literal string(s)") unless args.size == fields.fetch(name)
    view[name] = args.map { |arg| string.call(arg, name.to_s) }
  end
  fields.each_key { |name| fail_at.call(sections.fetch(:view), "view requires #{name}") unless view.key?(name) }

  keys = {}
  statements.call(sections.fetch(:keys), 'keys').each do |binding|
    fail_at.call(binding, 'keys expects on_key declarations') unless named.call(binding, :on_key)
    no_block.call(binding, 'on_key')
    args = arguments.call(binding)
    fail_at.call(binding, 'on_key expects one character and an action symbol') unless args.size == 2
    key = string.call(args.first, 'on_key character')
    fail_at.call(args.first, 'on_key character must be exactly one character') unless key.length == 1
    action = symbol.call(args.last, 'on_key action')
    fail_at.call(args.last, "unsupported on_key action #{action}") unless %i[start cancel quit].include?(action)
    fail_at.call(binding, "duplicate on_key action #{action}") if keys.key?(action)
    fail_at.call(binding, "duplicate on_key character #{key}") if keys.value?(key)
    keys[action] = key
  end
  %i[start cancel quit].each { |action| fail_at.call(sections.fetch(:keys), "keys requires #{action}") unless keys.key?(action) }

  rust_escape = lambda do |value, delimiter|
    value.codepoints.map do |codepoint|
      case codepoint
      when 0 then '\\0'
      when 9 then '\\t'
      when 10 then '\\n'
      when 13 then '\\r'
      when 92 then '\\\\'
      when delimiter.ord then "\\#{delimiter}"
      when 0...32, 127...160 then "\\u{#{codepoint.to_s(16)}}"
      else codepoint.chr(Encoding::UTF_8)
      end
    end.join
  end
  rust_string = ->(value) { %Q("#{rust_escape.call(value, '"')}") }
  rust_char = ->(value) { "'#{rust_escape.call(value, "'")}'" }
  rust_stages = stages.map do |stage|
    "vec![#{stage.map { |label, ms| "JobSpec { label: #{rust_string.call(label)}, duration_ms: #{ms} }" }.join(', ')}]"
  end.join(', ')
  headers = view.fetch(:table).map { |field| rust_string.call(field) }.join(', ')
  statuses = view.fetch(:statuses).map { |field| rust_string.call(field) }.join(', ')
  items = File.read(File.join(__dir__, '_timed_batch.rs'), encoding: 'UTF-8')
  items += File.read(File.join(__dir__, '_batch_replay.rs'), encoding: 'UTF-8')
  spec = <<~RUST
    BatchSpec {
      title: #{rust_string.call(title)},
      note: #{rust_string.call(view.fetch(:note).first)},
      confirm: #{rust_string.call(view.fetch(:confirm).first)},
      spinner: #{rust_string.call(view.fetch(:spinner).first)},
      success: #{rust_string.call(view.fetch(:success).first)},
      cancelled: #{rust_string.call(view.fetch(:cancelled).first)},
      headers: [#{headers}],
      statuses: [#{statuses}],
      start_key: #{rust_char.call(keys.fetch(:start))},
      cancel_key: #{rust_char.call(keys.fetch(:cancel))},
      quit_key: #{rust_char.call(keys.fetch(:quit))},
      stages: vec![#{rust_stages}],
    }
  RUST
  startup = <<~RUST
    if let Err(error) = run_batch(#{spec}) {
      eprintln!("batch: {error}");
      std::process::exit(1);
    }
  RUST
  [items, startup]
end
