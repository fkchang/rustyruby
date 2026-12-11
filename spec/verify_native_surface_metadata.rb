require "tmpdir"
require_relative "../lib/rustyruby/conversions"
require_relative "../lib/rustyruby/commands"

Dir.mktmpdir("rustyruby-surface-metadata-") do |directory|
  registry = RustyRuby::Conversions.new
  local = registry.native_surface("local_crate::Widget", version: {path: File.realpath(directory)}) do
    operation(:ready, on: :class, args: [], returns: :bool) { |_receiver, _args| "true" }
  end
  raise "path requirement lost" unless local.requirement == {path: File.realpath(directory)}

  aliased = registry.native_surface("sea_orm::Store", version: "=2.0.4", package: "sea-orm",
    default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]) do
    dependency "tokio", version: "=1.54.1", features: %w[macros rt]
  end
  expected = {version: "=2.0.4", package: "sea-orm", default_features: false,
    features: %w[sqlx-sqlite runtime-tokio macros]}
  raise "package metadata lost" unless aliased.requirement == expected

  compiled = Struct.new(:source, :dependencies).new("fn main() {}",
    {"local_crate" => local.requirement, "sea_orm" => aliased.requirement,
      "tokio" => aliased.dependencies.fetch("tokio")})
  RustyRuby::Commands.write_cargo_project(compiled, File.join(directory, "cargo"))
  manifest = File.read(File.join(directory, "cargo/Cargo.toml"))
  raise "path Cargo dependency lost" unless manifest.include?(%Q{"local_crate" = { path = "#{File.realpath(directory)}" }})
  raise "alias Cargo dependency lost" unless manifest.include?('"sea_orm" = { version = "=2.0.4", package = "sea-orm", features = ["sqlx-sqlite","runtime-tokio","macros"], default-features = false }')
end

puts "Native surface Cargo package/features and pre-resolved path requirements passed."
