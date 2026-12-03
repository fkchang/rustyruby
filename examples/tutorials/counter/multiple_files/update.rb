def update_counter(value, key)
  if (key == "right" || key == "j") && value < 255
    value + 1
  elsif (key == "left" || key == "k") && value > 0
    value - 1
  else
    value
  end
end

def quit_key?(key)
  key == "q" || key == "esc" || key == "ctrl-c"
end
