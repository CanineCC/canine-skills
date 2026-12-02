# The architecture decisions as a test: "files under path P (or in module M) must not use X". The decisions are lines in
# `architecture-rules.txt` at the repository root, each naming its ADR after `#`:
#
#     forbid path:lib/shop/domain/ -> Shop.Repo           # ADR-0002 the domain knows nothing of how it is stored
#     forbid path:lib/shop/domain/ -> Ecto.Query          # ADR-0002 the domain knows nothing of how it is stored
#     forbid mod:ShopWeb -> System.cmd                    # ADR-0005 the web layer never starts processes
#     forbid path:lib/ -> DateTime.utc_now                # ADR-0007 time comes from the Clock
#
# `path:` matches files by their path from the repository root (`apps/shop/lib/shop/domain/` in an umbrella); `mod:` by
# the module the code sits in (the innermost `defmodule`, nested ones included). The right-hand side is a module
# (`Shop.Repo`, `:os` for an Erlang module) or a function of one (`DateTime.utc_now`, `:os.cmd`), and covers what is
# under it. A use is any reference in the source: a remote call or capture (`Repo.all(q)`, `&Repo.all/1`, a type in a
# `@spec`), a struct (`%Repo{}`), a module named as a value, and the `alias`, `import`, `require` and `use` that name it.
# Aliases (`as:` and `alias A.{B, C}` too), `__MODULE__` and nested `defmodule` names are expanded first, so `Repo.all`
# after `alias Shop.Repo` is `Shop.Repo.all`. A breach is reported as the longest name used (`Shop.Repo.all`, not the
# `alias Shop.Repo` before it) with its file and line:
# `ARCH001 lib/shop/domain/order.ex:12 must not use Shop.Repo.all (ADR-0002 ...)`.
#
# Today's known breaches are lines in `architecture-exceptions.txt`, one per file and name
# (`lib/shop/domain/order.ex -> Shop.Repo.all`). An exception covers that name, what is under it and the alias or import
# that leads to it, in that file only: another function, or the same function in another file, still fails. An exception
# that matches nothing any more is ARCH002, so the list can only shrink. A line that cannot be read, a rule that names no
# ADR, a file under a rule that cannot be parsed, or an exception for a rule's whole target is ARCH003.
#
# It reads source, not compiled code: a function reached through `import` is seen at the `import` line only, a module
# held in a variable or a module attribute and called through it (`@repo.all()`) is seen where it is named, and code a
# macro injects (`use Foo`) is seen as the `use` line. Forbid the module that hands a value out as well, or make the
# layer its own application without the dependency, which the compiler checks.
#
# Copy this file to the test folder of the application (in an umbrella, any one app's `test/`). It checks every `.ex`
# and `.exs` file under the repository root, skipping `deps`, `_build`, `node_modules` and hidden folders. The root is
# ARCHITECTURE_REPOSITORY_ROOT when set, else the nearest folder above this file holding `.git`.
defmodule ArchitectureTest do
  use ExUnit.Case, async: true

  @rules_file "architecture-rules.txt"
  @exceptions_file "architecture-exceptions.txt"
  @skipped ~w(deps _build node_modules)
  @directives [:alias, :import, :require, :use]

  test "every file keeps the architecture decisions" do
    root = repository_root()
    {rules, problems} = read_rules(root)
    {exceptions, problems} = read_exceptions(root, rules, problems)
    by_module? = Enum.any?(rules, & &1.by_module)

    {breaches, used, problems} =
      root
      |> elixir_files()
      |> Enum.reduce({%{}, MapSet.new(), problems}, fn path, {breaches, used, problems} ->
        file = Path.relative_to(path, root)

        if by_module? or Enum.any?(rules, &String.starts_with?(file, &1.from)) do
          case parse(path) do
            {:ok, ast} ->
              {breaches, used} = check(file, uses(ast), rules, exceptions, breaches, used)
              {breaches, used, problems}

            {:error, reason} ->
              {breaches, used,
               problems ++ ["ARCH003 #{file} cannot be read as Elixir (#{reason}), so no rule can be checked in it"]}
          end
        else
          {breaches, used, problems}
        end
      end)

    reported =
      for {{file, index}, items} <- Enum.sort(breaches),
          {item, line} <- Enum.sort(items),
          not Enum.any?(Map.keys(items), &(&1 != item and within?(&1, item))) do
        rule = Enum.at(rules, index)

        "ARCH001 #{file}:#{line} must not use #{dotted(item)} (#{rule.adr}; rule '#{rule.text}'). " <>
          "Fix the dependency; do not add an exception to make the build pass."
      end

    stale =
      for {e, i} <- Enum.with_index(exceptions), not MapSet.member?(used, i) do
        "ARCH002 The exception '#{e.text}' matches nothing any more: remove it from #{@exceptions_file} so the list only shrinks"
      end

    problems = problems ++ reported ++ stale
    assert problems == [], "Architecture decisions are broken:\n" <> Enum.join(problems, "\n")
  end

  defp check(file, found, rules, exceptions, breaches, used) do
    for {name, module, line} <- found,
        {rule, index} <- Enum.with_index(rules),
        covers?(rule, file, module) and within?(name, rule.target),
        reduce: {breaches, used} do
      {breaches, used} ->
        mine = exceptions |> Enum.with_index() |> Enum.filter(fn {e, _} -> e.file == file end)
        covering = for {e, i} <- mine, within?(name, e.item), do: i
        # the alias or import that brings an excepted name in, as `alias Shop.Repo` for `Shop.Repo.all`
        leading? = Enum.any?(mine, fn {e, _} -> within?(e.item, name) end)

        cond do
          covering != [] -> {breaches, Enum.into(covering, used)}
          leading? -> {breaches, used}
          true -> {Map.update(breaches, {file, index}, %{name => line}, &Map.put_new(&1, name, line)), used}
        end
    end
  end

  defp covers?(%{by_module: true, from: from}, _file, module), do: module != nil and within?(module, segments(from))
  defp covers?(%{from: from}, file, _module), do: String.starts_with?(file, from)

  # --- reading the source -------------------------------------------------------------------------------------------

  defp parse(path) do
    with {:ok, source} <- File.read(path),
         {:ok, ast} <- Code.string_to_quoted(source, file: path, emit_warnings: false) do
      {:ok, ast}
    else
      {:error, {meta, message, token}} when is_list(meta) ->
        {:error, "line #{meta[:line]}: #{inspect(message)} #{token}"}

      {:error, reason} ->
        {:error, inspect(reason)}
    end
  end

  # Every name used, as {segments, module the code sits in, line}.
  defp uses(ast) do
    {_env, found} = walk(ast, %{module: nil, aliases: %{}}, [])
    Enum.reverse(found)
  end

  defp walk({:__block__, _, exprs}, env, acc) when is_list(exprs) do
    Enum.reduce(exprs, {env, acc}, fn expr, {env, acc} -> walk(expr, env, acc) end)
  end

  defp walk({:defmodule, _meta, [{:__aliases__, _, [first | _] = segs} = name, body]}, env, acc) do
    {module, env_after} =
      cond do
        env.module != nil and is_atom(first) and not Map.has_key?(env.aliases, first) and first != :Elixir ->
          full = env.module ++ names(segs)
          {full, put_alias(env, first, env.module ++ [Atom.to_string(first)])}

        true ->
          {expand(name, env) || names(segs), env}
      end

    inner = %{env_after | module: module}
    {_, acc} = walk(body, inner, acc)
    {env_after, acc}
  end

  defp walk({directive, meta, [target | opts]}, env, acc) when directive in @directives do
    line = meta[:line]
    opts = List.flatten(opts)
    as = if Keyword.keyword?(opts), do: opts[:as]

    {env, acc} =
      case target do
        {{:., _, [base, :{}]}, _, children} ->
          prefix = expand(base, env)

          Enum.reduce(children, {env, acc}, fn child, {env, acc} ->
            full = prefix && child_name(child, prefix)

            if full do
              env = if directive == :alias, do: put_alias(env, last_atom(full), full), else: env
              {env, [{full, env.module, line} | acc]}
            else
              {env, acc}
            end
          end)

        _ ->
          case module_name(target, env) do
            nil ->
              walk(target, env, acc)

            full ->
              env =
                cond do
                  as != nil -> put_alias(env, last_atom(expand(as, %{env | aliases: %{}}) || []), full)
                  directive == :alias -> put_alias(env, last_atom(full), full)
                  true -> env
                end

              {env, [{full, env.module, line} | acc]}
          end
      end

    rest = if Keyword.keyword?(opts), do: Keyword.delete(opts, :as), else: opts
    {_, acc} = walk(rest, env, acc)
    {env, acc}
  end

  defp walk({{:., meta, [receiver, fun]}, call_meta, args}, env, acc) when is_atom(fun) and is_list(args) do
    case module_name(receiver, env) do
      nil ->
        {_, acc} = walk(receiver, env, acc)
        {_, acc} = walk(args, env, acc)
        {env, acc}

      module ->
        line = call_meta[:line] || meta[:line]
        {_, acc} = walk(args, env, [{module ++ [Atom.to_string(fun)], env.module, line} | acc])
        {env, acc}
    end
  end

  defp walk({:__aliases__, meta, _} = node, env, acc) do
    case expand(node, env) do
      nil -> {env, acc}
      name -> {env, [{name, env.module, meta[:line]} | acc]}
    end
  end

  defp walk({form, _meta, args}, env, acc) when is_list(args) do
    {_, acc} = if is_atom(form), do: {env, acc}, else: walk(form, env, acc)
    {_, acc} = walk(args, env, acc)
    {env, acc}
  end

  defp walk({left, right}, env, acc) do
    {_, acc} = walk(left, env, acc)
    {_, acc} = walk(right, env, acc)
    {env, acc}
  end

  defp walk(list, env, acc) when is_list(list) do
    acc = Enum.reduce(list, acc, fn item, acc -> elem(walk(item, env, acc), 1) end)
    {env, acc}
  end

  defp walk(_other, env, acc), do: {env, acc}

  # A module named directly: an alias, an Erlang module atom (`:os`), or `__MODULE__`.
  defp module_name({:__aliases__, _, _} = node, env), do: expand(node, env)
  defp module_name({:__MODULE__, _, ctx}, env) when is_atom(ctx), do: env.module
  defp module_name(atom, _env) when is_atom(atom) and atom not in [nil, true, false], do: atom_name(atom)
  defp module_name(_, _), do: nil

  defp atom_name(atom) do
    case Atom.to_string(atom) do
      "Elixir." <> rest -> String.split(rest, ".")
      erlang -> [":" <> erlang]
    end
  end

  defp expand({:__aliases__, _, [first | rest]}, env) do
    if Enum.all?(rest, &is_atom/1) do
      tail = Enum.map(rest, &Atom.to_string/1)

      case first do
        {:__MODULE__, _, ctx} when is_atom(ctx) -> env.module && env.module ++ tail
        :Elixir -> tail
        atom when is_atom(atom) -> Map.get(env.aliases, atom, [Atom.to_string(atom)]) ++ tail
        _ -> nil
      end
    end
  end

  defp expand(atom, _env) when is_atom(atom) and atom not in [nil, true, false], do: atom_name(atom)
  defp expand(_, _), do: nil

  defp child_name({:__aliases__, _, segs}, prefix) do
    if Enum.all?(segs, &is_atom/1), do: prefix ++ Enum.map(segs, &Atom.to_string/1)
  end

  defp child_name(_, _), do: nil

  defp names(segs), do: Enum.map(segs, &Atom.to_string/1)

  defp last_atom([]), do: nil
  defp last_atom(name), do: name |> List.last() |> String.to_atom()

  defp put_alias(env, nil, _), do: env
  defp put_alias(env, as, full), do: %{env | aliases: Map.put(env.aliases, as, full)}

  # --- the rules and exceptions -------------------------------------------------------------------------------------

  defp read_rules(root) do
    case File.read(Path.join(root, @rules_file)) do
      {:error, _} ->
        {[], ["ARCH003 no #{@rules_file} at the repository root #{root}"]}

      {:ok, text} ->
        text
        |> lines()
        |> Enum.reduce({[], []}, fn line, {rules, problems} ->
          case read_rule(line) do
            {:ok, rule} -> {rules ++ [rule], problems}
            {:error, problem} -> {rules, problems ++ [problem]}
          end
        end)
    end
  end

  defp read_rule(line) do
    unreadable =
      "ARCH003 '#{line}' is not a rule: write 'forbid path:<folder/> -> <Module or Module.function>  # ADR-<n> <why>' " <>
        "or 'forbid mod:<Module> -> ...'"

    case String.split(line, "#", parts: 2) do
      [rule, why] ->
        why = String.trim(why)

        cond do
          not String.contains?(String.upcase(why), "ADR") ->
            {:error, "ARCH003 '#{line}' names no ADR after '#': every rule says which decision it enforces"}

          true ->
            with ["forbid", scope, "->", target] <- String.split(rule),
                 [kind, from] when kind in ["path", "mod"] and from != "" <- String.split(scope, ":", parts: 2) do
              {:ok,
               %{by_module: kind == "mod", from: from, target: segments(target), adr: why, text: "#{scope} -> #{target}"}}
            else
              _ -> {:error, unreadable}
            end
        end

      [_] ->
        {:error, "ARCH003 '#{line}' names no ADR after '#': every rule says which decision it enforces"}
    end
  end

  defp read_exceptions(root, rules, problems) do
    case File.read(Path.join(root, @exceptions_file)) do
      {:error, _} ->
        {[], problems}

      {:ok, text} ->
        text
        |> lines()
        |> Enum.reduce({[], problems}, fn line, {exceptions, problems} ->
          entry = line |> String.split("#", parts: 2) |> hd()

          case String.split(entry) do
            [file, "->", item] ->
              item = segments(item)

              case Enum.find(rules, &within?(&1.target, item)) do
                nil ->
                  {exceptions ++ [%{file: file, item: item, text: line}], problems}

                rule ->
                  {exceptions,
                   problems ++
                     ["ARCH003 '#{line}' excepts all of #{dotted(rule.target)}: list each name the file uses, one line each"]}
              end

            _ ->
              {exceptions,
               problems ++
                 ["ARCH003 '#{line}' is not an exception: write '<file from the repository root> -> <name it uses>'"]}
          end
        end)
    end
  end

  defp lines(text) do
    text |> String.split("\n") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
  end

  # `Shop.Repo.all` is ["Shop", "Repo", "all"]; `:os.cmd` is [":os", "cmd"].
  defp segments(name), do: String.split(name, ".", trim: true)
  defp dotted(segments), do: Enum.join(segments, ".")

  defp within?(name, prefix), do: List.starts_with?(name, prefix)

  defp elixir_files(root) do
    root
    |> File.ls!()
    |> Enum.sort()
    |> Enum.flat_map(fn entry ->
      path = Path.join(root, entry)

      cond do
        String.starts_with?(entry, ".") or entry in @skipped -> []
        File.dir?(path) -> elixir_files(path)
        Path.extname(entry) in [".ex", ".exs"] -> [path]
        true -> []
      end
    end)
  end

  defp repository_root do
    case System.get_env("ARCHITECTURE_REPOSITORY_ROOT") do
      root when root not in [nil, ""] -> Path.expand(root)
      _ -> find_git(__DIR__)
    end
  end

  defp find_git(dir) do
    cond do
      File.exists?(Path.join(dir, ".git")) -> dir
      Path.dirname(dir) == dir -> flunk("no repository root above #{__DIR__}; set ARCHITECTURE_REPOSITORY_ROOT")
      true -> find_git(Path.dirname(dir))
    end
  end
end
