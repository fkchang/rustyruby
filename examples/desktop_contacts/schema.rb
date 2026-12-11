class Contact
  table :contacts
  integer :id, primary_key: true
  string :name
  string :email, unique: true
  boolean :notifications
  before_save :normalize

  def normalize
    self.name = name.strip
    self.email = email.strip.downcase
  end
end
