require_relative "display"

def render_index
  directory = "-"
  minimum = 0
  STDIN.each_line.with_index(1) do |line, number|
    parts = line.chomp.split("\t", -1)
    if number == 1
      directory = parts.fetch(0)
      minimum = parts.fetch(1).to_i
    else
      file = parts.fetch(1)
      if directory == "-" || file.start_with?(directory + "/")
        callers = "".split(",")
        parts.fetch(3).split(",").each do |caller|
          if caller != "" && caller != "<entry>" && !callers.include?(caller)
            callers << caller
          end
        end
        fan_in = callers.length
        if fan_in >= minimum
          puts display_row(parts) + " " + fan_in.to_s
        end
      end
    end
  end
  0
end
render_index
