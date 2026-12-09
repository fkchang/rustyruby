require_relative "../experiments/loco/verify_loco"

if $PROGRAM_NAME == __FILE__
  if ARGV == ["--ruby-only"]
    LocoChecks.syntax_checks
  else
    scaffold = ARGV.fetch(0) { abort "usage: ruby spec/verify_loco.rb PATH_TO_GENERATED_SQLITE_SCAFFOLD [or --ruby-only]" }
    LocoChecks.verify(File.expand_path(scaffold))
  end
end
