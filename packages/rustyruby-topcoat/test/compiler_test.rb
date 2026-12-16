require "minitest/autorun"
require_relative "../lib/rustyruby/topcoat"

class TopcoatCompilerTest < Minitest::Test
  def compile(view)
    RustyRuby::Topcoat.compile(<<~RUBY)
      component :demo do
        count = signal(0)
        #{view}
      end
      page("/") { demo }
    RUBY
  end

  def test_default_click_matches_explicit_event
    assert_equal compile('button("Add") { count += 1 }'),
                 compile('button("Add") { on_click { count += 1 } }')
  end

  def test_explicit_events_keep_their_own_targets
    rust = compile(<<~RUBY)
      div do
        on_mouse_down { count = 1 }
        button do
          span { "Stop" }
          on_pointer_up { count = 0 }
        end
      end
    RUBY
    assert_includes rust, '<div @mousedown='
    assert_includes rust, 'button(attrs: attributes! { @pointerup='
    assert_includes rust, '<span>"Stop"</span>'
    refute_includes rust, '@click='
  end

  def test_handlers_forward_through_custom_components
    rust = RustyRuby::Topcoat.compile(<<~RUBY)
      component(:label) { span { "Check" } }
      component :panel do
        active = signal(false)
        label { on_pointer_enter { active = true } }
      end
      page("/") { panel }
    RUBY
    assert_includes rust, 'label(forwarded: attributes! { @pointerenter='
    assert_includes rust, '<span (forwarded)>'
  end

  def test_invalid_handlers_are_diagnosed
    [
      'button("Bad") { on_click { count = 1 }; count = 2 }',
      'button("Bad") { on_click { count = 1 }; on_click { count = 2 } }',
      'button("Bad") { on_clik { count = 1 } }',
      'button("Bad") { other = 3 }',
      'button("Bad") { system("do not execute") }'
    ].each do |view|
      error = assert_raises(ArgumentError) { compile(view) }
      assert_match(/line 3:/, error.message)
    end
  end
end

class TopcoatSearchTest < Minitest::Test
  def setup
    @source = File.read(File.join(__dir__, "../examples/app.rb"))
  end

  def compile(source)
    RustyRuby::Topcoat.compile(source)
  end

  def test_search_is_a_typed_shard_with_keyed_rows
    rust = compile(@source)
    assert_includes rust, 'data-debounce="250"'
    assert_includes rust, 'task_results(query: $(query.get()))'
    assert_includes rust, "#[shard]\nasync fn task_results(cx: &Cx, query: String)"
    assert_includes rust, '#[key(task.id)]'
    assert_equal 1, rust.scan("Task::all").size
    assert_operator rust.index("Task::all"), :>, rust.index("#[shard]")
  end

  def test_immediate_binding_and_explicit_argument
    rust = compile(@source.sub(", debounce: 250", "").sub("task_results(query:)", "task_results(query: query)"))
    assert_includes rust, '@input=$(|_input: Event| query.set(_input.target.value))'
    refute_includes rust, "data-debounce"
  end

  def test_fragment_can_render_its_argument_without_a_store
    rust = compile('fragment(:echo, term: String) { p { term } }; page("/") { h1 { "Demo" } }')
    assert_includes rust, "<p>(&term)</p>"
    refute_includes rust, "Task::all"
  end

  def test_invalid_bindings_and_server_calls_fail_at_the_ruby_line
    {
      'signal("")' => 'signal(1)',
      'debounce: 250' => 'debounce: -1',
      'bind: query' => 'bind: unknown',
      'query: String' => 'query: Integer',
      'task_results(query:)' => 'task_results(value: query)',
      'Task.search(query)' => 'Task.search(other)',
      'key: task.id' => 'key: task.title',
      'task.status' => 'task.private_notes',
      '    task_results(query:)' => '    Task.search(query).each { |task| row(key: task.id) }'
    }.each do |from, to|
      error = assert_raises(ArgumentError, to) { compile(@source.sub(from, to)) }
      assert_match(/line \d+:/, error.message)
    end
  end
end

