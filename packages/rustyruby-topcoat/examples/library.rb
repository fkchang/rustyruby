class Author < ApplicationRecord
  attribute :name, :string
  has_many :books

  seed id: 1, name: "Ursula K. Le Guin"
  seed id: 2, name: "Octavia E. Butler"
end

class Book < ApplicationRecord
  belongs_to :author
  attribute :title, :string
  attribute :year, :integer, default: 2026
  attribute :read, :boolean, default: false, since: 2
  validates :title, presence: true, max_length: 120
  searchable :title

  seed title: "The Left Hand of Darkness", author_id: 1, year: 1969
  seed title: "The Dispossessed", author_id: 1, year: 1974
  seed title: "Kindred", author_id: 2, year: 1979
end

procedure :add_book, title: String do
  Book.create(title:, author_id: 1)
end

procedure :rename_book, id: Integer, title: String do
  Book.find(id).update(title:)
end

procedure :finish_book, id: Integer do
  Book.find(id).update(read: true)
end

component :library do
  query = signal("")
  section(id: "library") do
    h2 { "Reading list" }
    text_input "Find a book", bind: query
    reading_list(query:)
  end
end

fragment :reading_list, query: String do
  form_for :add_book do
    text_field :title, "Add a Le Guin title"
    submit "Add book"
  end
  div(id: "books") do
    Book.search(query)
        .filterable(:read, unread: false, read: true, all: nil)
        .includes(:author)
        .sortable(year: :desc, title: :asc)
        .bulk_toggle(:read, label: :title, on: "Mark read", off: "Mark unread")
        .paginate(per_page: 2).each do |book|
      row key: book.id do
        strong { book.title }
        span { book.author.name }
        em { book.year }
        unless book.read == true
          button("Mark read") { finish_book(book.id) }
        end
        unless book.read == false
          span { "Read" }
        end
      end
    end
  end
  div(id: "catalog") do
    h2 { "Catalog by author" }
    Author.includes(:books).order(:name).each do |author|
      row key: author.id do
        strong { author.name }
        ul do
          author.books.each do |book|
            li do
              form_for :rename_book, record: book do
                text_field :title, "Book title"
                submit "Save"
              end
            end
          end
        end
      end
    end
  end
end

page "/" do
  main do
    h1 { "Library" }
    library
  end
end
