require "ruby2rust/stream_weaver"
# The same screen and exit rule expressed as declarations.
tui 'Hello Ratatui' do
  view do |frame|
    text 'hello world'
  end

  on_key do |key|
    quit
  end
end.run!
