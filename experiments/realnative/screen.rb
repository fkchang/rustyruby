tab :counter, title: "Counter"
tab :tasks, title: "Tasks"

screen :counter, logic: :Counter do
  title "RustyRuby Counter"
  label :label, style: :headline
  button "Increment", event: :Increment
  button "Reset", event: :Reset, enabled: :can_reset
end
