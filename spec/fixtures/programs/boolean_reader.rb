require "json"

class BooleanFlag
  attr_reader :enabled

  def initialize(enabled)
    @enabled = enabled
  end
end

def label(flag)
  if flag.enabled
    "enabled"
  else
    "disabled"
  end
end

def ternary_label(flag)
  flag.enabled ? "yes" : "no"
end

def loop_label(flag)
  while flag.enabled
    return "entered"
  end
  "skipped"
end

puts label(BooleanFlag.new(true))
puts label(BooleanFlag.new(false))
puts ternary_label(BooleanFlag.new(true))
puts ternary_label(BooleanFlag.new(false))
puts loop_label(BooleanFlag.new(true))
puts loop_label(BooleanFlag.new(false))
