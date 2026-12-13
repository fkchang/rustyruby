# Step 4: a valid entry returns a code; an invalid one carries a reason.
def vault_code(entry)
  returns Result.of(Integer, String)

  if entry > 0
    Ok(entry * 10)
  else
    Err("entry must be positive")
  end
end

case vault_code(0)
in Ok(code)
  puts "Vault code: #{code}"
in Err(reason)
  puts "Rejected: #{reason}"
end
