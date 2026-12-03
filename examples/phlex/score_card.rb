require "phlex"

class ScorePage < Phlex::HTML
  def score_card(title)
    article(class: "score-card") do
      h2 { plain title }
      yield
    end
  end

  def view_template
    message = "A & B qualified"
    score_card("Results") { strong { plain message } }
  end
end

puts ScorePage.new.call
