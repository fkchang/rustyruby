# frozen_string_literal: true

require "io/console"
require "io/wait"
require "optparse"
require "rbconfig"

module RustyRuby
  # Runs before a Rust toolchain or any optional gems are available.
  class SetupMenu
    PARTS = {
      "learn" => "Examples and University (terminal)",
      "ratcn" => "Terminal application components",
      "gpui" => "Desktop UI and learning browser (macOS)",
      "topcoat" => "Web applications",
      "seaorm" => "SQLite models and desktop database editors",
      "resources" => "Shared application generator",
      "ratatui" => "Low-level terminal bindings",
      "process-stream" => "POSIX subprocess streams"
    }.freeze

    def initialize(setup, input: $stdin, output: $stderr, mac: RUBY_PLATFORM.include?("darwin"))
      @setup, @input, @output, @mac = setup, input, output, mac
      @interactive = input.tty? && output.tty?
      @repl = true
    end

    def run(arguments)
      parse(arguments)
      parts = selection
      return unless parts
      packages = dependencies(parts)
      missing = packages.reject { |name| installed?(name) }
      review(packages, missing) unless parts.empty? && !@dry_run && !@menu
      return if @dry_run
      needs_review = @menu || (!missing.empty? && !@yes)
      return if needs_review && !confirmed?

      @setup.run(yes: @yes, repl: @repl)
      install(missing) unless missing.empty?
      @output.puts "Try rustyrb examples or rustyrb university." if packages.include?("learn")
    rescue Interrupt
      @output.puts "Setup interrupted."
      exit 130
    end

    private

    def parse(arguments)
      parser = OptionParser.new do |opts|
        opts.on("--yes") { @yes = true }
        opts.on("--no-repl") { @repl = false }
        opts.on("--local") { @local = true }
        opts.on("--dry-run") { @dry_run = true }
        opts.on("--profile NAME") { |value| @profile = value }
        opts.on("--with LIST") { |value| @parts = value.split(",", -1).map(&:strip).uniq }
      end
      flags = arguments.grep(/\A-/).map { |arg| arg.split("=", 2).first }
      allowed = %w[--yes --no-repl --local --dry-run --profile --with]
      raise ArgumentError, Commands::HELP["setup"] unless flags.uniq == flags && (flags - allowed).empty?
      parser.parse!(arguments)
      raise ArgumentError, Commands::HELP["setup"] unless arguments.empty? && !(@profile && @parts)
      raise ArgumentError, "Choose minimal, learn or nobu" if @profile && !%w[minimal learn nobu].include?(@profile)
      if @parts && (@parts.empty? || (@parts - PARTS.keys).any?)
        raise ArgumentError, "Choose from #{PARTS.keys.join(', ')}"
      end
    end

    def selection
      return @parts if @parts
      @menu = !@profile && @interactive && !@yes && @repl && !@dry_run
      profile = @menu ? choose_profile : (@profile || "minimal")
      case profile
      when "minimal" then []
      when "learn" then @mac ? %w[learn gpui] : %w[learn]
      when "nobu" then ["nobu"]
      when "custom" then choose_parts
      end
    end

    def choose_profile
      choices = {
        "learn" => "The Apprentice  ·  Examples and University#{@mac ? ' (terminal + desktop)' : ' (terminal)'}",
        "nobu" => "Nobu  ·  Omakase, the complete collection",
        "minimal" => "The Specialist  ·  Compiler, tests and REPL",
        "custom" => "À la carte  ·  Pick individual tools"
      }
      index = pick("Choose your setup", choices.values, !source_package?("nobu") && installed?("nobu") ? 1 : 0)
      choices.keys[index] if index
    end

    def choose_parts
      options = {"repl" => "Interactive REPL (Evcxr)"}.merge(PARTS)
      selected = ["repl"]
      return unless pick("Choose tools", options.values, 0, selected: selected, keys: options.keys)
      @repl = !!selected.delete("repl")
      selected
    end

    def pick(title, rows, index, selected: nil, keys: nil)
      @output.print "\e[?1049h\e[?25l"
      @input.raw do
        loop do
          lines = ["RustyRuby  /  Nobu", "", title, ""]
          rows.each_with_index do |label, i|
            box = selected ? (selected.include?(keys[i]) ? "[x] " : "[ ] ") : ""
            lines << "#{i == index ? '›' : ' '} #{box}#{label}"
          end
          lines << "" << "↑↓ Move   #{'Space Toggle   ' if selected}Enter Review   q Cancel"
          @output.print "\e[H\e[2J", lines.join("\r\n")
          @output.flush
          case read_key
          when "k", "\e[A" then index = (index - 1) % rows.size
          when "j", "\e[B" then index = (index + 1) % rows.size
          when " "
            next unless selected
            key = keys[index]
            selected << key unless selected.delete(key)
          when "\r", "\n" then return index
          when nil, "q", "\x03", "\x04", "\e" then return
          end
        end
      end
    ensure
      @output.print "\e[?25h\e[?1049l"
      @output.flush
    end

    def read_key
      key = @input.getc
      return key unless key == "\e" && @input.wait_readable(0.1)
      key += @input.getc.to_s
      key += @input.getc.to_s if key == "\e[" && @input.wait_readable(0.1)
      key
    end

    def dependencies(parts)
      return PARTS.keys + ["nobu"] if parts.include?("nobu")
      parts.include?("learn") ? (%w[process-stream ratatui] + parts).uniq : parts
    end

    def version
      core = Gem.loaded_specs["rustyruby"]&.version&.to_s
      return core if core && core != "0.0.1"
      ENV.fetch("RUSTYRUBY_RELEASE_VERSION", "0.1.0")
    end

    def installed?(part)
      return true if source_package?(part)
      Gem::Specification.find_all_by_name("rustyruby-#{part}", "= #{version}").any?
    end

    def source_package?(part)
      return false if @local || ENV["RUSTYRUBY_RELEASE_VERSION"] || Gem.loaded_specs["rustyruby"]
      root = File.expand_path("../..", __dir__)
      folder = %w[resources nobu].include?(part) ? root : File.join(root, "packages", "rustyruby-#{part}")
      File.file?(File.join(folder, "rustyruby-#{part}.gemspec"))
    end

    def review(packages, missing)
      @output.puts "RustyRuby  /  Setup review", "Compiler and tests included. REPL #{@repl ? 'enabled' : 'skipped'}."
      packages.each do |part|
        status = missing.include?(part) ? "Install" : "Found"
        status = "Source" if source_package?(part)
        @output.puts "  #{status.ljust(7)}  rustyruby-#{part} #{version}"
      end
      @output.puts "Desktop apps run on macOS." if !@mac && packages.include?("gpui")
      if packages.include?("gpui") && !packages.include?("seaorm") && !installed?("seaorm")
        @output.puts "Database editors also need rustyruby-seaorm."
      end
      return if missing.empty?
      @output.puts "RubyGems will resolve supporting dependencies#{@local ? ' locally' : ''}."
    end

    def confirmed?
      raise ArgumentError, "Run setup interactively or add --yes to install gems." unless @interactive
      @output.print "Continue with setup? [Y/n] "
      @output.flush
      answer = @input.gets
      answer && ["", "y", "yes"].include?(answer.strip.downcase)
    end

    def install(missing)
      command = [RbConfig.ruby, "-S", "gem", "install", "--no-document"]
      command << "--local" if @local
      command.concat(missing.map { |part| "rustyruby-#{part}:#{version}" })
      raise ArgumentError, "Gem installation failed. Check the errors above and rerun setup." unless system(*command)
    end
  end
end
