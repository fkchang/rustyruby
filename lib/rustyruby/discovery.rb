# frozen_string_literal: true

module RustyRuby
  module Discovery
    GUIDES = {
      "navigation" => ["Locate a helper", "find TERM lib", "show ID lib --sig", "show ID lib --callers", "map --focus ID app.rb"],
      "catalog" => ["Check a receiver method", "find TERM", "show 'Hash#fetch' --example", "catalog Hash"],
      "checks" => ["Check an edit", "check app.rb", "test --affected app.rb test", "verify app.rb --tests test"],
      "ownership" => ["Inspect effects and generated code", "map --effects app.rb", "explain app.rb:12", "emit app.rb"],
      "parity" => ["Compare a line processor with CRuby", "parity --seed 4512 --cases 64 app.rb"]
    }.freeze
    module_function

    def call(command, args)
      json = args.delete("--json")
      row = case command
      when "find" then find(args)
      when "show" then show(args)
      when "guide" then guide(args)
      end
      puts(json ? JSON.generate(row) : text(row))
    end

    def validate(command, args, range)
      return if range.cover?(args.size) && args.none? { |s| s.strip.empty? || s.start_with?("-") }
      raise ArgumentError, Commands::HELP.fetch(command)
    end

    def find(args)
      all = args.delete("--all")
      validate("find", args, 1..2)
      term, path = args
      rows = path ? SourceMap.new(path).search(term) : []
      Catalog.index.each do |receiver, methods|
        methods.each do |name|
          id = "#{receiver}##{name}"
          rows << {id: id, builtin: true} if id.downcase.include?(term.downcase)
        end
      end
      {matches: all ? rows : rows.first(20), total: rows.size}
    end

    def show(args)
      flags, args = args.partition { |arg| %w[--sig --callers --body --example].include?(arg) }
      raise ArgumentError, Commands::HELP.fetch("show") if flags.size > 1
      validate("show", args, 1..2)
      detail = flags.first&.delete_prefix("--") || "sig"
      id, path = args
      return SourceMap.new(path).describe(id, detail) if path
      raise ArgumentError, "supply a source path for #{id}" unless id.include?("#") && %w[sig example].include?(detail)
      data = Catalog.lookup(id)
      key = detail == "sig" ? :signature : :example
      result = data.slice(:id, :supported, key, :limits)
      result[:notice] = "No #{key} indexed" unless result[key]
      result
    end

    def guide(args)
      validate("guide", args, 0..1)
      return {topics: GUIDES.transform_values(&:first)} if args.empty?
      title, *commands = GUIDES.fetch(args.first) { raise ArgumentError, "unknown topic. Try rustyrb guide" }
      {title: title, commands: commands.map { |s| "rustyrb #{s}" }}
    end

    def text(row)
      return row[:topics].map { |k,v| "#{k}  #{v}" } if row[:topics]
      return [row[:title], *row[:commands]] if row[:commands]
      if row[:matches]
        lines = row[:matches].map { |r| "#{r[:id]} #{r[:builtin] ? 'builtin' : r[:definitions].join(', ')}" }
        lines << "No indexed matches" if lines.empty?
        lines << "#{lines.size}/#{row[:total]} matches. Narrow TERM or use --all." if lines.size < row[:total]
        return lines
      end
      return [Catalog.text(row), row[:notice]].compact if row.key?(:supported)
      return [row[:coverage], "#{row[:id]} callers: #{row[:callers].join(', ')}"] if row[:callers]
      ["#{row[:signature] || row[:id]} #{row[:location]}", row[:body]].compact
    end
  end
end
