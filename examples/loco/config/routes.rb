resources :posts, only: [:create, :show]
get '/posts/:id', to: 'posts#show'
