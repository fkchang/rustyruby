Control = Data.define(:kind, :id, :label, :checked)

def checkbox(id, label, checked)
  Control.new('checkbox', id, label, checked)
end

def button(id, label)
  Control.new('button', id, label, false)
end
