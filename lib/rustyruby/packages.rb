require "json"

module RustyRuby
  module Packages
    # RubyGems metadata names a manifest inside the bundle-selected gem.
    def self.resolve(feature, entry_path)
      require "bundler"
      gemfile = ENV["BUNDLE_GEMFILE"]
      unless gemfile && !gemfile.empty?
        require "pathname"
        root = Pathname.new(File.expand_path(entry_path)).dirname.ascend.find { |dir| (dir / "Gemfile").file? }
        return unless root
        gemfile = (root / "Gemfile").to_s
      end
      previous = ENV["BUNDLE_GEMFILE"]
      begin
        if previous != gemfile
          ENV["BUNDLE_GEMFILE"] = gemfile
          Bundler.reset!
        end
        providers = Bundler.definition.specs.to_a
      ensure
        if previous != gemfile
          ENV["BUNDLE_GEMFILE"] = previous
          Bundler.reset!
        end
      end
      matches = providers.filter_map do |spec|
        path = spec.metadata["rustyruby.features"]
        next unless path
        manifest = JSON.parse(File.read(File.join(spec.full_gem_path, path)))
        entry = manifest.fetch("features")[feature]
        next unless entry
        raise ArgumentError, "#{spec.name}: #{feature} needs a source or binding" unless entry["source"] || entry["binding"]
        [entry["source"], entry["binding"]].map { |file| File.join(spec.full_gem_path, file) if file } + [File.dirname(File.expand_path(gemfile))]
      end
      raise ArgumentError, "multiple bundled gems declare #{feature}" if matches.size > 1
      matches.first
    rescue Bundler::BundlerError => error
      raise ArgumentError, "resolving require #{feature.inspect}: #{error.message}"
    end
  end
end
