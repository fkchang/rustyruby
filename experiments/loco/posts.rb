resources :posts, only: [:create, :show]

class Post < ApplicationRecord
  validates :title, presence: true
end
