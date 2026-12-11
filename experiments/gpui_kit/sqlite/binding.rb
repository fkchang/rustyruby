require_relative "compiler"

program_entry :desktop, dependencies: {
  "gpui-kit" => "=0.13.0",
  "sea-orm" => {version: "=2.0.4", default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]},
  "tokio" => {version: "=1.54.1", features: %w[macros rt]},
  "async-channel" => "=2.5.0"
} do |declarations, compiler|
  GpuiSpike::DatabaseForm.new(compiler).compile(declarations)
end
