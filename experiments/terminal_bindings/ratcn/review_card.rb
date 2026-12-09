require_relative 'controls'

def review_card(id, title, approved)
  [
    checkbox("#{id}.approved", "#{title} approved", approved),
    button("#{id}.review", "Review #{title}")
  ]
end
