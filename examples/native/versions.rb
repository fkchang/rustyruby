rust_import "semver::Version", as: :Version

ARGV.each do |text|
  version = Version.try_parse(text)
  if version
    puts version.major
  else
    warn "invalid version: #{text}"
  end
end
