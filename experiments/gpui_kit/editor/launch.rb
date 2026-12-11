require_relative 'tools'
directory = ARGV.shift or abort 'usage: ruby editor/launch.rb APP_DIRECTORY [DATABASE]'
EditorDSL.launch(directory, database: ARGV.shift)
