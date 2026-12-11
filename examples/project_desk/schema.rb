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
  string :notes
  string :status
  integer :priority
  string :due_on
  belongs_to :project
end
