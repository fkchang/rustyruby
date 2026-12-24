# @rbs (Integer, String) -> Integer
# @rustyruby borrow: key
def update_counter(value, key)
  if (key == "right" || key == "j") && value < 255
    value + 1
  elsif (key == "left" || key == "k") && value > 0
    value - 1
  else
    value
  end
end

# @rbs (String) -> bool
# @rustyruby borrow: key
def quit_key?(key)
  key == "q" || key == "esc" || key == "ctrl-c"
end
