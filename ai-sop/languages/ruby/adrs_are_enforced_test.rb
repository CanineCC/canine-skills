# frozen_string_literal: true

# Every accepted architecture decision names what enforces it, and what it names exists.
#
# Reads each ADR in ADR_FOLDER and its status in any common form ("Status: Accepted", "**Status:** Accepted",
# a "## Status" heading, a "| Status | Accepted |" table row, or "status:" in front matter); an ADR whose status cannot
# be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted ADR kept in its own
# format, under its file name in the register REGISTER, of the form "- `kind`: `path` ...", and fails when there are
# none, a kind is unknown, a path does not exist, or a review-only line gives no reason. Proposed and superseded
# decisions are not checked.
#
# Runs under Minitest and under RSpec. Copy it as test/adrs_are_enforced_test.rb (Minitest) or as
# spec/adrs_are_enforced_spec.rb (RSpec), and set ADR_FOLDER. The root is ADR_REPOSITORY_ROOT when set, else the nearest
# folder above this file holding .git.

module AdrsAreEnforced
  # The ADR folder, from the repository root.
  ADR_FOLDER = "docs/adr"

  # The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
  REGISTER = "enforced-by.md"

  KINDS = %w[compile analyzer architecture-test behaviour-test review-only].freeze
  LINE = /\A- `(?<kind>[a-z-]+)`:\s*(?<rest>.*)\z/
  FIRST_PATH = /\A`(?<path>[^`]+)`/
  STATUS_FORMS = [
    /^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}(?<s>[A-Za-z]+)/i,           # Status: X, **Status:** X, **Status**: X
    /^\#{2,3}\s*Status\s*$\s*^\s*\*{0,2}(?<s>[A-Za-z]+)/i,           # ## Status, then the value on its own line
    /^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}(?<s>[A-Za-z]+)/i,      # a table row: | **Status** | Accepted |
    /\A---\s*$.*?^status:\s*"?(?<s>[A-Za-z]+)/mi                      # front matter
  ].freeze

  def self.problems(root = repository_root)
    folder = File.join(root, ADR_FOLDER)
    return ["no ADR folder at #{ADR_FOLDER}: set ADR_FOLDER at the top of this test"] unless Dir.exist?(folder)

    register_path = File.join(folder, REGISTER)
    register = File.file?(register_path) ? File.read(register_path, encoding: "utf-8") : ""
    problems = []
    Dir.glob("*.md", base: folder).sort.each do |name|
      next if name == REGISTER || name.casecmp?("README.md") || name.downcase.start_with?("template")

      text = File.read(File.join(folder, name), encoding: "utf-8")
      status = status_of(text)
      if status.nil?
        problems << "#{name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)"
        next
      end
      next unless status.start_with?("accepted")

      lines = section(text, "Enforced by")
      lines = section(register, Regexp.escape(name)) if lines.empty?
      if lines.empty?
        problems << "#{name}: accepted, but no line under '## Enforced by'"
        next
      end
      lines.each { |line| problems.concat(line_problems(root, name, line)) }
    end
    problems
  end

  def self.line_problems(root, name, line)
    m = LINE.match(line)
    return ["#{name}: '#{line}' is not '- `kind`: `path` ...'"] unless m

    kind = m[:kind]
    rest = m[:rest].strip
    return ["#{name}: unknown kind '#{kind}' (one of #{KINDS.join(", ")})"] unless KINDS.include?(kind)

    if kind == "review-only"
      return [] unless rest.length < 20 || rest.downcase.include?("not yet enforced")

      return ["#{name}: review-only needs the reason no check can decide it and what a reviewer looks for"]
    end
    path = FIRST_PATH.match(rest)
    return ["#{name}: '#{kind}' names no file or setting in backticks"] unless path

    file = path[:path].sub(/[:#].*\z/, "")
    return [] if File.exist?(File.join(root, file))

    ["#{name}: '#{kind}' names #{file}, which does not exist"]
  end

  # The "- " lines under the level-2 heading whose text matches heading (a regex source).
  def self.section(text, heading)
    found = /^## #{heading}\s*$(?<body>.*?)(?=^## |\z)/m.match(text)
    return [] unless found

    found[:body].split("\n").map(&:rstrip).select { |line| line.start_with?("- ") }
  end

  # The status in any common form, lower-cased, or nil when none can be read.
  def self.status_of(text)
    STATUS_FORMS.each do |form|
      m = form.match(text)
      return m[:s].downcase if m
    end
    nil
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

  def self.message(problems) = "Decisions without a working enforcement:\n#{problems.join("\n")}"
end

if defined?(RSpec::Core::ExampleGroup)
  RSpec.describe "Architecture decisions" do
    it "every accepted decision names an enforcement that exists" do
      problems = AdrsAreEnforced.problems
      expect(problems).to be_empty, AdrsAreEnforced.message(problems)
    end
  end
else
  require "minitest/autorun"

  class AdrsAreEnforcedTest < Minitest::Test
    def test_every_accepted_decision_names_an_enforcement_that_exists
      problems = AdrsAreEnforced.problems
      assert problems.empty?, AdrsAreEnforced.message(problems)
    end
  end
end
