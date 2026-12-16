line = "  verify_install,   WRITE_docs,\ttry_examples  "
tasks = line.tr(",", " ").split()
tasks.each do |task|
  puts task.tr("_", " ").capitalize
end

labels = "open::urgent::".split("::", -1)
puts "Fields: #{labels.length}"
puts "Status: #{"Ready!!!".squeeze("!")}"
