# Result carries either a usable vault code or an explanation of failure.
def vault_code(entry)
  returns Result.of(Integer, String)

  if entry > 0
    Ok(entry * 10)
  else
    Err("entry must be positive")
  end
end

[4, 0].each do |entry|
  case vault_code(entry)
  in Ok(code)
    puts "Code: #{code}"
  in Err(reason)
    puts "Rejected: #{reason}"
  end
end
