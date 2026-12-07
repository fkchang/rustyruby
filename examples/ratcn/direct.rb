require_relative 'review_card'
rust_import 'ratcn::Panel', as: :UI

build = false
release = false
status = 'Ready'
done = false
UI.run do |session|
  until done
    session.draw do |rows|
      cards = [review_card('build', 'Build', build), review_card('release', 'Release', release)]
      cards.each do |card|
        card.each do |control|
          if control.kind == 'checkbox'
            rows.checkbox(control.id, control.label, control.checked)
          elsif control.kind == 'button'
            rows.button(control.id, control.label)
          else
            rows.unsupported_control(control.kind)
          end
        end
      end
      rows.text(status)
    end
    event = session.read_action
    if event == 'build.approved'
      build = !build
    elsif event == 'release.approved'
      release = !release
    elsif event == 'build.review'
      status = 'Reviewing Build'
    elsif event == 'release.review'
      status = 'Reviewing Release'
    elsif event == 'quit'
      done = true
    end
  end
end
