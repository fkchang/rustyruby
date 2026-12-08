require "ruby2rust/stream_weaver"
require_relative "update"
require_relative "view"

count = 0
tui "Counter App" do
  view do |frame|
    box title: "Counter App", border: :rounded, title_align: :center do
      text counter_message(count), align: :center, style: { fg: :yellow }
    end
  end
  on_key do |key|
    count = update_counter(count, key)
    if quit_key?(key)
      quit
    end
  end
end.run!(tick_ms: 250)
