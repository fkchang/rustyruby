class PostsController < ApplicationController
  def show
    post = Post.find(params[:id])
    render PostPage.new(post)
  end
end
