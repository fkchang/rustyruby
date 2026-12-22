# streamweaver-doc: v1
use_theme :doc
use_layout :fluid

sidebar_toc sections: [
  { id: "timecard", label: "The time card" },
  { id: "wiring", label: "Data and rules" },
  { id: "edit", label: "Change the rule" },
  { id: "check", label: "Test the boundary" }
]

doc_header(
  title: "Where did the extra hour come from?",
  eyebrow: "RustyRuby  /  The Ruby Job  /  Field guide 02",
  pills: ["Crew Roster", "One SQLite file", "Three interfaces"]
)

doc_section_header "01", "Keep your eye on the 36", id: "timecard"
md "Grace worked **36 hours**. Livingston checks the terminal. Danny opens the Mac app. Linus refreshes the browser. They agree. Then payroll changes the overtime policy."
comparison(before_label: "Original policy", after_label: "Revised policy") do
  before { md "**36 hours worked** · 0 hours of overtime\n\nOvertime starts after 40 hours." }
  after { md "**36 hours worked** · 1 hour of overtime\n\nOvertime starts after 35 hours." }
end
callout(variant: :tip, title: "Same row, different answer") do
  md "Nobody edited Grace’s time card. All three apps read 36 from SQLite. They calculate the overtime themselves."
end

doc_section_header "02", "Two things the crew shares", id: "wiring"
md "The database holds the facts. The Ruby declaration holds the policy. CRuby runs the generator, which translates the computed rule into Rust for each app. The generated apps read the same stored hours when you point them at one database."
mermaid <<~FLOW
  flowchart LR
    R["resource.rb"] --> G["Generate and build"]
    G --> T["Ratcn · terminal"]
    G --> M["GPUI Kit · Mac"]
    G --> W["Topcoat · web"]
    D[("SQLite · 36 hours")] --> T
    D --> M
    D --> W
    style R fill:#ffe4e6,stroke:#be123c,color:#881337
    style D fill:#dbeafe,stroke:#2563eb,color:#1e3a8a
FLOW

doc_section_header "03", "Change one number", id: "edit"
md "With the full [Nobu collection](https://github.com/fkchang/rustyruby/blob/main/docs/nobu.md) installed, start in a fresh directory. The first command creates your editable resource declaration."
code_block(<<~SHELL, lang: "bash")
  rustyrb-resource new crew --example crew
  cd crew
  rustyrb-resource generate --out before
SHELL
md "Open **resource.rb**. Inside the computed field below, replace `hours - 40` with `hours - 35`. Leave the stored hours alone."
code_block(<<~RUBY, lang: "ruby")
  computed :overtime_hours, :integer, label: "Overtime hours" do |hours|
    extra = hours - 40
    extra.positive? ? extra : 0
  end
RUBY
md "Generate a second tree. The generator refuses to overwrite the first one."
code_block(<<~SHELL, lang: "bash")
  rustyrb-resource generate --out after
  diff -ru before after
SHELL
md "A diff exit status of 1 means it found differences. Look for the threshold in the terminal, desktop and web output. The database schema should be unchanged."

doc_section_header "04", "Try the two sides of the boundary", id: "check"
table headers: ["Grace’s hours", "Overtime after 40", "Overtime after 35"], rows: [
  ["35", "0", "0"], ["36", "0", "1"], ["40", "0", "5"], ["41", "1", "6"]
]
md "Follow [Share one database](https://github.com/fkchang/rustyruby/blob/main/resources/README.md#share-one-database) using **before** in place of **generated**. Seed once. Set Grace’s hours to 36, save, then reopen the apps from **after** with the same database. Skip initialization the second time."
callout(variant: :decision, title: "What would you review?") do
  md "At 35 hours, Grace has no overtime. At 36, she has one hour. Try department **Unassigned** at both values. The revised rule should require a department only in the second case. Check the shift report after saving a valid department."
end
md "Read the [full declaration](https://github.com/fkchang/rustyruby/blob/main/examples/crew_roster/resource.rb) to see how the warning, validation and report depend on the same calculation."
