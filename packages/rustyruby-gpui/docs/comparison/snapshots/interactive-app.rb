# Compile with the sibling binding.rb; this file is the entire application.
desktop "Ruby intentions / GPUI Kit" do
  component :profile do
    state :name, "Forrest"
    state :saved_name, "Forrest"
    state :notifications, true

    action :save, enabled: -> { !@name.empty? && @name != @saved_name } do
      @saved_name = @name
    end

    action :reset do
      @name = @saved_name
    end

    view do
      text "Your profile"
      input :name
      checkbox :notifications
      row do
        button :save
        button :reset
      end
      text "Saved name: #{@saved_name}"
    end
  end

  component :directory do
    state :query, ""
    state :selected, ""
    state :opened, ""

    resource :matches, watch: :query do |query|
      ["Ada Lovelace", "Grace Hopper", "Yukihiro Matsumoto"].select do |name|
        name.start_with?(query)
      end
    end

    action :open, enabled: -> { !@selected.empty? } do
      @opened = @selected
    end

    view do
      text "Directory"
      input :query, label: "Find a person"
      table :matches, selection: :selected
      button :open
      text "Opened: #{@opened}"
    end
  end

  tab "Work", :profile
  tab "Personal", :profile
  tab "Directory", :directory
end
