class Contact
  table :contacts
  integer :id, primary_key: true
  string :name
  string :email, unique: true
  boolean :active
end
