# frozen_string_literal: true

require "fileutils"

module RustyRuby
  module Skills
    ROOT = File.expand_path("../../.agents/skills", __dir__)
    NAMES = %w[rustyruby rustyruby-feature rustyruby-gpui-component rustyruby-optimize].freeze

    module_function

    def call(args)
      if args.empty? || args == ["list"]
        NAMES.each { |name| puts File.join(ROOT, name, "SKILL.md") }
        return
      end
      raise ArgumentError, Commands::HELP["skills"] unless args.shift == "install"
      destination = if args.empty?
        ".agents/skills"
      elsif args.size == 2 && args.first == "--to" && !args.last.empty?
        args.last
      else
        raise ArgumentError, Commands::HELP["skills"]
      end
      install(File.expand_path(destination))
    end

    def install(destination)
      files = NAMES.to_h do |name|
        path = File.join(destination, name, "SKILL.md")
        source = File.binread(File.join(ROOT, name, "SKILL.md"))
        raise ArgumentError, "Refusing linked skill: #{name}" if File.symlink?(File.dirname(path)) || File.symlink?(path)
        if File.exist?(path) && (!File.file?(path) || File.binread(path) != source)
          raise ArgumentError, "Existing skill differs: #{path}. Use --to with a fresh directory to compare."
        end
        [path, source]
      end
      files.each do |path, source|
        unless File.exist?(path)
          FileUtils.mkdir_p(File.dirname(path))
          File.open(path, "wbx") { |file| file.write(source) }
        end
        puts path
      end
    end
  end
end
