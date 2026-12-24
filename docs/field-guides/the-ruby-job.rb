# streamweaver-doc: v1
use_theme :doc
use_layout :fluid

sidebar_toc sections: [
  { id: "card", label: "The card" },
  { id: "binary", label: "Build it" },
  { id: "driver", label: "The driver" },
  { id: "decision", label: "The decision" }
]

doc_header(
  title: "The Ruby Job",
  eyebrow: "RustyRuby  /  Field guide 01",
  pills: ["Ruby 3.4+", "Terminal", "macOS and Linux"]
)

doc_section_header "01", "What fits on an index card?", id: "card"
md "Danny wants a plan. Rusty gives him [three lines of Ruby](https://github.com/fkchang/rustyruby/blob/main/examples/programs/ruby_job.rb). What would you expect this program to print?"
code_block(<<~'RUBY', lang: "ruby")
  gems = ["Ruby", "Diamond"]
  prize = gems.find { |gem| gem == "Ruby" }
  puts prize
RUBY
callout(variant: :tip, title: "Try the negative case too") do
  md "Change only the comparison to look for a sapphire. Ruby’s find returns nil when nothing matches. What will puts do with that?"
end

doc_section_header "02", "Run the same file two ways", id: "binary"
md "Use a fresh checkout with Ruby 3.4 or later, Git and a C compiler and linker. Setup checks Rust and Cargo and offers to install missing tools. The first build can take a few minutes."
code_block(<<~SHELL, lang: "bash")
  git clone https://github.com/fkchang/rustyruby.git
  cd rustyruby
  bin/rustyrb setup --no-repl
  ruby examples/programs/ruby_job.rb
  bin/rustyrb build --release examples/programs/ruby_job.rb
  ./ruby_job
SHELL
comparison(before_label: "CRuby", after_label: "RustyRuby") do
  before { md "Ruby reads the source and prints **Ruby**." }
  after { md "The executable prints **Ruby**. You can run it on a compatible machine without installing Ruby." }
end
md "For the negative case, copy the script to a new file, change the comparison and use **run** for a temporary build. A blank line is the expected result. Keep the original file for the next exercise."

doc_section_header "03", "The car is waiting. Who’s driving?", id: "driver"
md "Open the terminal browser from the checkout. Choose **Look up the crew** under **Ruby idioms**. You’ll edit a working copy."
code_block("bin/rustyrb examples\n", lang: "bash")
code_block(<<~'RUBY', lang: "ruby")
  crew = {driver: {name: " Rusty "}, scout: {name: "Linus"}}
  driver = crew.dig(:driver, :name)&.strip&.upcase
  puts driver || "Unassigned"
RUBY
md "This shortened example prints RUSTY. The browser example also labels the output and looks up the missing lookout. Press **g** for generated Rust and **Tab** to edit the Ruby. Move to the driver assignment to find the matching Rust statement. Remove the uppercasing call, press **Esc**, then **G** to refresh. Which operation went away?"
callout(variant: :warning, title: "The detail worth catching") do
  md "Replace the driver’s name with three spaces. Run it again. A missing name and an empty string give different answers, even though neither gets you a driver."
end

doc_section_header "04", "Decide what counts as a name", id: "decision"
md "Suppose the rule is that a missing or blank name means the seat is open. Keep the crew hash and replace the last two lines."
code_block(<<~'RUBY', lang: "ruby")
  driver = crew.dig(:driver, :name).to_s.strip.upcase
  puts driver.empty? ? "Unassigned" : driver
RUBY
table headers: ["Input", "First version", "Revised rule"], rows: [
  ["Rusty with spaces", "RUSTY", "RUSTY"],
  ["Three spaces", "Blank line", "Unassigned"],
  ["Missing driver", "Unassigned", "Unassigned"]
]
callout(variant: :success, title: "The review question") do
  md "The compiler can check the types in both versions. Your team decides which output is correct. Run all three inputs under CRuby and RustyRuby before handing over the keys."
end
md "Next, see [one rule drive three apps](https://github.com/fkchang/rustyruby/blob/main/docs/field-guides/one-rule.org), or explore the [supported Ruby subset](https://github.com/fkchang/rustyruby/blob/main/docs/differences-from-ruby.md)."
