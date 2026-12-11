def welcome_message(path)
  returns Result.of(String, IOError)

  text = File.read_result(path).value!
  Ok("Welcome: #{text.chomp}")
end

outcome = welcome_message(ARGV.fetch(0, "examples/results/greeting.txt"))

message = case outcome
in Ok(text)
  text
in Err(error)
  warn "Could not read greeting: #{error.message}"
  "Welcome!"
end

puts message
