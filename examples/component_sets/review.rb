require_relative 'review_button'

reviews = 0
panel do
  review_button 'Release', id: :release do
    on(:review_requested) { reviews = reviews + 1 }
  end
  text "Reviews: #{reviews}"
end.run!
