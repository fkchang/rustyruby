require_relative "../experiments/loco/verify_loco_dev"

if $PROGRAM_NAME == __FILE__
  in_process = ARGV.delete("--in-process")
  scaffold = File.expand_path(ARGV.fetch(0, File.join(LocoDevChecks::ROOT, "target/loco/posts_reference")))
  begin
    LocoDevChecks.verify(scaffold, in_process: !!in_process)
  rescue Errno::EPERM, Errno::EACCES => e
    raise if in_process
    warn "SKIP: local TCP sockets are restricted (#{e.class}: #{e.message}). Run `ruby spec/verify_loco_dev.rb --in-process #{scaffold}` here, or omit --in-process on a host permitting loopback binding."
  end
end
