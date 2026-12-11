desktop "Profiles / SQLite" do
  component :profile do
    state :name, ""
    state :email, ""
    state :notifications, false
    expose :name, :email, :notifications

    view do
      input :name
      input :email
      checkbox :notifications
    end
  end

  record :work, Profile.find(1)
  record :personal, Profile.find(2)

  tab "Work", :profile, work, as: :work_form
  tab "Personal", :profile, personal, as: :personal_form

  submit "Save both profiles" do
    save work, from: work_form.values
    save personal, from: personal_form.values
  end
end
