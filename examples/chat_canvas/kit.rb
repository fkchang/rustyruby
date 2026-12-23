# Package an isolated, tested gem cache. Refuse unrelated gems or local config.
require 'rubygems/package'
require 'digest'
require 'tmpdir'
require 'fileutils'

cache = File.realpath(ARGV.fetch(0))
root = File.expand_path('.build', __dir__)
files = Dir[File.join(cache, '*.gem')]
specs = files.to_h { |f| [Gem::Package.new(f).spec.name, f] }
abort 'Expected one version per gem' unless specs.size == files.size
needed = ['rustycanvas']
needed.each do |name|
  spec = Gem::Package.new(specs.fetch(name)).spec
  spec.runtime_dependencies.each do |dependency|
    next if needed.include?(dependency.name)
    if specs.key?(dependency.name)
      needed << dependency.name
    elsif !Gem::Specification.find_all_by_name(dependency.name,dependency.requirement).any?(&:default_gem?)
      abort "Missing #{dependency}"
    end
  end
end
abort "Unexpected gems: #{specs.keys - needed}" unless (specs.keys - needed).empty?
%w[slim_graph_r stream_weaver rustycanvas].each do |name|
  file = specs.fetch(name)
  abort "Install the latest #{name} preview first" unless FileUtils.compare_file(file,File.join(root,'preview',File.basename(file)))
end
Dir.mktmpdir do |stage|
  dest = File.join(stage, 'RustyCanvas-preview')
  Dir.mkdir(dest)
  FileUtils.cp(files + [File.join(__dir__,'INSTALL.md')], dest)
  Dir.chdir(dest) do
    File.write('SHA256SUMS', Dir['*.gem', 'INSTALL.md'].sort.map { |f| "#{Digest::SHA256.file(f).hexdigest}  #{f}\n" }.join)
  end
  Dir.chdir(stage) do
    system('zip','-qrX','RustyCanvas-preview.zip','RustyCanvas-preview',exception:true)
    FileUtils.mv('RustyCanvas-preview.zip',root)
  end
end
