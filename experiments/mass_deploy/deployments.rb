require "open3"

def selected_systems(runner, recording)
  output, status = Open3.capture2(runner, "systems", recording)
  abort "Could not read selected services" unless status.success?
  output.lines.map { |line| line.chomp }
end

def deploy(name, runner, recording)
  puts "Starting #{name}"
  output, status = Open3.capture2(runner, "run", recording, name)
  puts output unless output.empty?
  if status.success?
    puts "Finished #{name}"
  else
    puts "Failed #{name}"
  end
  status.success?
end
