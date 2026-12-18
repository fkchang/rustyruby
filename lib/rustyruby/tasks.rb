# frozen_string_literal: true

require "rake"

module RustyRuby
  module Tasks
    extend Rake::DSL

    def self.run(*args)
      require_relative "commands"
      Commands.call(args.compact)
    end

    namespace :new do
      desc "Generate a Ruby conversion bundle"
      task :ruby_feature, [:name] do |_, args|
        Tasks.run("new-ruby-feature", args.name || ENV["NAME"])
      end

      desc "Generate a GPUI Kit component (optional KIND=field, display, etc.)"
      task :gpui_kit_component, [:name] do |_, args|
        options = ENV["KIND"] ? ["--kind", ENV["KIND"]] : []
        Tasks.run("new-gpui-kit-component", args.name || ENV["NAME"], *options)
      end
    end

    desc "Check and preview an extension, or set PUBLISH=1 and SUMMARY to open a draft PR"
    task :makepr, [:path] do |_, args|
      options = []
      options.concat(["--summary", ENV["SUMMARY"]]) if ENV["SUMMARY"]
      options << "--publish" if ENV["PUBLISH"] == "1"
      Tasks.run("makepr", args.path || ENV["DIR"], *options)
    end
  end
end
