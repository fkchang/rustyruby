# streamweaver-doc: v1
use_theme :doc
use_layout :fluid

sidebar_toc sections: [
  { id: "timecard", label: "The time card" },
  { id: "replay", label: "Replay Friday" },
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

doc_section_header "02", "The hour that changed the pay slip", id: "replay"
md "Grace starts Friday with 32 hours. At noon she reaches 35. At 1 pm she reaches 36. **Only the new policy counts that last hour as overtime.** Follow the table below or press Play in the viewer to watch the same shift under both policies."
replay title: "Friday at the vault", subtitle: "Grace · Operations", autoplay: false,
       footnote: "Illustrated shift · The same 36 hours under both rules", height: "27rem",
       ms_per_minute: 40, max_visible: 3 do
  counter :hours, "Hours worked"
  counter :old, "OT after 40 h"
  counter :new, "OT after 35 h"
  lane :time, "Time card", sub: "Grace · weekly total", color: :cyan
  lane :original, "Original policy", sub: "Overtime after 40 h", color: :yellow
  lane :revised, "Revised policy", sub: "Overtime after 35 h", color: :magenta
  window "Fri 09:00".."Fri 13:30"
  event "Fri 09:00", :time, "32 h carried in", hours: 32
  event "Fri 09:00", :original, "8 h to threshold"
  event "Fri 09:00", :revised, "3 h to threshold"
  event "Fri 10:00", :time, "33 h", hours: 1
  event "Fri 11:00", :time, "34 h", hours: 1
  event "Fri 12:00", :time, "35 h", hours: 1
  event "Fri 12:00", :original, "5 h to go"
  event "Fri 12:00", :revised, "Threshold reached"
  event "Fri 13:00", :time, "36 h", hours: 1
  event "Fri 13:00", :original, "0 h overtime"
  milestone "Fri 13:00", :revised, "1 h overtime", new: 1
end

doc_section_header "03", "Two things the crew shares", id: "wiring"
md "Follow the **solid lines** from the Ruby rule through the build. Each app gets the same calculation. The **dashed lines** show where each app gets the same 36 hours at runtime."
mermaid <<~FLOW, zoom: true
  flowchart LR
    R["resource.rb · After 35 h"] --> G["Generate and build"]
    G --> T["Ratcn · terminal"]
    G --> M["GPUI Kit · Mac"]
    G --> W["Topcoat · web"]
    D[("SQLite · 36 hours")] -.-> T
    D -.-> M
    D -.-> W
    style R fill:#ffe4e6,stroke:#be123c,color:#881337
    style D fill:#dbeafe,stroke:#2563eb,color:#1e3a8a
FLOW

doc_section_header "04", "Change one number", id: "edit"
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

doc_section_header "05", "Try the two sides of the boundary", id: "check"
table headers: ["Grace’s hours", "Overtime after 40", "Overtime after 35"], rows: [
  ["35", "0", "0"], ["36", "0", "1"], ["40", "0", "5"], ["41", "1", "6"]
]
md "Follow [Share one database](https://github.com/fkchang/rustyruby/blob/main/resources/README.md#share-one-database) using **before** in place of **generated**. Seed once. Set Grace’s hours to 36, save, then reopen the apps from **after** with the same database. Skip initialization the second time."
callout(variant: :decision, title: "What would you review?") do
  md "At 35 hours, Grace has no overtime. At 36, she has one hour. Try department **Unassigned** at both values. The revised rule should require a department only in the second case. Check the shift report after saving a valid department."
end
md "Read the [full declaration](https://github.com/fkchang/rustyruby/blob/main/examples/crew_roster/resource.rb) to see how the warning, validation and report depend on the same calculation."
