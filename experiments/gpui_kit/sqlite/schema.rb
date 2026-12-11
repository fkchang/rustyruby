class Profile
  table :profiles
  integer :id, primary_key: true
  string :name
  string :email, unique: true
  boolean :notifications
  before_save :normalize_email

  def normalize_email
    self.email = email.strip.downcase
  end
end
