require "phlex"

class ScoreBoard < Phlex::HTML
  attr_reader :message

  def initialize(message)
    @message = message
  end

  def panel(title)
    section(class: "panel") do
      h2 { title }
      yield
    end
  end

  def score_card(title)
    panel(title) do
      article(class: "score-card") { yield }
    end
  end

  def view_template
    score_card("Results") { strong { plain message } }
  end
end

puts ScoreBoard.new(ARGV.fetch(0, "A & B qualified")).call
