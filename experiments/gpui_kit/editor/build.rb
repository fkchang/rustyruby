require_relative 'tools'
directory = ARGV.shift or abort 'usage: ruby editor/build.rb APP_DIRECTORY [--tests]'
EditorDSL.build(directory, tests: ARGV.delete('--tests'))
