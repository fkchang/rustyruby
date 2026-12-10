class Company
  table :companies
  integer :id, primary_key: true
  string :name
  has_many :contacts
end

class Contact
  table :contacts
  integer :id, primary_key: true
  integer :company_id
  string :name
  string :email, unique: true
  belongs_to :company
  before_save :normalize_email

  def normalize_email
    self.email = email.strip.downcase
  end
end
