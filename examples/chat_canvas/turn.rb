require 'json'

def read_turn
  complete = false
  valid = true
  messages = []
  STDIN.each_line.with_index(1) do |line, number|
    event = JSON.parse(line)
    kind = event.fetch("type").to_s
    if kind == "thread.started" || kind == "turn.started"
      puts kind
    elsif kind == "item.completed" || kind == "item.started"
      item = event.fetch("item")
      name = item.fetch("type").to_s
      if name == "agent_message" && kind == "item.completed"
        messages << item.fetch("text").to_s
      elsif name != "reasoning" && name != "agent_message"
        valid = false
      end
    elsif kind == "turn.completed"
      complete = true
    elsif kind == "turn.failed" || kind == "error"
      valid = false
    end
  end
  if !complete || messages.length != 1
    valid = false
  end
  if valid
    puts messages.fetch(0)
  end
  0
end

read_turn
