def issue_pass(name, &format_name)
  format_name.call(name.strip)
end

def check_in(name, &badge)
  issue_pass(name, &badge)
end

prefix = "Operations"
pass = check_in(" Grace ") do |name|
  "#{prefix} / #{name.upcase}"
end
puts pass
