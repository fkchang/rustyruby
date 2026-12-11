require_relative "compiler"

program_entry :desktop, dependencies: { "gpui-kit" => "=0.13.0" } do |declarations, compiler|
  GpuiSpike::Compiler.new(compiler).compile(declarations)
end
