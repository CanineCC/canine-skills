# The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly one
# scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
# scenarios while its spec still has open questions.
#
# A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
# open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is an ExUnit `test`
# in a `*_test.exs` file under the folder of this file (the specs folder), carrying its example id as a tag:
#
#     @tag example: "ORD-1"
#     test "a paid, unshipped order that is cancelled is refunded in full", %{order: order} do
#
# `mix test --only example:ORD-1` runs it. The feature is the first folder under the specs folder: order_cancellation/,
# order-cancellation/ and OrderCancellation/ all belong to order-cancellation.md (PayInAWeek is pay-in-a-week,
# ImportCSVFile is import-csv-file).
#
# The same test holds the layout: a test in the specs folder without an example id, with two, or with one that does not
# read as an id fails, and so does a test file directly in the specs folder rather than in a feature folder. Only this
# file is exempt. The files are read as source, not run, so the check sees every scenario whichever tests are run.
#
# Copy this file to the specs folder (test/specs/ of the application that holds the specs; in an umbrella, the specs
# app's test/) and set @spec_folder. The root for the specs is SPEC_REPOSITORY_ROOT when set, else the nearest folder
# above this file holding `.git`.
defmodule SpecsMatchTheirExamplesTest do
  use ExUnit.Case, async: true

  # The spec folder, from the repository root.
  @spec_folder "docs/specs"

  @example_id ~r/^[A-Z][A-Z0-9]*-\d+$/

  test "every agreed example has one scenario and every scenario an example" do
    {scenarios, problems} = scenarios(__DIR__)
    specs = read_specs()

    duplicate_problems =
      scenarios
      |> Enum.group_by(& &1.id)
      |> Enum.sort()
      |> Enum.flat_map(fn {id, group} ->
        twice =
          if length(group) > 1,
            do: ["#{id} is proved by #{length(group)} scenarios (#{Enum.map_join(group, ", ", & &1.name)}): one example, one scenario"],
            else: []

        homes =
          Enum.flat_map(group, fn s ->
            case Enum.find(specs, &(id in &1.examples)) do
              nil -> ["#{s.name} proves #{id}, which no spec in #{@spec_folder} holds"]
              %{name: name} when name != s.feature -> ["#{s.name} proves #{id} from #{name}.md, but sits in the feature folder for #{s.feature}.md"]
              _ -> []
            end
          end)

        twice ++ homes
      end)

    spec_problems =
      Enum.flat_map(specs, fn spec ->
        built = Enum.filter(scenarios, &(&1.feature == spec.name))

        open =
          if spec.open_questions != [] and (spec.status == "Agreed" or built != []),
            do: ["#{spec.name}.md has open questions (#{Enum.join(spec.open_questions, "; ")}): answer them before it is agreed or built"],
            else: []

        missing =
          if spec.status == "Agreed",
            do: for(id <- spec.examples, not Enum.any?(scenarios, &(&1.id == id)), do: "#{id} in #{spec.name}.md has no scenario"),
            else: []

        open ++ missing
      end)

    problems = problems ++ duplicate_problems ++ spec_problems
    assert problems == [], "Specs and scenarios disagree:\n" <> Enum.join(problems, "\n")
  end

  defp read_specs do
    folder = Path.join(repository_root(), @spec_folder)

    if File.dir?(folder) do
      folder
      |> File.ls!()
      |> Enum.filter(&String.ends_with?(&1, ".md"))
      |> Enum.sort()
      |> Enum.map(fn file ->
        text = File.read!(Path.join(folder, file))

        open =
          case String.split(text, "## Open questions", parts: 2) do
            [_, after_heading] -> for [_, q] <- Regex.scan(~r/^- \[ \] (.+)$/m, after_heading), do: String.trim(q)
            _ -> []
          end

        status =
          case Regex.run(~r/^Status:\s*(\w+)/m, text) do
            [_, status] -> status
            nil -> "Agreed"
          end

        %{
          name: Path.rootname(file),
          status: status,
          examples: for([_, id] <- Regex.scan(~r/^### Example ([A-Z][A-Z0-9]*-\d+):/m, text), do: id),
          open_questions: open
        }
      end)
    else
      []
    end
  end

  # Every scenario under the specs folder, as %{id, name, feature}, and the layout problems found on the way.
  defp scenarios(specs_root) do
    me = Path.basename(__ENV__.file)

    specs_root
    |> test_files()
    |> Enum.reduce({[], []}, fn path, {scenarios, problems} ->
      file = Path.relative_to(path, specs_root)

      if file == me do
        {scenarios, problems}
      else
        {found, more} = scenarios_in(path, file)
        {scenarios ++ found, problems ++ more}
      end
    end)
  end

  defp scenarios_in(path, file) do
    case Code.string_to_quoted(File.read!(path), file: path, emit_warnings: false) do
      {:error, reason} ->
        {[], ["#{file} cannot be read as Elixir (#{inspect(reason)})"]}

      {:ok, ast} ->
        feature =
          case Path.split(file) do
            [_only_the_file] -> nil
            [folder | _] -> kebab(folder)
          end

        ast
        |> tests_with_tags()
        |> Enum.reduce({[], []}, fn {name, line, ids}, {found, problems} ->
          where = "#{file}:#{line} test \"#{name}\""

          cond do
            feature == nil ->
              {found, problems ++ ["#{where} is a scenario outside a feature folder: move it into the folder of its spec"]}

            ids == [] ->
              {found, problems ++ ["#{where} carries no example id: add @tag example: \"<ID>\" from its spec"]}

            length(ids) > 1 ->
              {found, problems ++ ["#{where} carries #{length(ids)} example ids: one scenario proves one example"]}

            not (is_binary(hd(ids)) and Regex.match?(@example_id, hd(ids))) ->
              {found, problems ++ ["#{where} has example #{inspect(hd(ids))}, which is not an id like \"ORD-1\""]}

            true ->
              {found ++ [%{id: hd(ids), name: "#{file}:#{line}", feature: feature}], problems}
          end
        end)
    end
  end

  # Every `test` in source order with the `example:` values of the `@tag`s just before it.
  defp tests_with_tags(ast) do
    {_, {_pending, tests}} =
      Macro.prewalk(ast, {[], []}, fn
        {:@, _, [{:tag, _, [tags]}]} = node, {pending, tests} ->
          {node, {pending ++ example_tags(tags), tests}}

        {:test, meta, [name | _]} = node, {pending, tests} when is_list(meta) ->
          {node, {[], tests ++ [{test_name(name), meta[:line], pending}]}}

        node, acc ->
          {node, acc}
      end)

    tests
  end

  defp example_tags(tags) when is_list(tags), do: for({:example, id} <- tags, do: id)
  defp example_tags(_), do: []

  defp test_name(name) when is_binary(name), do: name
  defp test_name(name), do: Macro.to_string(name)

  # OrderCancellation, order_cancellation and order-cancellation are all order-cancellation.
  defp kebab(folder) do
    folder
    |> String.replace(~r/(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])/, "-")
    |> String.replace("_", "-")
    |> String.downcase()
  end

  defp test_files(dir) do
    dir
    |> File.ls!()
    |> Enum.sort()
    |> Enum.flat_map(fn entry ->
      path = Path.join(dir, entry)

      cond do
        String.starts_with?(entry, ".") -> []
        File.dir?(path) -> test_files(path)
        String.ends_with?(entry, "_test.exs") -> [path]
        true -> []
      end
    end)
  end

  defp repository_root do
    case System.get_env("SPEC_REPOSITORY_ROOT") do
      root when root not in [nil, ""] -> Path.expand(root)
      _ -> find_git(__DIR__)
    end
  end

  defp find_git(dir) do
    cond do
      File.exists?(Path.join(dir, ".git")) -> dir
      Path.dirname(dir) == dir -> flunk("no repository root above #{__DIR__}; set SPEC_REPOSITORY_ROOT")
      true -> find_git(Path.dirname(dir))
    end
  end
end
