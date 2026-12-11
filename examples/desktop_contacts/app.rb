require 'rustyruby/desktop'

desktop "Contacts" do
  editor :contact, model: Contact do
    field :name, required: true
    field :email, format: :email
    field :notifications, label: "Receive notifications"
    actions :save, :revert
  end
end
