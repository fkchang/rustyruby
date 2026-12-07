require "phlex"

class PostPage < Phlex::HTML
  def initialize(post)
    @post = post
  end

  def view_template
    h1 { "Post" }
    p { @post.title }
  end
end
