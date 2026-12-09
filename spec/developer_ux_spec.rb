require "rspec"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "json"

RSpec.describe "Ruby developer workflow" do
  let(:root) { File.expand_path("..", __dir__) }
  let(:ruby) { RbConfig.ruby }
  let(:cli) { [ruby, File.join(root, "bin/ruby2rust")] }

  around do |example|
    Dir.mktmpdir("ruby2rust-ux-") do |dir|
      @dir = dir
      example.run
    end
  end

  def invoke(*args, success: true)
    out, err, status = Open3.capture3({"BUNDLE_GEMFILE" => nil}, *args, chdir: @dir)
    expect(status.success?).to eq(success), "#{args.inspect}\n#{out}#{err}"
    out + (success ? "" : err)
  end

  it "runs a one-line script, rebuilds its own binary, and protects unrelated files" do
    file = File.join(@dir, "hello.rb")
    File.write(file, "puts \"hello\"\n")
    expect(invoke(*cli, "hello.rb")).to eq("hello\n")
    expect(invoke("./hello")).to eq("hello\n")
    File.write(file, "puts \"again\"\n")
    expect(invoke(*cli, "hello.rb")).to eq("again\n")
    File.write(File.join(@dir, "hello"), "user file")
    expect(invoke(*cli, "hello.rb", success: false)).to include("already exists")
    expect(File.read(File.join(@dir, "hello"))).to eq("user file")
  end

  it "runs identical application tests with local classes, a Ruby path gem, and its Rust binding" do
    sample = File.join(root, "examples/vote_report")
    # Start from source to exercise first resolution, even after a local build.
    %w[Gemfile Gemfile.lock gems lib test votes.rb raw_decimal.rb].each do |entry|
      FileUtils.cp_r(File.join(sample, entry), @dir)
    end
    label = File.join(@dir, "lib/vote_label.rb")
    provider = File.join(@dir, "gems/vote_label")
    ordinary = File.read(File.join(provider, "lib/vote_label_class.rb")).sub("DecimalBuffer.new.format(count)", "count")
    File.write(label, ordinary)
    report = File.join(@dir, "lib/report.rb")
    packaged = File.read(report)
    File.write(report, packaged.sub('require "vote_label"', 'require_relative "vote_label"'))

    verify = lambda do |bundled|
      args = ["pear", "apple", "pear"]
      interpreter = bundled ? [ruby, "-rbundler/setup"] : [ruby]
      expected = invoke(*interpreter, "votes.rb", *args)
      expect(expected).to eq("pear: 2\napple: 1\n")
      expect(invoke(*cli, "votes.rb", "--", *args)).to eq(expected)
      expect(invoke("./votes", *args)).to eq(expected)
      expect(invoke(*interpreter, "test/report_test.rb")).to include("0 failures")
      expect(invoke(*cli, "test")).to include("4 examples, 0 failures")
    end
    verify.call(false)

    File.write(report, packaged)
    FileUtils.mv(label, File.join(provider, "lib/local_label.rb"))
    manifest = File.join(provider, "ruby2rust/features.json")
    native = File.read(manifest)
    File.write(manifest, JSON.generate(features: {vote_label: {source: "lib/local_label.rb"}}))
    ruby_entry = File.join(provider, "lib/vote_label.rb")
    original = File.read(ruby_entry)
    File.write(ruby_entry, 'require_relative "local_label"')
    verify.call(true)

    File.write(manifest, native)
    File.write(ruby_entry, original)
    verify.call(true)
    expect(Dir[File.join(@dir, "ruby2rust-locks/*.lock")].size).to eq(1)
    expect(invoke(*cli, "run", "raw_decimal.rb")).to eq("-42\n")
    expect(invoke(*cli, "emit", "votes.rb")).to include("itoa::Buffer::new()")

    path = File.join(@dir, "test/report_test.rb")
    File.write(path, File.read(path).sub('["pear: 2", "apple: 1"]', '["deliberate failure"]'))
    expect(invoke(*cli, "test", success: false)).to include("test/report_test.rb:7", "test result: FAILED")
  end
end
