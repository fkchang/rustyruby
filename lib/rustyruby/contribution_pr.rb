# frozen_string_literal: true

require_relative "generators"
require "securerandom"

module RustyRuby
  class ContributionPR
    UPSTREAM = "fkchang/rustyruby"

    def self.call(arguments)
      publish = false
      summary = nil
      OptionParser.new do |parser|
        parser.on("--summary TEXT") { |text| summary = text.strip }
        parser.on("--publish") { publish = true }
        parser.require_exact = true
      end.parse!(arguments)
      raise ArgumentError, Commands::HELP.fetch("makepr") if arguments.size > 1
      raise ArgumentError, "Describe your change with --summary TEXT before publishing." if publish && summary.to_s.empty?

      new(ContributionBundle.new(arguments.first || "."), summary).run(publish)
    end

    def initialize(bundle, summary)
      @bundle = bundle
      @summary = summary
    end

    def run(publish)
      before = @bundle.hashes
      if @bundle.kind == "ruby-feature"
        Generators.check_feature(@bundle.root)
      else
        Generators.component(["check", @bundle.root])
      end
      receipt = @bundle.verified_receipt
      raise ArgumentError, "Bundle changed during verification. Retry the check." unless before == receipt.fetch("hashes")

      puts "Draft for #{UPSTREAM} on main", title, @summary.to_s
      before.each_key { |path| puts "  #{@bundle.upstream_path}/#{path}" }
      unless publish
        puts "Local preview only. Add --publish --summary 'Describe the behavior and limits' to open a draft PR."
        return
      end

      Dir.mktmpdir("rustyruby-pr-") do |tmp|
        export = @bundle.export(File.join(tmp, "export"))
        snapshot = ContributionBundle.new(File.join(export, @bundle.upstream_path))
        raise ArgumentError, "Export changed after verification." unless snapshot.hashes == before
        prepare_checkout(tmp, snapshot)
        publish_draft(receipt)
      end
    end

    private

    def title
      "Add #{@bundle.name.tr('_', ' ')} #{@bundle.kind == 'ruby-feature' ? 'Ruby feature' : 'GPUI Kit component'}"
    end

    # Keep the application's index, remotes and commits out of the contribution.
    def prepare_checkout(tmp, snapshot)
      @cwd = tmp
      @branch = "codex/#{snapshot.name}-#{SecureRandom.hex(4)}"
      command("gh", "repo", "clone", UPSTREAM, "upstream", "--", "--depth=1", "--branch=main")
      @cwd = File.join(tmp, "upstream")
      command("git", "switch", "-c", @branch)
      snapshot.hashes.each_key do |name|
        target = File.join(snapshot.upstream_path, name)
        reject_links(target)
        destination = File.join(@cwd, target)
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.copy_file(snapshot.file(name), destination)
        command("git", "add", "--", target)
      end
      changes = command("git", "diff", "--cached", "--name-only")
      raise ArgumentError, "No changes from upstream main." if changes.empty?
      command("git", "diff", "--cached", "--check")
      command("git", "commit", "-m", title)
    end

    def reject_links(relative)
      path = @cwd
      relative.split("/").each do |part|
        path = File.join(path, part)
        raise ArgumentError, "Unsafe upstream path: #{relative}" if File.symlink?(path) || part.casecmp?(".git")
      end
    end

    def publish_draft(receipt)
      login = command("gh", "api", "user", "--jq", ".login")
      repo = "#{login}/rustyruby"
      if repo != UPSTREAM
        command("gh", "repo", "fork", UPSTREAM, "--clone=false", "--remote=false")
        parent = command("gh", "api", "repos/#{repo}", "--jq", ".parent.full_name")
        raise ArgumentError, "#{repo} is not a fork of #{UPSTREAM}" unless parent == UPSTREAM
      end
      command("git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
        "push", "https://github.com/#{repo}.git", "HEAD:refs/heads/#{@branch}")
      puts "Pushed #{repo} branch #{@branch}."
      head = repo == UPSTREAM ? @branch : "#{login}:#{@branch}"
      body = "#{@summary}\n\n## Verification\n\n#{receipt.fetch('summary')}\n"
      puts command("gh", "pr", "create", "--repo", UPSTREAM, "--base", "main", "--head", head,
        "--draft", "--title", title, "--body", body)
    end

    def command(*args)
      env = ENV.keys.grep(/\AGIT_(?:DIR|WORK_TREE|INDEX_FILE|COMMON_DIR|OBJECT_DIRECTORY|ALTERNATE_OBJECT_DIRECTORIES)\z/).to_h { |key| [key, nil] }
      out, err, status = Open3.capture3(env, *args, chdir: @cwd)
      raise ArgumentError, "#{args.first} failed: #{err}#{out}" unless status.success?
      out.strip
    end
  end
end
