# Checkout-only generator. Installed starters require neither SeaORM nor the GPUI checkout.
require "csv"
require_relative "../../rustyruby-seaorm/lib/rustyruby/seaorm/ruby_schema"

module RosterContract
  ROOT = File.expand_path("../../../examples/gpui_roster", __dir__)
  SOURCE = File.expand_path("../examples/roster.rb", __dir__)
  SCHEMA = RustyRuby::SeaORM::RubySchema.load(File.join(ROOT, "schema.rb"))
  SAMPLE = CSV.read(File.join(ROOT, "sample_crew.csv"), headers: true)
  module_function

  def model
    table = SCHEMA.tables.first
    columns = table.columns.map { |c| [c.name, c.type, !!c.primary_key] }
    unless SCHEMA.tables.one? && table.name == "crew_members" && table.model_name == "CrewMember" &&
        columns == [["id", "integer", true], ["name", "string", false],
                    ["role", "string", false], ["hours", "integer", false]] &&
        SAMPLE.headers == table.fields.map(&:name)
      raise "GPUI roster contract changed. Review the Topcoat adapter before regenerating."
    end
    lines = ["class #{table.model_name} < ApplicationRecord"]
    table.fields.each do |field|
      type = field.type == "integer" ? "nonnegative_integer" : field.type
      lines << "  attribute :#{field.name}, :#{type}"
    end
    strings = table.fields.select { |field| field.type == "string" }.map(&:name)
    strings.each { |key| lines << "  validates :#{key}, presence: true" }
    lines << "  searchable #{strings.map { |key| ":#{key}" }.join(', ')}" << ""
    SAMPLE.each_with_index do |row, i|
      name, role, hours = row.fields
      unless [name, role].all? { |s| s && !s.strip.empty? } && hours&.match?(/\A(0|[1-9][0-9]*)\z/) && hours.to_i < 2**63
        raise "Invalid roster seed row #{i + 1}"
      end
      lines << "  seed id: #{i + 1}, name: #{name.inspect}, role: #{role.inspect}, hours: #{hours}"
    end
    (lines << "end").join("\n") + "\n"
  end

  def generate
    rest = File.read(SOURCE).split(/^end\n/, 2).fetch(1)
    File.write(SOURCE, model + rest)
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV == ["--write"]
    RosterContract.generate
  elsif ARGV.empty?
    abort "Run ruby script/roster_contract.rb --write" unless File.read(RosterContract::SOURCE).start_with?(RosterContract.model)
    puts "GPUI schema and CSV match the portable Topcoat model"
  else
    abort "Usage: ruby script/roster_contract.rb [--write]"
  end
end
