# frozen_string_literal: true

# The architecture decisions hold: "this part must not use that" fails the test run, naming the decision.
#
# Reads RULES_FILE at the repository root, one rule per line, each naming its ADR after "#":
#   forbid path:lib/shop/models/ -> Shop::Store   # ADR-0004 models know nothing about how they are stored
#   forbid ns:Shop::Domain -> Net::HTTP           # ADR-0002 the domain makes no network calls
#   forbid path:app/ -> Time.now                  # ADR-0007 time comes from the clock
# "path:" matches files by their path from the root (a folder ending in "/" or one file); "ns:" matches code inside a
# module or class by its full name. The right-hand side is a constant (a module or class, and everything under it) or
# a "Constant.method" call. A reference counts wherever it is written: a call, a construction, a superclass, a rescue,
# an argument. Constants are resolved the way Ruby resolves them lexically (Store inside module Shop is Shop::Store when
# the repository defines Shop::Store). A use the rule forbids is ARCH001.
#
# Today's breaches are EXCEPTIONS_FILE, one line per file and constant: "lib/shop/models/legacy.rb -> Shop::Store::Db".
# A new constant used in that file still fails, and so does the same constant in another file. An exception that
# matches no use any more is ARCH002, so the list can only shrink. A line that cannot be read, or a rule that names no
# ADR, is ARCH003; a rule whose part matches no file is ARCH004 (a rule that silently applies to nothing is worse than
# none).
#
# It reads the source with Prism (part of Ruby from 3.3; add the prism gem to the test group on older Rubies). It
# cannot see a constant named in a string (const_get, constantize, class_name: "...") or a call through send.
#
# Runs under Minitest and under RSpec. Copy it as test/architecture_test.rb (Minitest) or as
# spec/architecture_spec.rb (RSpec). The root is ADR_REPOSITORY_ROOT when set, else the nearest folder above this file
# holding .git. Run it directly for the baseline: ruby test/architecture_test.rb

require "prism"