class TopcoatProcedureTest < Minitest::Test
  def setup
    @source = File.read(File.join(__dir__, "../examples/app.rb"))
  end

  def test_procedures_use_server_validation_and_stable_row_ids
    rust = RustyRuby::Topcoat.compile(@source.sub("max_length: 100", "max_length: 48"))
    assert_equal 2, rust.scan("#[procedure]").length
    assert_includes rust, '#[derive(Debug, toasty::Model)]'
    assert_includes rust, 'submitted.chars().count() > 48'
    assert_includes rust, 'store_create_task(&mut db(cx), title).await?'
    assert_includes rust, 'Task::fields().search_title().like_with_escape(search_pattern(&query)'
    assert_includes rust, 'store_complete_task(&mut db(cx), id).await?'
    assert_includes rust, 'event.prevent_default()'
    assert_includes rust, 'create_task(submitted.clone()).await'
    assert_includes rust, 'let _task_id = task.id;'
    assert_includes rust, 'complete_task(_task_id).await'
    assert_includes rust, 'revision.increment()'
  end

  def test_unsupported_procedure_signatures_and_bindings_are_rejected
    [
      ["title: String", "title: Integer"],
      ["presence: true", "presence: false"],
      ["max_length: 100", "max_length: 0"],
      ["validates :title", "validates :id"],
      ["Task.create(title:)", "Task.create(title: other)"],
      ["Task.create(title:)", "Task.create(title:, status: title)"],
      ["attribute :title, :string", "attribute :title, :integer"],
      ["Task < ApplicationRecord", "Task < OtherRecord"],
      ["Task.find(id)", "Task.find(42)"],
      ['update(status: "Done")', 'update(status: false)'],
      ['Task.find(id).update(status: "Done")', "Task.delete(id)"],
      ["form_for :create_task", "form_for :complete_task"],
      ["text_field :title", "text_field :status"],
      ["complete_task(task.id)", "complete_task(task.title)"],
      ["complete_task(task.id)", "create_task(task.id)"],
      ["count += 1", "complete_task(23)"]
    ].each do |from, to|
      error = assert_raises(ArgumentError, to) { RustyRuby::Topcoat.compile(@source.sub(from, to)) }
      assert_match(/line \d+:/, error.message)
    end
  end
end

