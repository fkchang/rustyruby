class Task < ApplicationRecord
  attribute :title, :string
  attribute :status, :string, default: "To do"
  validates :title, presence: true, max_length: 100
  searchable :title

  seed id: 11, title: "Sketch the task board", status: "Done"
  seed id: 23, title: "Review keyboard shortcuts", status: "In progress"
  seed id: 38, title: "Test live search", status: "In progress"
  seed id: 42, title: "Write the search guide"
  seed id: 57, title: "Review labels & contrast"
end

component :task_search do
  query = signal("")

  section(id: "tasks") do
    h2 { "Task board" }
    text_input "Search tasks", bind: query, debounce: 250
    task_results(query:)
  end
end

procedure :create_task, title: String do
  Task.create(title:)
end

procedure :complete_task, id: Integer do
  Task.find(id).update(status: "Done")
end

fragment :task_results, query: String do
  form_for :create_task do
    text_field :title, "New task"
    submit "Add task"
  end

  div(id: "results", "aria-live": "polite") do
    Task.search(query).each do |task|
      row key: task.id do
        strong { task.title }
        span { task.status }
        unless task.status == "Done"
          button("Complete") { complete_task(task.id) }
        end
      end
    end
  end
end

component :counter do
  count = signal(0)
  x = signal(0.0)

  card do
    card_header do
      card_title "Counter"
      card_description "Use the buttons or focus one and press Enter."
    end
    card_content do
      p(id: "count") { count }
      button("Increment") { count += 1 }
      button "Reset" do
        on_click { count = 0 }
      end
      button do
        span { "Inspect" }
        on_click { |event| x = event.client_x }
      end
      p(id: "position") do
        span { "Click position: " }
        span { x }
      end
    end
  end
end

component :faq do
  expanded = signal(false)
  pressed = signal(false)

  section do
    h2 { "Pointer events" }
    button("Where does this run?") { expanded.toggle! }
    p(hidden: !expanded) { "In your browser." }

    button "Press and hold" do
      on_pointer_down { pressed = true }
      on_pointer_up { pressed = false }
      on_pointer_cancel { pressed = false }
      on_pointer_leave { pressed = false }
    end
    span(hidden: !pressed) { "Pressed" }
  end
end

page "/" do
  main do
    h1 { "RustyRuby + Topcoat" }
    task_search
    counter(id: "counter")
    faq
  end
end
