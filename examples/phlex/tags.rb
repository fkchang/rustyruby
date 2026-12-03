require "phlex"

class Heading < Phlex::HTML
  def view_template
    h2(class: "score") { "A & B" }
  end
end

puts Heading.new.call
