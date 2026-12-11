require "prism"
require_relative "compiler"
require_relative "loco_view"

module RustyRuby
  module Loco
    class Unsupported < RustyRuby::Unsupported; end

    # A deliberately small Rails-to-Loco boundary. The generated app owns its
    # migration and entity; this adapter replaces only src/controllers/posts.rs.
    def self.controller(source_path)
      Source.new(source_path).controller
    end

    def self.project_files(root)
      Dir.glob(File.join(root, "{config,app}", "**", "*.rb")).sort
    end

    def self.project_controller(root)
      Source.new(File.join(root, "config/routes.rb")).project_controller(root)
    end

    class Source
      def initialize(path)
        @path = path
      end

      def controller
        @resources = []
        @models = []
        parse_file(@path).each do |node|
          if node.is_a?(Prism::CallNode) && !node.receiver && node.name == :resources
            @resources << node
          elsif node.is_a?(Prism::ClassNode)
            @models << node
          else
            diagnostic(node, "expected a posts resource or Post model")
          end
        end
        compile
      end

      def project_controller(root)
        root = File.expand_path(root)
        routes = File.join(root, "config/routes.rb")
        model = File.join(root, "app/models/post.rb")
        raise Unsupported, "#{routes}:1:1: missing required routes file" unless File.file?(routes)

        controller = File.join(root, "app/controllers/posts_controller.rb")
        view = File.join(root, "app/views/posts/show.rb")
        other_files = Loco.project_files(root) - [routes, model, controller, view]
        unless other_files.empty?
          raise Unsupported, "#{other_files.first}:1:1: unsupported Ruby file"
        end

        @path = routes
        @resources = []
        page_route = nil
        @page_view = nil
        parse_file(routes).each do |node|
          if node.is_a?(Prism::CallNode) && !node.receiver && node.name == :resources
            @resources << node
          elsif node.is_a?(Prism::CallNode) && !node.receiver && node.name == :get
            diagnostic(node, "expected get '/posts/:id', to: 'posts#show'") unless page_route?(node)
            diagnostic(node, "expected one posts page route") if page_route
            page_route = node
          else
            diagnostic(node, "expected resources :posts or get '/posts/:id', to: 'posts#show'")
          end
        end
        if page_route
          raise Unsupported, "#{controller}:1:1: missing PostsController#show" unless File.file?(controller)
          raise Unsupported, "#{view}:1:1: missing PostPage view" unless File.file?(view)
          @path = controller
          validate_page_controller(parse_file(controller))
          @page_view = LocoView.compile(view, "PostPage")
        end
        @models = []
        if File.file?(model)
          @path = model
          @models = parse_file(model).map do |node|
            diagnostic(node, "expected class Post < ApplicationRecord in app/models/post.rb") unless node.is_a?(Prism::ClassNode)
            node
          end
        end
        @path = routes
        compile(model_path: model)
      end

      private

      def parse_file(path)
        parsed = Prism.parse_file(path)
        diagnostic(parsed.errors.first, parsed.errors.first.message, path) unless parsed.errors.empty?
        parsed.value.statements&.body || []
      end

      def compile(model_path: @path)
        raise Unsupported, "#{@path}:1:1: expected resources :posts, only: [:create, :show]" if @resources.empty?
        diagnostic(@resources[1], "expected one posts resource") if @resources.length > 1
        actions = posts_actions(@resources.first)
        diagnostic(@resources.first, "expected resources :posts, only: [:create, :show] (or a subset)") unless actions
        @path = model_path
        diagnostic(@models.first, "expected at most one Post model") if @models.length > 1
        presence = @models.one? && post_model?(@models.first)
        emit(presence, actions)
      end

      def page_route?(node)
        values = node.arguments&.arguments || []
        return false unless !node.block && values.length == 2 && values[0].is_a?(Prism::StringNode) &&
          values[0].unescaped == "/posts/:id"
        hash = values[1]
        pair = hash.elements.first if hash.is_a?(Prism::KeywordHashNode) && hash.elements.one?
        pair.is_a?(Prism::AssocNode) && symbol?(pair.key, :to) &&
          pair.value.is_a?(Prism::StringNode) && pair.value.unescaped == "posts#show"
      end

      def validate_page_controller(statements)
        klass = statements.first
        diagnostic(klass, "expected class PostsController < ApplicationController") unless
          statements.one? && klass.is_a?(Prism::ClassNode) &&
          klass.constant_path.is_a?(Prism::ConstantReadNode) && klass.constant_path.name == :PostsController &&
          klass.superclass.is_a?(Prism::ConstantReadNode) && klass.superclass.name == :ApplicationController
        diagnostic(klass.body, "expected a show action") if klass.body && !klass.body.is_a?(Prism::StatementsNode)
        methods = klass.body&.body || []
        method = methods.first
        diagnostic(method || klass, "expected def show") unless methods.one? &&
          method.is_a?(Prism::DefNode) && method.name == :show && !method.receiver &&
          method.parameters.nil?
        diagnostic(method.body, "expected a lookup and render in show") if method.body && !method.body.is_a?(Prism::StatementsNode)
        statements = method.body&.body || []
        assignment = statements.first
        diagnostic(assignment || method, "expected post = Post.find(params[:id])") unless
          assignment.is_a?(Prism::LocalVariableWriteNode) && post_find?(assignment.value)
        rendering = statements[1]
        diagnostic(rendering || method, "expected render PostPage.new(post)") unless
          statements.length == 2 && render_post_page?(rendering, assignment.name)
      end

      def post_find?(node)
        return false unless call?(node, :find, receiver: :Post)
        id = node.arguments&.arguments&.first
        id.is_a?(Prism::CallNode) && id.name == :[] && !id.block &&
          id.receiver.is_a?(Prism::CallNode) && id.receiver.name == :params &&
          !id.receiver.receiver && !id.receiver.block && !id.receiver.arguments && id.arguments&.arguments&.one? &&
          symbol?(id.arguments.arguments.first, :id)
      end

      def render_post_page?(node, local)
        return false unless call?(node, :render, receiver: nil)
        page = node.arguments&.arguments&.first
        return false unless call?(page, :new, receiver: :PostPage)
        post = page.arguments&.arguments&.first
        post.is_a?(Prism::LocalVariableReadNode) && post.name == local
      end

      def call?(node, name, receiver:)
        return false unless node.is_a?(Prism::CallNode) && node.name == name && !node.block && !node.safe_navigation? &&
          node.arguments&.arguments&.length == 1
        if receiver.nil?
          !node.receiver
        else
          node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == receiver
        end
      end

      def posts_actions(node)
        values = node.arguments&.arguments || []
        return nil unless !node.block && values.length == 2 && symbol?(values[0], :posts)
        hash = values[1]
        return nil unless hash.is_a?(Prism::KeywordHashNode) && hash.elements.one?
        pair = hash.elements.first
        return nil unless pair.is_a?(Prism::AssocNode) && symbol?(pair.key, :only)
        array = pair.value
        return nil unless array.is_a?(Prism::ArrayNode) && (1..2).cover?(array.elements.length) &&
          array.elements.all? { |element| element.is_a?(Prism::SymbolNode) }
        actions = array.elements.map { |element| element.unescaped.to_sym }
        return nil unless actions.uniq.length == actions.length && (actions - %i[create show]).empty?
        actions
      end

      def post_model?(node)
        diagnostic(node, "expected class Post < ApplicationRecord") unless
          node.constant_path.is_a?(Prism::ConstantReadNode) && node.constant_path.name == :Post &&
          node.superclass.is_a?(Prism::ConstantReadNode) && node.superclass.name == :ApplicationRecord
        diagnostic(node.body, "expected a Post validation") if node.body && !node.body.is_a?(Prism::StatementsNode)
        members = node.body&.body || []
        return false if members.empty?
        diagnostic(members.first, "expected validates :title, presence: true") unless members.one?
        validation = members.first
        values = validation.is_a?(Prism::CallNode) && !validation.receiver && validation.name == :validates &&
          !validation.block && validation.arguments&.arguments
        diagnostic(validation, "expected validates :title, presence: true") unless values && values.length == 2 && symbol?(values[0], :title)
        hash = values[1]
        pair = hash.elements.first if hash.is_a?(Prism::KeywordHashNode) && hash.elements.one?
        diagnostic(hash, "expected presence: true") unless pair.is_a?(Prism::AssocNode) &&
          symbol?(pair.key, :presence) && pair.value.is_a?(Prism::TrueNode)
        true
      end

      def symbol?(node, value)
        node.is_a?(Prism::SymbolNode) && node.unescaped.to_sym == value
      end

      def diagnostic(node, message, path = @path)
        location = node&.location
        raise Unsupported, "#{path}:#{location&.start_line || 1}:#{location ? location.start_column + 1 : 1}: #{message}"
      end

      def emit(presence, actions)
        validation = if presence
          <<~RUST
                let title = params.title.as_deref().unwrap_or("");
                if title.trim().is_empty() {
                    let errors = Json(serde_json::json!({"errors": {"title": ["can't be blank"]}}));
                    return Ok((StatusCode::UNPROCESSABLE_ENTITY, errors).into_response());
                }

          RUST
        else
          ""
        end
        create = actions.include?(:create)
        show = actions.include?(:show)
        create_handler = <<~RUST
          async fn create(State(ctx): State<AppContext>, Json(params): Json<CreatePost>) -> Result<Response> {
          #{validation.rstrip.lines.map { |line| "    #{line}" }.join.rstrip}
              let item = ActiveModel {
                  title: Set(params.title),
                  ..Default::default()
              };
              let item = item.insert(&ctx.db).await?;
              Ok((StatusCode::CREATED, Json(PostDto::from(item))).into_response())
          }
        RUST
        show_handler = <<~RUST
          async fn get_one(Path(id): Path<i64>, State(ctx): State<AppContext>) -> Result<Response> {
              let Some(item) = Entity::find_by_id(id).one(&ctx.db).await? else {
                  let error = ApiError {
                      code: "not_found".into(),
                      message: "post not found".into(),
                      details: None,
                  };
                  return Ok((StatusCode::NOT_FOUND, Json(error)).into_response());
              };
              format::json(PostDto::from(item))
          }
        RUST
        page_handler = <<~RUST
          async fn show_page(Path(id): Path<i64>, State(ctx): State<AppContext>) -> Result<Response> {
              let Some(item) = Entity::find_by_id(id).one(&ctx.db).await? else {
                  return Ok((StatusCode::NOT_FOUND, Html("<h1>Post not found</h1>")).into_response());
              };
              Ok(Html(render_post_page(item.title.as_deref().unwrap_or_default())).into_response())
          }
        RUST
        routes = []
        routes << %(        .add("/api/posts", post(create))) if create
        routes << %(        .add("/api/posts/{id}", get(get_one))) if show
        imports = []
        imports << "use crate::dtos::common::ApiError;" if show
        imports << (create ? "use crate::dtos::posts::{CreatePost, PostDto};" : "use crate::dtos::posts::PostDto;")
        imports << "use crate::models::_entities::posts::ActiveModel;" if create
        imports << "use crate::models::_entities::posts::Entity;" if show || @page_view
        imports << "use axum::response::Html;" if @page_view
        imports << "use axum::http::StatusCode;"
        imports << "use loco_rs::prelude::*;"
        routes << %(        .add("/posts/{id}", get(show_page))) if @page_view
        route_fn = <<~RUST
          pub fn routes() -> Routes {
              Routes::new()
          #{routes.join("\n")}
          }
        RUST
        [imports.join("\n"), (create_handler if create), (show_handler if show), @page_view, (page_handler if @page_view), route_fn]
          .compact.map(&:strip).join("\n\n") + "\n"
      end
    end
  end
end
