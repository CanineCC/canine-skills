# Every exemption from a lint or compiler check is listed, with its ADR, and the list only shrinks.
#
# Credo skips one place with a comment, `# credo:disable-for-next-line Credo.Check.Refactor.Nesting` (or
# -for-this-file, -for-previous-line, -for-lines:<n>), and the compiler skips the undefined-function warning for a
# module with `@compile {:no_warn_undefined, Mod}`. Nothing reports either once it is no longer needed, and a Credo
# comment without a check name silences every check. This test closes that gap: it finds each of them in the `.ex` and
# `.exs` files under the repository root (skipping `deps`, `_build`, `node_modules` and hidden folders) and compares them
# with @list_file, one line per exemption:
#
#     lib/shop/legacy/import.ex: Credo.Check.Refactor.Nesting  # ADR-0009 the import mirrors the supplier's format
#     lib/shop/telemetry.ex: no_warn_undefined  # ADR-0011 OpenTelemetry is an optional dependency
#
# It fails when a file holds an exemption the list does not (a new, unlisted one), when the list holds a line no
# exemption matches any more (stale: delete it), when a Credo comment names no check, and when a line cannot be read or
# names no ADR.
#
# Copy this file to the application's test folder and `lint-exemptions.txt` to the repository root. The root is
# LINT_EXEMPTIONS_REPOSITORY_ROOT when set, else the nearest folder above this file holding `.git`.
defmodule LintExemptionsTest do
  use ExUnit.Case, async: true

  # The list, from the repository root.
  @list_file "lint-exemptions.txt"

  @skipped ~w(deps _build node_modules)
  @credo ~r/#\s*credo:disable-for-(?:this-file|next-line|previous-line|lines:-?\d+)(?:[ \t]+([^\s#]+))?/
  @no_warn ~r/@compile\b[^\n]*:no_warn_undefined\b/
  @entry ~r/^(?<path>[^:#\s]+\.exs?):\s*(?<what>[\w.]+)\s*#\s*(?<why>.*)$/

  test "every lint exemption is listed with its ADR, and every listed one still exists" do
    root = repository_root()
    {listed, problems} = read_list(root)

    {found, unnamed} =
      root
      |> elixir_files()
      |> Enum.reduce({%{}, []}, fn path, {found, unnamed} ->
        file = Path.relative_to(path, root)
        text = File.read!(path)

        credo =
          for [_ | check] <- Regex.scan(@credo, text) do
            case check do
              [name] when name != "" -> {:ok, name}
              _ -> :unnamed
            end
          end

        unnamed = unnamed ++ for(:unnamed <- credo, do: "#{file}: a credo:disable comment names no check, so it silences every check: name the one check")
        named = for({:ok, name} <- credo, do: name) ++ List.duplicate("no_warn_undefined", length(Regex.scan(@no_warn, text)))
        found = Enum.reduce(named, found, fn what, found -> Map.update(found, {file, what}, 1, &(&1 + 1)) end)
        {found, unnamed}
      end)

    counted =
      (Map.keys(found) ++ Map.keys(listed))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.flat_map(fn {file, what} = key ->
        has = Map.get(found, key, 0)
        allowed = Map.get(listed, key, 0)

        cond do
          has > allowed ->
            ["#{file}: #{what} is exempted #{has} time(s), #{@list_file} lists #{allowed}: fix the code, or ask the person " <>
               "and add a line '#{file}: #{what}  # ADR-<n> why'"]

          has < allowed ->
            ["#{file}: #{what} is listed #{allowed} time(s) in #{@list_file}, the code exempts it #{has}: delete the stale line"]

          true ->
            []
        end
      end)

    problems = problems ++ unnamed ++ counted
    assert problems == [], "Lint exemptions are not as listed:\n" <> Enum.join(problems, "\n")
  end

  defp read_list(root) do
    case File.read(Path.join(root, @list_file)) do
      {:error, _} ->
        {%{}, []}

      {:ok, text} ->
        text
        |> String.split("\n")
        |> Enum.with_index(1)
        |> Enum.map(fn {line, n} -> {String.trim(line), n} end)
        |> Enum.reject(fn {line, _} -> line == "" or String.starts_with?(line, "#") end)
        |> Enum.reduce({%{}, []}, fn {line, n}, {listed, problems} ->
          case Regex.named_captures(@entry, line) do
            nil ->
              {listed, problems ++ ["#{@list_file}:#{n}: '#{line}' is not '<path>: <Credo.Check.Name or no_warn_undefined>  # ADR-<n> why'"]}

            %{"path" => path, "what" => what, "why" => why} ->
              if Regex.match?(~r/ADR-\d+/, why),
                do: {Map.update(listed, {path, what}, 1, &(&1 + 1)), problems},
                else: {listed, problems ++ ["#{@list_file}:#{n}: '#{line}' names no ADR"]}
          end
        end)
    end
  end

  defp elixir_files(dir) do
    dir
    |> File.ls!()
    |> Enum.sort()
    |> Enum.flat_map(fn entry ->
      path = Path.join(dir, entry)

      cond do
        String.starts_with?(entry, ".") or entry in @skipped -> []
        File.dir?(path) -> elixir_files(path)
        Path.extname(entry) in [".ex", ".exs"] and path != __ENV__.file -> [path]
        true -> []
      end
    end)
  end

  defp repository_root do
    case System.get_env("LINT_EXEMPTIONS_REPOSITORY_ROOT") do
      root when root not in [nil, ""] -> Path.expand(root)
      _ -> find_git(__DIR__)
    end
  end

  defp find_git(dir) do
    cond do
      File.exists?(Path.join(dir, ".git")) -> dir
      Path.dirname(dir) == dir -> flunk("no repository root above #{__DIR__}; set LINT_EXEMPTIONS_REPOSITORY_ROOT")
      true -> find_git(Path.dirname(dir))
    end
  end
end
