require 'json'
require 'digest'
require 'fileutils'
require 'tmpdir'
require 'time'

module RustyRuby
  class ContributionBundle
    attr_reader :root, :manifest

    def initialize(path)
      @root = File.realpath(path)
      raise ArgumentError, 'manifest must not be a symlink' if File.symlink?(File.join(root, 'component.json'))
      @manifest = JSON.parse(File.read(File.join(root, 'component.json')))
      raise ArgumentError, 'manifest must be an object' unless manifest.is_a?(Hash)
      raise ArgumentError, 'unsupported contribution API version' unless manifest['api_version'] == 1
      raise ArgumentError, 'invalid contribution name' unless manifest['name'].is_a?(String) && manifest['name'].match?(/\A[a-z][a-z0-9_]*\z/)
      raise ArgumentError, 'unknown contribution kind' unless %w[gpui-kit-component ruby-feature].include?(manifest['kind'])
      raise ArgumentError, 'files must include component.json' unless manifest['files'].is_a?(Array) && manifest['files'].include?('component.json')
      raise ArgumentError, 'duplicate contribution files' unless manifest['files'].uniq == manifest['files']
      manifest['files'].each { |name| file(name) }
    end

    def name = manifest.fetch('name')
    def kind = manifest.fetch('kind')
    def file(name)
      raise ArgumentError, "undeclared contribution file #{name}" unless manifest.fetch('files').include?(name)
      raise ArgumentError, 'invalid contribution file path' unless name.is_a?(String) && name.match?(/\A[a-zA-Z0-9_][a-zA-Z0-9_.\/-]*\z/) && !name.split('/').include?('..')
      path = File.join(root, name)
      raise ArgumentError, "missing or external contribution file #{name}" unless File.file?(path) && !File.symlink?(path) && File.realpath(path).start_with?(root + '/')
      path
    end
    def hashes = manifest['files'].sort.to_h { |name| [name, Digest::SHA256.file(file(name)).hexdigest] }

    def receipt!(summary)
      File.write(File.join(root, '.rustyrb-check.json'), JSON.pretty_generate(api_version: 1, checked_at: Time.now.utc.iso8601, summary: summary, hashes: hashes) + "\n")
    end
    def verified_receipt
      path = File.join(root, '.rustyrb-check.json')
      raise ArgumentError, 'Run the check command before exporting.' unless File.file?(path)
      receipt = JSON.parse(File.read(path))
      raise ArgumentError, 'Invalid check receipt; run check again.' unless receipt.is_a?(Hash) && receipt['api_version'] == 1 && receipt['summary'].is_a?(String) && receipt['checked_at'].is_a?(String)
      raise ArgumentError, 'Source changed since the last check; run check again.' unless receipt['hashes'] == hashes
      receipt
    end

    def upstream_path
      kind == 'gpui-kit-component' ? "packages/rustyruby-gpui/lib/rustyruby/desktop/components/#{name}" : "lib/rustyruby/features/#{name}"
    end

    def export(destination)
      receipt = verified_receipt
      target = File.expand_path(destination)
      raise ArgumentError, "destination already exists: #{target}" if File.exist?(target) || File.symlink?(target)
      FileUtils.mkdir_p(File.dirname(target))
      staging = Dir.mktmpdir('.rustyrb-export-', File.dirname(target))
      begin
        folder = File.join(staging, upstream_path)
        FileUtils.mkdir_p(folder)
        manifest['files'].each do |name|
          output = File.join(folder, name); FileUtils.mkdir_p(File.dirname(output)); FileUtils.cp(file(name), output)
        end
        File.write(File.join(staging, 'PR.md'), <<~MD)
          # Add #{self.name.tr('_', ' ')} #{kind}

          ## Behavior

          Describe the user-visible behavior and supported limits before opening a PR.
          The bundle README and examples contain the current implementation contract.

          ## Verification

          #{receipt.fetch('summary')}

          Checked at #{receipt.fetch('checked_at')}. The accompanying receipt records source hashes.
          Re-run verification after edits; this receipt is provenance, not a substitute for review.

          ## Apply

          Copy `#{upstream_path}/` into a clean RustyRuby checkout at the same relative path.
          Review the diff, run the repository's required checks, and open a draft PR.
          No repository was modified or remote PR opened by this export.
        MD
        File.write(File.join(staging, 'verification.json'), JSON.pretty_generate(receipt) + "\n")
        raise ArgumentError, 'destination appeared during export' if File.exist?(target)
        File.rename(staging, target)
      ensure
        FileUtils.remove_entry(staging) if File.exist?(staging)
      end
      target
    end

    def self.create(destination, files)
      target = File.expand_path(destination)
      raise ArgumentError, "destination already exists: #{target}" if File.exist?(target) || File.symlink?(target)
      FileUtils.mkdir_p(File.dirname(target))
      staging = Dir.mktmpdir('.rustyrb-generator-', File.dirname(target))
      begin
        files.each { |name, content| File.write(File.join(staging, name), content) }
        raise ArgumentError, 'destination appeared during generation' if File.exist?(target)
        File.rename(staging, target)
      ensure
        FileUtils.remove_entry(staging) if File.exist?(staging)
      end
      target
    end
  end
end
