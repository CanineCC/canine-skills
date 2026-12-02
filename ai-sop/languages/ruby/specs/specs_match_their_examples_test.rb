# frozen_string_literal: true

# The specs and their scenarios agree, so "done" can be checked.
#
# Every example of an agreed spec is proved by exactly one scenario, every scenario proves an example that exists, in
# the spec of its own feature folder, and no feature has scenarios while its spec still has open questions. The layout
# holds too: every test in the specs folder carries an example id, and every scenario sits in a feature folder.
#
# A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
# open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a test in a
# feature folder of the specs folder (the folder holding this file); the feature folder order_cancellation (or
# OrderCancellation) belongs to order-cancellation.md. It carries its example id as
#   RSpec:    it "is refunded in full", example: "ORD-1" do ... end
#   Minitest: def test_ORD_1_it_is_refunded_in_full   (or test "ORD-1 it is refunded in full" do ... end with Rails)
# The scenarios are read from the source with Prism (part of Ruby from 3.3; add the prism gem on older Rubies).
#
# Runs under Minitest and under RSpec. Copy it into the root of the specs folder as specs_match_their_examples_test.rb
# (Minitest) or specs_match_their_examples_spec.rb (RSpec); set SPEC_FOLDER. The root is SPEC_REPOSITORY_ROOT when set,
# else the nearest folder above this file holding .git.

require "prism"

