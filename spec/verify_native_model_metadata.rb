require "tmpdir"
require_relative "../lib/rustyruby/program"
require_relative "../lib/rustyruby/application"

Dir.mktmpdir("rustyruby-model-metadata-") do |directory|
  path = File.join(directory, "app.rb")
  compile = ->(registry, source) {
    File.write(path, source)
    RustyRuby::Application.new(path, conversions: registry).compile
  }
  reject = ->(registry, source, message) {
    begin
      compile.call(registry, source)
      raise "accepted #{message}"
    rescue RustyRuby::Unsupported => error
      raise error unless error.message.include?(message)
    end
  }
  registry = RustyRuby::Conversions.new
  owner = Object.new
  %w[Alpha Beta].each do |name|
    registry.native_surface("demo::#{name}", version: "1") do
      application_model(name, owner: owner) { |body| "// shared lifecycle\n#{body}" }
      operation(:ready, on: :class, args: [], returns: :bool) { |_receiver, _args| "true" }
    end
  end
  source = "rust_import \"demo::Alpha\", as: :Alpha\nrust_import \"demo::Beta\", as: :Beta\nAlpha.ready\nBeta.ready\n"
  result = compile.call(registry, source)
  raise "shared lifecycle repeated" unless result.source.scan("// shared lifecycle").length == 1
  registry.native_types.fetch("demo::Beta").application_model(:Beta) { |body| body }
  reject.call(registry, source, "conflicting application runtime owners")

  registry = RustyRuby::Conversions.new
  registry.native_surface("demo::First", version: "1") do
    operation(:ready, on: :class, args: [], returns: :bool) { |_receiver, _args| "true" }
  end
  registry.native_surface("demo::Second", version: "2") do
    application_model(:Second) { |body| body }
    operation(:ready, on: :class, args: [], returns: :bool) { |_receiver, _args| "true" }
  end
  reject.call(registry, "rust_import \"demo::First\", as: :First\nrust_import \"demo::Second\", as: :Second\n", "conflicting versions for crate demo")

  registry = RustyRuby::Conversions.new
  registry.native_surface("demo::Scope", version: "1") do
    operation :within, on: :class, args: [], yields: :context, returns: :unit, block_arity: 0 do |_receiver, _args, _param, body|
      "{ #{body} }"
    end
    operation(:touch, on: :class, args: [], returns: :unit) { |_receiver, _args| "()" }
  end
  result = compile.call(registry, "rust_import \"demo::Scope\", as: :Scope\nScope.within do\n  Scope.touch\nend\n")
  raise "zero parameter block lost body" unless result.source.include?("()")
end
puts "Native model lifecycle, dependency, and zero-parameter scope checks passed"
