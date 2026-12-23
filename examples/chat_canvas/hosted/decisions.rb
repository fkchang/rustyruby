require_relative '../journal'
require_relative 'delivery'

# Both the mounted view and the fleet index fold the original hook journal.
# Row-based IDs survive a viewer restart, a failed render and cache eviction.
class Decisions
  MANUAL = {'answered'=>'Already answered in chat', 'dismissed'=>'No longer relevant'}.freeze
  attr_reader :open, :delivery

  def initialize
    @open = []
    @row = @turn = 0
    @delivery = AnswerDelivery.new
  end

  def self.read(path)
    decisions = new
    # Prompt hooks are short lived. Stream complete records without retaining
    # previous chat or canvases, including when no viewer is attached.
    File.foreach(path, encoding: 'UTF-8') do |line|
      decisions.apply(JSON.parse(line)) if line.end_with?("\n")
    end
    decisions
  end

  def visible = @open.reject { |q| q['snoozed'] }

  def apply(row)
    @row += 1
    closed = []
    case row['type']
    when 'answer_requested' then @delivery.start(row)
    when 'answer_failed'
      @delivery.unconfirmed if @delivery.attempt&.fetch('request') == row['request']
    when 'prompt'
      @turn += 1
      @pending = nil unless row['after_publish']
      @prompt = row['text'].to_s
      closed = received(@delivery.acknowledge(row))
      reconcile(@deferred, closed) if row['after_publish']
      @deferred = nil
    when 'sent' then closed = received(row.fetch('answers'))
    when 'decision'
      q = @open.find { |item| item['id'] == row['id'] }
      if q && MANUAL.key?(row['action'])
        closed << finish(q, MANUAL.fetch(row['action']), 'user', row['action'])
      elsif q && %w[snooze restore].include?(row['action'])
        q['snoozed'] = row['action'] == 'snooze'
      end
    when 'published'
      data = row.fetch('data')
      @pending = data['questions']
      if row['await_prompt']
        @deferred = data['decisions']
      else
        reconcile(data['decisions'], closed)
      end
    when 'stop'
      @turn += 1
      @open.each do |q|
        q['review'] = true
        q.delete('snoozed')
      end
      Array(@pending).each_with_index do |q, n|
        next if @open.any? { |old| old['question'] == q['question'] }
        @open << q.merge('id'=>"q#{@row}-#{n}", 'turn'=>@turn)
      end
      @pending = @prompt = nil
    when 'ended' then @pending = @prompt = nil
    end
    closed
  end

  private

  def reconcile(changes, closed)
    # These are display annotations only. Never send or approve anything.
    Array(changes).each do |change|
      next unless change.is_a?(Hash)
      q = @open.find { |item| item['id'] == change['id'] }
      evidence = change['evidence']
      next unless q && evidence.is_a?(String) && evidence.strip.size.between?(1,500)
      case change['outcome']
      when 'answered'
        next unless @prompt&.include?(evidence)
        closed << finish(q, "Answered in chat · #{evidence}", 'agent')
      when 'superseded'
        closed << finish(q, "Superseded · #{evidence}", 'agent', 'superseded')
      end
    end
  end

  def received(answers)
    # Older clients used projection-specific integer IDs. Only match an
    # unambiguous text or an original send-all from that older format.
    legacy = @open.dup if answers.size == @open.size
    answers.each_with_index.filter_map do |a,n|
      q = if a['id'].is_a?(Integer)
            a['question'] ? @open.find { |item| item['question'] == a['question'] } : legacy&.at(n)
          else
            @open.find { |item| item['id'] == a['id'] }
          end
      finish(q, [a['choice'],a['note']].compact.join(' ').strip, 'panel') if q
    end
  end

  def finish(q, answer, source, outcome = 'answered')
    @open.delete(q)
    @delivery.forget(q['id']) unless source == 'panel'
    q.merge('answer'=>answer, 'turn'=>source == 'user' ? q['turn'] : @turn, 'source'=>source, 'outcome'=>outcome)
  end
end