class TopcoatModelsTest < Minitest::Test
  def setup
    @source = File.read(File.join(__dir__, "../examples/library.rb"))
  end

  def compile(source)
    RustyRuby::Topcoat.compile(source)
  end

  def test_associations_and_composed_queries
    rust = compile(@source)
    assert_includes rust, "#[belongs_to] author: toasty::Deferred<Author>"
    assert_includes rust, "#[has_many] books: toasty::Deferred<Vec<Book>>"
    assert_includes rust, "_filtered, |rows| rows.include(Book::fields().author())"
    assert_includes rust, ".order_by(_order).order_by(Book::fields().id().asc())"
    assert_includes rust, "_requested.get(), 2"
    assert_includes rust, "cx.keyed(query.as_str())"
    assert_includes rust, "book.author.get().name"
    assert_includes rust, "author.books.get()"
    assert_includes rust, "store_finish_book"
    refute_includes rust, "Task::"
  end

  def test_bulk_toggle_is_page_scoped_and_model_independent
    source = <<~RUBY
      class Note < ApplicationRecord
        attribute :name, :string
        attribute :pinned, :boolean, default: false
      end
      fragment :notes, query: String do
        Note.order(:name).bulk_toggle(:pinned, label: :name, on: "Pin", off: "Unpin").paginate(per_page: 8).each do |note|
          row(key: note.id) { strong { note.name } }
        end
      end
      page("/") { h1 { "Notes" } }
    RUBY
    rust = compile(source)
    assert_includes rust, "store_bulk_notes"
    assert_includes rust, "toasty::update!(row { pinned: _value })"
    assert_includes rust, "let _rows = Note::all().order_by(Note::fields().name().asc())"
    assert_includes rust, 'aria-label=(format!("Select {}", note.name))'
    assert_includes rust, "Confirm selection"
    refute_includes rust, "Book::"
    [
      ["bulk_toggle(:pinned", "bulk_toggle(:name"],
      ["label: :name", "label: :missing"],
      ["label: :name", "label: :pinned"],
      ['off: "Unpin"', "off: query"],
      ["per_page: 8", "per_page: 65"],
      [".paginate(per_page: 8)", ""]
    ].each do |from, to|
      error = assert_raises(ArgumentError) { compile(source.sub(from, to)) }
      assert_match(/line 6:/, error.message)
    end
  end

  def test_filter_choices_compile_to_typed_queries_before_paging
    rust = compile(@source)
    assert_includes rust, 'let _filter = signal(cx, || "unread".to_owned())'
    assert_includes rust, '"read" => _base.filter(Book::fields().read().eq(true))'
    assert_includes rust, '"all" => _base,'
    assert_includes rust, '_ => _base.filter(Book::fields().read().eq(false))'
    assert_equal 2, rust.scan("_requested.set(1usize)").size
    tasks = File.read(File.join(__dir__, "../examples/app.rb"))
    query = 'Task.search(query).where(status: "Done").filterable(title: "ignored")'
    assert_raises(ArgumentError) { compile(tasks.sub("Task.search(query)", query)) }
    query = 'Task.search(query).where(status: "Done").filterable(:title, first: "Example", all: nil)'
    other = compile(tasks.sub("Task.search(query)", query))
    assert_includes other, 'Task::fields().status().eq("Done")'
    assert_includes other, '_base.filter(Task::fields().title().eq("Example"))'
    refute_includes other, "_requested.set("
    refute_includes other, "_sort.get()"
  end

  def test_sort_choices_are_static_and_scoped_to_the_declared_fields
    rust = compile(@source)
    assert_includes rust, '"title_asc" => Book::fields().search_title().asc()'
    assert_includes rust, '"title_desc" => Book::fields().search_title().desc()'
    assert_includes rust, '"year_asc" => Book::fields().year().asc()'
    assert_includes rust, '_ => Book::fields().year().desc()'
    assert_includes rust, "_requested.set(1usize)"
    refute_includes rust, 'value="author_id_asc"'
    tasks = File.read(File.join(__dir__, "../examples/app.rb"))
    filtered = compile(tasks.sub("Task.search(query)", "Task.search(query).sortable(status: :asc)"))
    assert_includes filtered, '"status_desc" => Task::fields().status().desc()'
    refute_includes filtered, "_requested.set("
    refute_includes filtered, 'value="title_asc"'
  end

  def test_pagination_is_optional_and_works_with_other_models
    limited = compile(@source.sub(/ +\.bulk_toggle.*\n/, "").sub("paginate(per_page: 2)", "limit(10)"))
    assert_includes limited, ".limit(10)"
    refute_includes limited, "fetch_page!"
    task_board = File.read(File.join(__dir__, "../examples/app.rb"))
    rust = compile(task_board.sub("Task.search(query)", "Task.search(query).paginate(per_page: 5)"))
    assert_includes rust, "rows.order_by(Task::fields().id().asc())"
    assert_includes rust, "_requested.get(), 5"
    assert_includes rust, 'aria-label="tasks pages"'
  end

  def test_additive_migrations_preserve_earlier_versions
    history = compile(@source).lines.grep(/^MigrationFile::/)
    assert_equal 2, history.size
    changed = @source.sub("  searchable :title", "  searchable :title\n  attribute :score, :integer, default: 0, since: 3")
    changed << <<~APP

      class Note < ApplicationRecord
        introduced_in 4
        attribute :text, :string
        seed text: "It's a note"
      end
    APP
    next_history = compile(changed).lines.grep(/^MigrationFile::/)
    assert_equal history, next_history.first(2)
    assert_match(/new\(3, .*ALTER TABLE.*score/, next_history[2])
    assert_match(/new\(4, .*CREATE TABLE.*notes.*It''s a note/, next_history[3])
  end

  def test_editing_a_different_model_uses_its_field_and_record_id
    source = <<~RUBY
      class Note < ApplicationRecord
        attribute :body, :string
        validates :body, presence: true, max_length: 36
      end
      procedure :revise, id: Integer, body: String do
        Note.find(id).update(body:)
      end
      fragment :notes, query: String do
        Note.all.each do |note|
          row key: note.id do
            form_for :revise, record: note do
              text_field :body, "Note body"
              submit "Apply"
            end
          end
        end
      end
      page("/") { h1 { "Notes" } }
    RUBY
    rust = compile(source)
    assert_includes rust, "Note::filter_by_id(arg)"
    assert_includes rust, "original = note.body.clone()"
    assert_includes rust, "revise(_note_id, edit_value.get()).await"
    assert_includes rust, "submitted.chars().count() > 36"
    assert_includes rust, "toasty::update!(record { body: submitted })"
  end

  def test_bad_associations_queries_and_writes_are_diagnosed
    [
      ["record: book", "record: author"],
      ["text_field :title, \"Book title\"", "text_field :year, \"Book title\""],
      ["id: Integer, title: String", "id: Integer, title: Integer"],
      ["update(title:)", "update(title:, read: true)"],
      ["finish_book(book.id)", "rename_book(book.id)"],
      ["Book.find(id).update(title:)", "Author.find(id).update(title:)"],
      ["has_many :books", "has_many :reviews"],
      ["belongs_to :author", ""],
      ["includes(:author)", "includes(:publisher)"],
      [".includes(:author)", ""],
      ["author.books.each", "author.unknown.each"],
      ["book.author.name", "book.author.password"],
      ["order(:name)", "order(name: :down)"],
      ["sortable(year: :desc, title: :asc)", "sortable(private: :asc)"],
      ["sortable(year: :desc, title: :asc)", "sortable(year: :down)"],
      ["sortable(year: :desc, title: :asc)", "sortable(year: query)"],
      ["sortable(year: :desc, title: :asc)", "sortable(read: :asc)"],
      ["sortable(year: :desc, title: :asc)", "sortable(year: :asc).order(:title)"],
      ["sortable(year: :desc, title: :asc)", "sortable(year: :asc).sortable(title: :asc)"],
      ["paginate(per_page: 2)", "limit(0)"],
      ["paginate(per_page: 2)", "paginate(per_page: 0)"],
      ["paginate(per_page: 2)", "paginate(per_page: query)"],
      ["paginate(per_page: 2)", "limit(2).paginate(per_page: 2)"],
      ["paginate(per_page: 2)", "paginate(per_page: 2).order(:id)"],
      ["filterable(:read, unread: false, read: true, all: nil)", "where(read: 1)"],
      ["filterable(:read, unread: false, read: true, all: nil)", "where(unknown: false)"],
      ["filterable(:read", "filterable(:unknown"],
      ["unread: false", "unread: 1"],
      ["unread: false", "unread: query"],
      ["unread: false", "read: false"],
      ["unread: false, read: true, all: nil", "all: nil"],
      ["unread: false", '"bad name": false'],
      ["includes(:author)", "filterable(:year, recent: 2026, all: nil).includes(:author)"],
      ["default: false, since: 2", "since: 2"],
      ["default: false, since: 2", "default: false, since: 0"],
      ["author_id: 1)", "author_id: false)"],
      ["Book.find(id).update(read: true)", "Author.find(id).update(name: \"Other\")"]
    ].each do |from, to|
      error = assert_raises(ArgumentError, to) { compile(@source.sub(from, to)) }
      assert_match(/line \d+:/, error.message)
    end
  end
end

class TopcoatRosterTest < Minitest::Test
  def setup
    @source = File.read(File.join(__dir__, "../examples/roster.rb"))
  end

  def test_multi_field_update_and_search
    rust = RustyRuby::Topcoat.compile(@source)
    assert_includes rust, "hours: i64"
    assert_includes rust, ".or(CrewMember::fields().search_role()"
    assert_includes rust, "CrewMember::fields().hours().asc()"
    assert_includes rust, "CrewMember::fields().hours().desc()"
    fields = @source.scan(/^ +attribute :/).size
    inputs = fields.times.map { |i| i.zero? ? "edit_value.get()" : "edit_value_#{i}.get()" }
    assert_includes rust, "save_member(_member_id, #{inputs.join(', ')}, baseline_0.get()"
    assert_includes rust, 'store_create_member'
    assert_includes rust, 'store_delete_member'
    assert_equal 1, rust.scan("UPDATE ").size
  end

  def test_field_bindings_and_seed_types_are_checked
    [
      ["hours: String", "hours: Integer"],
      ["update(name:, role:", "update(name:, role: name"],
      ["text_field :hours", "text_field :name"],
      ["searchable :name, :role", "searchable :name, :hours"],
      ["hours: 12", "hours: -1"],
      ["hours: 12", "hours: 9223372036854775808"]
    ].each do |old, replacement|
      assert_raises(ArgumentError, replacement) { RustyRuby::Topcoat.compile(@source.sub(old, replacement)) }
    end
  end
end
