# An RPC reply confirms transport only. Resolve a decision when the same
# session's UserPromptSubmit hook echoes the message we put on its PTY.
class AnswerDelivery
  LIMIT = 20
  attr_reader :attempt, :receipt

  def pending? = @receipt&.fetch(:status) == 'pending'

  def start(row)
    @browser = row['browser'] && row['request']
    @attempt = row
    @receipt = {status: 'pending', at: row.fetch('at')}
  end

  def unconfirmed
    @receipt = {status: 'unconfirmed', at: @attempt['at']} if pending?
  end

  def expire(now)
    return false unless pending? && now - @attempt.fetch('at') > LIMIT
    unconfirmed
    true
  end

  def acknowledge(row)
    return [] unless @attempt
    unless row.fetch('text').strip == @attempt.fetch('message')
      unconfirmed
      return []
    end
    @receipt = {status: 'confirmed', at: row.fetch('at')}
    answers = @attempt.fetch('answers')
    @attempt = nil
    answers
  end

  def forget(id)
    return unless @attempt
    remaining = @attempt['answers'].reject { |answer| answer['id'] == id }
    return if remaining.size == @attempt['answers'].size
    @attempt = @attempt.merge('answers'=>remaining)
    @attempt = @receipt = nil if remaining.empty?
  end

  def browser_receipt
    @receipt.merge(id: @browser) if @browser && @receipt
  end

  def state
    @receipt&.merge(answers: @attempt&.fetch('answers'))
  end
end
