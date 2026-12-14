require 'tmpdir'
require 'fileutils'
require_relative '../lib/rustyruby/generators'

def assert(condition, message)
  raise message unless condition
end

def rejects(message)
  begin
    yield
  rescue ArgumentError
    return
  end
  raise message
end

Dir.mktmpdir('rustyrb-generators-') do |root|
  Dir.chdir(root) do
    RustyRuby::Generators.call(%w[ruby-feature happy_integer])
    bundle = RustyRuby::ContributionBundle.new('rustyrb_features/happy_integer')
    assert(bundle.kind == 'ruby-feature', 'wrong manifest kind')
    rejects('overwrote existing bundle') { RustyRuby::Generators.call(%w[ruby-feature happy_integer]) }
    rejects('accepted traversal name') { RustyRuby::Generators.call(['ruby-feature', '../outside']) }
    rejects('exported unchecked bundle') { bundle.export('export') }
    bundle.receipt!('Scaffold structure test; no native verification claimed.')
    bundle.export('export')
    assert(File.file?('export/lib/rustyruby/features/happy_integer/binding.rb'), 'wrong export layout')
    assert(File.file?('export/PR.md'), 'missing PR draft')
    File.write(bundle.file('example.rb'), 'puts 99')
    rejects('accepted stale receipt') { bundle.export('stale') }
    FileUtils.rm(bundle.file('binding.rb'))
    File.symlink('/etc/hosts', File.join(bundle.root, 'binding.rb'))
    rejects('accepted external symlink') { RustyRuby::ContributionBundle.new(bundle.root) }
    RustyRuby::Generators.call(%w[gpui-kit-component local_input])
    assert(File.file?('components/local_input/component.rs'), 'missing standalone component')
    RustyRuby::Generators.call(%w[gpui-kit-component date_picker])
    assert(File.read('components/date_picker/component.rs').include?('DatePickerState'), 'did not copy packaged adapter')
    {'display' => 'feedback :local_display', 'decorator' => 'tooltip_component: :local_decorator',
      'dialog' => 'review_dialog: true, dialog: :local_dialog', 'menu' => "menu 'Samples'",
      'command_palette' => "command_palette shortcut: 'primary-k', component: :local_command_palette",
      'empty' => 'empty_state :no_records',
      'resizable' => 'resizable_panels :records, :editor, component: :local_resizable'}.each do |kind, declaration|
      name = "local_#{kind}"
      RustyRuby::Generators.call(['gpui-kit-component', name, '--kind', kind])
      component = RustyRuby::ContributionBundle.new("components/#{name}")
      assert(component.manifest['component_kind'] == kind, "wrong #{kind} manifest")
      assert(File.read(component.file('example.rb')).include?(declaration), "example does not exercise #{kind}")
      assert(File.read(component.file('test.rs')).include?('#[gpui_kit::test]'), "missing native #{kind} behavior test")
    end
    rejects('accepted unsupported component kind') { RustyRuby::Generators.call(%w[gpui-kit-component invalid --kind popup]) }
    FileUtils.mkdir_p('packages/rustyruby-gpui')
    File.write('rustyruby.gemspec', '')
    RustyRuby::Generators.call(%w[ruby-feature upstream_integer])
    RustyRuby::Generators.call(%w[gpui-kit-component upstream_input])
    assert(File.file?('lib/rustyruby/features/upstream_integer/binding.rb'), 'wrong repository feature destination')
    assert(File.file?('packages/rustyruby-gpui/lib/rustyruby/desktop/components/upstream_input/component.rs'), 'wrong repository component destination')
  end
end
puts 'Contribution generation, portable export, stale receipts and path guards passed.'
