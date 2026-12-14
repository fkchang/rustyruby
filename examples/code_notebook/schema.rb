class Snippet
  table :snippets
  integer :id, primary_key: true
  string :title
  string :source
end
