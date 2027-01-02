# frozen_string_literal: true

module RustyRuby
  # Set once by the executable. Library consumers keep human defaults.
  module CLIOutput
    AGENTS = %w[CODEX_THREAD_ID CODEX_CI CLAUDECODE OPENCODE CURSOR_AGENT GEMINI_CLI].freeze
    JSON_COMMANDS = %w[map catalog check find show guide parity].freeze
    REPORT_COMMANDS = %w[build test verify].freeze
    module_function

    def configure(args, env = ENV)
      flag = args.shift if args.first&.start_with?("--format=")
      mode = flag ? flag.delete_prefix("--format=") : env.fetch("RUSTYRB_FORMAT", "auto")
      if mode == "auto"
        mode = AGENTS.any? { |key| ![nil, "", "0", "false"].include?(env[key]) } ? "compact" : "human"
      end
      abort "rustyrb: use --format=human|compact|json|auto before the command" unless %w[human compact json].include?(mode)
      @compact = mode == "compact"
      if mode == "json"
        return if %w[-h --help].include?(args[1])
        report(args) if REPORT_COMMANDS.include?(args.first)
        unless JSON_COMMANDS.include?(args.first)
          abort "rustyrb: JSON available for #{(JSON_COMMANDS + REPORT_COMMANDS).join(', ')}"
        end
        args.insert(1, "--json") unless args.include?("--json")
      end
    end

    # Only explicit JSON reports buffer a finite build. Keep streaming and
    # program output out of the wrapper, including child rustyrb invocations.
    def report(args)
      require "open3"
      require "json"
      require "rbconfig"
      out, err, status = Open3.capture3({"RUSTYRB_FORMAT"=>"compact"}, RbConfig.ruby, File.expand_path("../../bin/rustyrb", __dir__), *args)
      code = status.exitstatus || 128 + status.termsig
      puts JSON.generate(version: 1, command: args.first, ok: status.success? == true,
                         status: code, stdout: out.scrub, stderr: err.scrub)
      exit code
    end

    def compact? = @compact

    def help(command, text)
      return text if text.lines.size < 5
      [text.lines.first, *text.lines.grep(/^Try:/), "Full details: rustyrb --format=human #{command} --help"]
    end

    def direction(id, focus, callers, callees)
      return "" unless focus
      return "= " if id == focus
      return "<> " if callers.include?(id) && callees.include?(id)
      callers.include?(id) ? "< " : "> "
    end

    def diagnostic_notes(diagnostic)
      notes = diagnostic.fetch("spans", []).filter_map { |span| span["label"] }
      diagnostic.fetch("children", []).each do |child|
        notes << "#{child['level']}: #{child['message']}"
        child.fetch("spans", []).each do |span|
          notes << "replacement: #{span['suggested_replacement'].inspect}" if span["suggested_replacement"]
        end
      end
      (notes.uniq - [diagnostic["message"]]).each { |note| warn note }
    end

    def overview
      puts <<~TEXT
        rustyrb [--format=auto|human|compact|json] COMMAND [options]
        check build run test verify parity emit explain
        find TERM [DIR] | show ID [DIR] | guide [TOPIC] | catalog | map [--source] [--focus ID] PATH
        setup | doctor | skills | repl | cache | context | repair | serve | mcp
        COMMAND --help for usage. --format=human --help for all commands.
      TEXT
    end
  end
end
