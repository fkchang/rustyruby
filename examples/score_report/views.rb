require "phlex"
require_relative "rules"

class ScoreRow < Phlex::HTML
  attr_reader :row

  def initialize(row)
    @row = row
  end

  def label(value)
    strong { plain classify(value) }
  end

  def view_template
    li do
      plain row.name
      plain ": "
      plain row.value
      plain " ("
      label(row.value)
      plain ")"
    end
  end
end

class ScoreReport < Phlex::HTML
  attr_reader :rows

  def initialize(rows)
    @rows = rows
  end

  def view_template
    h1 { plain "Qualifying scores" }
    ul do
      rows.each do |row|
        render ScoreRow.new(row)
      end
    end
  end
end
