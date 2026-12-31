# One row per method from rustyrb map --json. TSV fields:
# ID, file, line, comma-separated callers (possibly empty).
def source_location(fields)
  fields.fetch(1) + ":" + fields.fetch(2)
end

def display_row(fields)
  fields.fetch(0) + " " + source_location(fields)
end
