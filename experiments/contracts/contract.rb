class Contract
  Clause = Data.define(:description, :predicate) do
    def location
      predicate.source_location.join(":")
    end
  end

  attr_reader :name, :parameters, :location, :requirements, :guarantees

  def initialize(source, policy)
    @methods = Module.new
    @methods.module_eval(File.read(source), source)
    @requirements = []
    @guarantees = []
    instance_eval(File.read(policy), policy)
    raise ArgumentError, "expected one contract with guarantees" if guarantees.empty?
  end

  def contract(name, &definition)
    raise ArgumentError, "only one contract supported" if @name
    @name = name
    method = @methods.instance_method(name)
    @location = method.source_location.join(":")
    @parameters = method.parameters.map do |kind, parameter|
      raise ArgumentError, "expected required positional parameters" unless kind == :req && parameter
      parameter
    end
    raise ArgumentError, "result is reserved" if parameters.include?(:result)
    instance_exec(&definition)
  end

  def requires(description, &predicate)
    requirements << clause(description, predicate, parameters)
  end

  def ensures(description, &predicate)
    guarantees << clause(description, predicate, parameters + [:result])
  end

  def rejection(args)
    unless args.size == parameters.size && args.all?(Integer)
      raise ArgumentError, "expected integer arguments for #{parameters.inspect}"
    end
    requirements.find { |rule| !rule.predicate.call(*args) }
  end

  def violations(args, result)
    guarantees.reject { |rule| rule.predicate.call(*args, result) }
  end

  def call_label(args)
    bindings = parameters.zip(args).map { |param, value| "#{param}=#{value}" }
    "#{location} #{name}(#{bindings.join(', ')})"
  end

  private

  def clause(description, predicate, expected)
    rule = Clause.new(description, predicate)
    unless predicate.parameters.map(&:last) == expected && predicate.arity == expected.size
      raise ArgumentError, "#{rule.location} expected |#{expected.join(', ')}|"
    end
    rule
  end
end
