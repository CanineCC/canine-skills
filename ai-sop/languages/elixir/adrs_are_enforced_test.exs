# Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in @adr_folder
# and its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
# heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an ADR
# whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an adopted
# ADR kept in its own format, under "## <its file name>" in the register @register in the ADR folder, of the form
# "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a path does not exist ("path:line" and
# "path#Name" are read as "path"), or a review-only line gives no reason. Proposed and superseded decisions are not
# checked; README.md, template* and the register are not ADRs.
#
# Copy this file to the application's test folder (in an umbrella, any one app's `test/`) and set @adr_folder. The root
# is ADR_REPOSITORY_ROOT when set, else the nearest folder above this file holding `.git`.
defmodule AdrsAreEnforcedTest do
  use ExUnit.Case, async: true

  # The ADR folder, from the repository root.
  @adr_folder "docs/adr"

  # The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
  @register "enforced-by.md"

  @kinds ~w(compile analyzer architecture-test behaviour-test review-only)

  test "every accepted decision names an enforcement that exists" do
    root = repository_root()
    folder = Path.join(root, @adr_folder)
    assert File.dir?(folder), "no ADR folder at #{@adr_folder}: set @adr_folder at the top of this test"

    register_path = Path.join(folder, @register)
    register = if File.exists?(register_path), do: File.read!(register_path), else: ""

    problems =
      folder
      |> File.ls!()
      |> Enum.filter(&String.ends_with?(&1, ".md"))
      |> Enum.reject(fn name ->
        name == @register or String.downcase(name) == "readme.md" or String.starts_with?(String.downcase(name), "template")
      end)
      |> Enum.sort()
      |> Enum.flat_map(fn name -> problems_of(name, File.read!(Path.join(folder, name)), register, root) end)

    assert problems == [], "Decisions without a working enforcement:\n" <> Enum.join(problems, "\n")
  end

  defp problems_of(name, text, register, root) do
    case status_of(text) do
      nil ->
        ["#{name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)"]

      "accepted" <> _ ->
        lines =
          case section(text, "Enforced by") do
            [] -> section(register, Regex.escape(name))
            lines -> lines
          end

        if lines == [],
          do: ["#{name}: accepted, but no line under '## Enforced by'"],
          else: Enum.flat_map(lines, &line_problems(name, &1, root))

      _ ->
        []
    end
  end

  defp line_problems(name, line, root) do
    case Regex.run(~r/^- `([a-z-]+)`:\s*(.*)$/, line) do
      nil ->
        ["#{name}: '#{line}' is not '- `kind`: `path` ...'"]

      [_, kind, rest] ->
        rest = String.trim(rest)

        cond do
          kind not in @kinds ->
            ["#{name}: unknown kind '#{kind}' (one of #{Enum.join(@kinds, ", ")})"]

          kind == "review-only" ->
            if String.length(rest) < 20 or String.contains?(String.downcase(rest), "not yet enforced"),
              do: ["#{name}: review-only needs the reason no check can decide it and what a reviewer looks for"],
              else: []

          true ->
            case Regex.run(~r/^`([^`]+)`/, rest) do
              nil ->
                ["#{name}: '#{kind}' names no file or setting in backticks"]

              [_, path] ->
                file = Regex.replace(~r/[:#].*$/, path, "")

                if File.exists?(Path.join(root, file)),
                  do: [],
                  else: ["#{name}: '#{kind}' names #{file}, which does not exist"]
            end
        end
    end
  end

  # The "- " lines under the level-2 heading whose text matches `heading` (a regex source).
  defp section(text, heading) do
    case Regex.run(~r/^## #{heading}\s*$(.*?)(?=^## |\z)/ms, text) do
      [_, body] ->
        body |> String.split("\n") |> Enum.map(&String.trim_trailing/1) |> Enum.filter(&String.starts_with?(&1, "- "))

      nil ->
        []
    end
  end

  # The status in any common form, lower-cased, or nil when none can be read.
  defp status_of(text) do
    [
      # Status: X, **Status:** X, **Status**: X
      ~r/^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}([A-Za-z]+)/im,
      # ## Status, then the value on its own line
      ~r/^\#{2,3}\s*Status\s*$\s*^\s*\*{0,2}([A-Za-z]+)/im,
      # front matter
      ~r/\A---\s*$.*?^status:\s*"?([A-Za-z]+)/ims,
      # a table row: | **Status** | Accepted |
      ~r/^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}([A-Za-z]+)/im
    ]
    |> Enum.find_value(fn form ->
      case Regex.run(form, text) do
        [_, status] -> String.downcase(status)
        nil -> nil
      end
    end)
  end

  defp repository_root do
    case System.get_env("ADR_REPOSITORY_ROOT") do
      root when root not in [nil, ""] -> Path.expand(root)
      _ -> find_git(__DIR__)
    end
  end

  defp find_git(dir) do
    cond do
      File.exists?(Path.join(dir, ".git")) -> dir
      Path.dirname(dir) == dir -> flunk("no repository root above #{__DIR__}; set ADR_REPOSITORY_ROOT")
      true -> find_git(Path.dirname(dir))
    end
  end
end