module SpecsMatchTheirExamples
  # The spec folder, from the repository root.
  SPEC_FOLDER = "docs/specs"

  EXAMPLE_ID = /^### Example (?<id>[A-Z][A-Z0-9]*-\d+):/
  OPEN_QUESTION = /^- \[ \] (?<q>.+)$/
  STATUS = /^Status:\s*(?<s>\w+)/
  ID_IN_NAME = /\A(?<prefix>[A-Z][A-Z0-9]*)-(?<number>\d+)\b/
  ID_IN_METHOD = /\Atest_(?<prefix>[A-Z][A-Z0-9]*)_(?<number>\d+)(?:_|\z)/
  SCENARIO_CALLS = %i[it specify example scenario test].freeze
  SPECS_FOLDER = __dir__

  Spec = Struct.new(:name, :status, :examples, :open_questions)
  Scenario = Struct.new(:id, :name, :feature)

  def self.problems
    specs = read_specs
    problems = []
    scenarios = read_scenarios(problems)

    scenarios.group_by(&:id).sort.each do |id, group|
      if group.size > 1
        problems << "#{id} is proved by #{group.size} scenarios (#{group.map(&:name).join(", ")}): one example, one scenario"
      end
      group.each do |s|
        home = specs.find { |spec| spec.examples.include?(id) }
        if home.nil?
          problems << "#{s.name} proves #{id}, which no spec in #{SPEC_FOLDER} holds"
        elsif home.name != s.feature
          problems << "#{s.name} proves #{id} from #{home.name}.md, but sits in the feature folder for #{s.feature}.md"
        end
      end
    end

    specs.each do |spec|
      built = scenarios.any? { |s| s.feature == spec.name }
      if spec.open_questions.any? && (spec.status == "Agreed" || built)
        problems << "#{spec.name}.md has open questions (#{spec.open_questions.join("; ")}): " \
                    "answer them before it is agreed or built"
      end
      next unless spec.status == "Agreed"

      spec.examples.each do |id|
        problems << "#{id} in #{spec.name}.md has no scenario" unless scenarios.any? { |s| s.id == id }
      end
    end
    problems
  end

  def self.read_specs
    folder = File.join(repository_root, SPEC_FOLDER)
    return [] unless Dir.exist?(folder)

    Dir.glob("*.md", base: folder).sort.map do |file|
      text = File.read(File.join(folder, file), encoding: "utf-8")
      start = text.index("## Open questions")
      questions = start ? text[start..].scan(OPEN_QUESTION).map { |(q)| q.strip } : []
      status = STATUS.match(text)&.[](:s) || "Agreed"
      Spec.new(File.basename(file, ".md"), status, text.scan(EXAMPLE_ID).flatten, questions)
    end
  end

  # Every test in the specs folder, read from its source: the example id it carries and its feature folder.
  def self.read_scenarios(problems)
    scenarios = []
    Dir.glob("**/*_{spec,test}.rb", base: SPECS_FOLDER).sort.each do |relative|
      next if File.expand_path(relative, SPECS_FOLDER) == File.expand_path(__FILE__)

      parts = relative.split("/")
      feature = parts.size > 1 ? kebab(parts.first) : nil
      tests_in(Prism.parse_file(File.join(SPECS_FOLDER, relative)).value).each do |name, ids|
        where = "#{relative}: #{name}"
        if ids.empty?
          problems << "#{where} carries no example id: write it as example: \"<ID>\" (RSpec) or the test name's prefix (Minitest)"
          next
        end
        if feature.nil?
          problems << "#{where} is a scenario outside a feature folder: move it into the folder of its spec"
          next
        end
        problems << "#{where} carries #{ids.size} example ids (#{ids.join(", ")}): one scenario, one example" if ids.size > 1
        ids.each { |id| scenarios << Scenario.new(id, where, feature) }
      end
    end
    scenarios
  end

  # The folder name as the spec's file name: OrderCancellation, order_cancellation and ImportCSVFile become
  # order-cancellation and import-csv-file.
  def self.kebab(folder)
    folder.gsub(/(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])/, "-").tr("_", "-").downcase
  end

  # [name, example ids] for every test in a file: it/specify/example/scenario/test calls and Minitest test_ methods.
  def self.tests_in(tree)
    found = []
    walk = lambda do |node|
      case node
      when Prism::DefNode
        if node.name.start_with?("test_")
          m = ID_IN_METHOD.match(node.name.to_s)
          found << [node.name.to_s, m ? ["#{m[:prefix]}-#{m[:number]}"] : []]
        end
      when Prism::CallNode
        if node.receiver.nil? && SCENARIO_CALLS.include?(node.name) && (node.arguments || node.block)
          found << scenario_call(node)
        end
      end
      node.compact_child_nodes.each { |child| walk.call(child) }
    end
    walk.call(tree)
    found
  end

  def self.scenario_call(node)
    args = node.arguments&.arguments || []
    description = args.first.is_a?(Prism::StringNode) ? args.first.unescaped : node.name.to_s
    ids = args.grep(Prism::KeywordHashNode).flat_map(&:elements).filter_map do |pair|
      next unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) && pair.key.unescaped == "example"

      pair.value.is_a?(Prism::StringNode) ? pair.value.unescaped : "(not a string)"
    end
    if ids.empty? && (m = ID_IN_NAME.match(description))
      ids = ["#{m[:prefix]}-#{m[:number]}"]
    end
    ["#{node.name} \"#{description}\" (line #{node.location.start_line})", ids]
  end

  def self.repository_root
    from_environment = ENV.fetch("SPEC_REPOSITORY_ROOT", "")
    return from_environment unless from_environment.empty?

    dir = __dir__
    loop do
      return dir if File.exist?(File.join(dir, ".git"))

      parent = File.dirname(dir)
      raise "no repository root above the test's folder; set SPEC_REPOSITORY_ROOT" if parent == dir

      dir = parent
    end
  end

  def self.message(problems) = "Specs and scenarios disagree:\n#{problems.join("\n")}"
end

if defined?(RSpec::Core::ExampleGroup)
  RSpec.describe "Specs" do
    it "every agreed example has one scenario and every scenario an example" do
      problems = SpecsMatchTheirExamples.problems
      expect(problems).to be_empty, SpecsMatchTheirExamples.message(problems)
    end
  end
else
  require "minitest/autorun"

  class SpecsMatchTheirExamplesTest < Minitest::Test
    def test_every_agreed_example_has_one_scenario_and_every_scenario_an_example
      problems = SpecsMatchTheirExamples.problems
      assert problems.empty?, SpecsMatchTheirExamples.message(problems)
    end
  end
end
