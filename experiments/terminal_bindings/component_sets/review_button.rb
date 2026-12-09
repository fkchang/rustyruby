require_relative 'controls'

# Public event names are local to the component instance.
def review_button(title)
  [button('review_requested', "Review #{title}")]
end