module ArchitectureRules
  RULES_FILE = "architecture-rules.txt"
  EXCEPTIONS_FILE = "architecture-exceptions.txt"
  # Top-level folders that are not the repository's own code.
  NOT_CODE = %w[.git .bundle vendor node_modules tmp log coverage].freeze

  RULE_LINE = /\Aforbid\s+(?<kind>path|ns):(?<scope>\S+)\s*->\s*(?<target>\S+)\s*#\s*(?<why>.*\S)\s*\z/
  EXCEPTION_LINE = /\A(?<file>\S+)\s*->\s*(?<name>\S+)\s*(?:#.*)?\z/
  TARGET = /\A(::)?[A-Z]\w*(::[A-Z]\w*)*(\.[a-z_]\w*[?!=]?)?\z/

  Rule = Struct.new(:kind, :scope, :target, :why, :text)
  Use = Struct.new(:file, :line, :written, :call, :nesting, :name)

  # Every module, class and constant the code defines, and every constant reference and constant-receiver call in it.
  class Reader < Prism::Visitor
    attr_reader :uses, :defined

    def initialize(file)
      super()
      @file = file
      @nesting = []
      @uses = []
      @defined = []
    end

    def visit_module_node(node) = scope(node.constant_path) { visit(node.body) if node.body }

    def visit_class_node(node)
      visit(node.superclass) if node.superclass
      scope(node.constant_path) { visit(node.body) if node.body }
    end

    def visit_constant_read_node(node) = use(node, node.name.to_s)

    def visit_constant_path_node(node)
      written = written(node)
      written ? use(node, written) : super
    end

    def visit_constant_write_node(node)
      define(node.name.to_s)
      super
    end

    def visit_constant_path_write_node(node)
      written = written(node.target)
      define(written) if written
      visit(node.value)
    end

    def visit_call_node(node)
      receiver = node.receiver
      if receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)
        written = receiver.is_a?(Prism::ConstantReadNode) ? receiver.name.to_s : written(receiver)
        use(node, written, node.name.to_s) if written
      end
      super
    end

    private

    def scope(path)
      written = written(path)
      return yield unless written

      full = define(written)
      @nesting.push(full)
      yield
      @nesting.pop
    end

    def define(written)
      full = if written.start_with?("::") then written.delete_prefix("::")
             elsif @nesting.empty? then written
             else "#{@nesting.last}::#{written}"
             end
      @defined << full
      full
    end

    def use(node, written, call = nil)
      @uses << Use.new(@file, node.location.start_line, written, call, @nesting.dup, nil)
    end

    # "A::B::C" for a constant path written with names only, "::A::B" from the top, nil for a dynamic one.
    def written(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        return "::#{node.name}" if node.parent.nil?

        parent = written(node.parent)
        parent && "#{parent}::#{node.name}"
      end
    end
  end

  def self.problems(root = repository_root)
    rules_path = File.join(root, RULES_FILE)
    return ["no #{RULES_FILE} at the repository root"] unless File.file?(rules_path)

    problems = []
    rules = read_lines(rules_path).filter_map do |number, text|
      m = RULE_LINE.match(text)
      next Rule.new(m[:kind], m[:scope], m[:target], m[:why], text) if m && TARGET.match?(m[:target]) && m[:why].upcase.include?("ADR")

      problems << if m.nil? || !TARGET.match?(m[:target])
                    "ARCH003: #{RULES_FILE}:#{number} '#{text}' is not a rule: write " \
                      "'forbid path:<folder/> -> <Constant or Constant.method>  # ADR-<n> <why>' or 'forbid ns:<Module> -> ...'"
                  else
                    "ARCH003: #{RULES_FILE}:#{number} '#{text}' names no ADR after '#': every rule says which decision it enforces"
                  end
      nil
    end
    exceptions_path = File.join(root, EXCEPTIONS_FILE)
    exceptions = (File.file?(exceptions_path) ? read_lines(exceptions_path) : []).filter_map do |number, text|
      m = EXCEPTION_LINE.match(text)
      next [number, "#{m[:file]} -> #{m[:name]}"] if m

      problems << "ARCH003: #{EXCEPTIONS_FILE}:#{number} '#{text}' is not '<file> -> <Constant>'"
      nil
    end

    uses, defined, files = read_code(root)
    rules.each do |rule|
      next if covers_anything?(rule, files, defined)

      problems << "ARCH004: the rule '#{rule.text}' matches no file: correct its #{rule.kind}: part"
    end

    used = {}
    uses.each do |use|
      rules.each do |rule|
        next unless in_scope?(rule, use) && forbidden?(rule, use)

        key = "#{use.file} -> #{use.name}"
        used[key] = true
        next if exceptions.any? { |_, exception| exception == key }

        problems << "ARCH001: #{use.file}:#{use.line} must not use #{use.name} (#{rule.why}; rule '#{rule.text}'). " \
                    "Fix the dependency; do not add an exception to make the test pass."
      end
    end
    exceptions.each do |number, exception|
      next if used[exception]

      problems << "ARCH002: #{EXCEPTIONS_FILE}:#{number} the exception '#{exception}' matches nothing any more: " \
                  "remove it so the list only shrinks"
    end
    problems.uniq
  end

  def self.read_lines(path)
    File.readlines(path, chomp: true, encoding: "utf-8").each_with_index
        .map { |text, index| [index + 1, text.strip] }
        .reject { |_, text| text.empty? || text.start_with?("#") }
  end

  def self.read_code(root)
    files = Dir.glob("**/*.{rb,rake}", base: root).reject { |f| NOT_CODE.include?(f.split("/").first) }.sort
    uses = []
    defined = []
    files.each do |file|
      reader = Reader.new(file)
      Prism.parse_file(File.join(root, file)).value.accept(reader)
      uses.concat(reader.uses)
      defined.concat(reader.defined)
    end
    known = defined.flat_map { |name| prefixes(name) }.to_h { |name| [name, true] }
    uses.each { |use| use.name = name_of(use, known) }
    [uses, known, files]
  end

  def self.prefixes(name)
    parts = name.split("::")
    (1..parts.size).map { |n| parts.first(n).join("::") }
  end

  # The constant as Ruby resolves it lexically: the innermost enclosing module that defines its first part, else the top.
  def self.name_of(use, known)
    constant = if use.written.start_with?("::")
                 use.written.delete_prefix("::")
               else
                 first = use.written.split("::").first
                 scope = use.nesting.reverse.find { |s| known["#{s}::#{first}"] }
                 scope ? "#{scope}::#{use.written}" : use.written
               end
    use.call ? "#{constant}.#{use.call}" : constant
  end

  def self.in_scope?(rule, use)
    return use.file == rule.scope || (rule.scope.end_with?("/") && use.file.start_with?(rule.scope)) if rule.kind == "path"

    inner = use.nesting.last
    inner && (inner == rule.scope || inner.start_with?("#{rule.scope}::"))
  end

  def self.forbidden?(rule, use)
    target = rule.target.delete_prefix("::")
    return use.name == target if target.include?(".")
    return false if use.call # the receiver of a call is a use of its own

    use.name == target || use.name.start_with?("#{target}::")
  end

  def self.covers_anything?(rule, files, defined)
    return files.any? { |f| f == rule.scope || (rule.scope.end_with?("/") && f.start_with?(rule.scope)) } if rule.kind == "path"

    defined.key?(rule.scope)
  end

  def self.repository_root
    from_environment = ENV.fetch("ADR_REPOSITORY_ROOT", "")
    return from_environment unless from_environment.empty?

    dir = __dir__
    loop do
      return dir if File.exist?(File.join(dir, ".git"))

      parent = File.dirname(dir)
      raise "no repository root above the test's folder; set ADR_REPOSITORY_ROOT" if parent == dir

      dir = parent
    end
  end

  def self.message(problems)
    "An architecture decision is broken. Fix the dependency; do not add an exception to make it pass.\n#{problems.join("\n")}"
  end
end

if defined?(RSpec::Core::ExampleGroup)
  RSpec.describe "Architecture rules" do
    it "the code keeps the architecture decisions" do
      problems = ArchitectureRules.problems
      expect(problems).to be_empty, ArchitectureRules.message(problems)
    end
  end
else
  require "minitest/autorun"

  class ArchitectureRulesTest < Minitest::Test
    def test_the_code_keeps_the_architecture_decisions
      problems = ArchitectureRules.problems
      assert problems.empty?, ArchitectureRules.message(problems)
    end
  end
end
