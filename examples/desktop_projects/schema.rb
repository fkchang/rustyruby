class Project
  table :projects
  integer :id, primary_key: true
  string :name, unique: true
  string :description
  has_many :tasks
end

class Task
  table :tasks
  integer :id, primary_key: true
  integer :project_id
  string :title
  integer :priority
  boolean :completed
  belongs_to :project
end
