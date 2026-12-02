%% Every exemption from a compiler, Dialyzer, xref or Elvis check is listed with its ADR, and the list only shrinks.
%%
%% None of these tools reports an exemption that no longer exempts anything: a -compile({nowarn_unused_function, ...}),
%% a -dialyzer({nowarn_function, ...}), an -ignore_xref(...) or an Elvis ignore => [Module] stays quietly after its
%% reason is gone. This test closes that gap. It finds every exemption in the repository and compares them with
%% ?LIST_FILE at the repository root, one line per exemption:
%%
%%   src/shop_legacy.erl: nowarn_unused_function  # ADR-0007 called only from the remote shell during migration
%%   src/shop_codec.erl: dialyzer  # ADR-0011 the generated decoder's specs are wider than its clauses
%%   src/shop_plugin.erl: ignore_xref  # ADR-0012 the callback module is named in configuration
%%   rebar.config: nowarn_export_all  # ADR-0013 test suites export every case
%%   elvis.config: elvis no_debug_call shop_console  # ADR-0014 the console module prints by design
%%
%% What counts, in the .erl and .hrl files under the root (skipping _build and folders starting with '.' or '_'):
%%   - each nowarn_* option of a -compile attribute, as that option (nowarn_unused_function);
%%   - each -dialyzer attribute that turns a warning off (nowarn_function, no_return, no_match, ...), as dialyzer;
%%   - each -ignore_xref attribute, as ignore_xref;
%% in rebar.config files: each nowarn_* option, each Dialyzer no_* warning option, and xref_ignores, as that name; in
%% elvis.config at the root: each module or file in an ignore list, as "elvis <rule> <module>" (a whole-config ignore as
%% "elvis * <module>").
%% It fails when a file holds an exemption more often than the list does (a new, unlisted exemption), when the list
%% holds a line no exemption matches any more (stale: delete it), and when a line cannot be read or names no ADR.
%%
%% Copy this file into the test folder of the application and ?LIST_FILE to the root. The root is
%% EXEMPTIONS_REPOSITORY_ROOT when set, else the nearest folder above this file holding .git. Runs with the other tests
%% (rebar3 eunit).
-module(warning_exemptions_are_listed_tests).

-include_lib("eunit/include/eunit.hrl").

%% The list, from the repository root.
-define(LIST_FILE, "warning-exemptions.txt").

-define(DIALYZER_OFF, [nowarn_function, no_behaviours, no_contracts, no_extra_return, no_fail_call, no_fun_app,
                       no_improper_lists, no_match, no_missing_calls, no_missing_return, no_opaque, no_opaque_union,
                       no_return, no_undefined_callbacks, no_underspecs, no_unknown, no_unused]).

every_exemption_is_listed_with_its_adr_and_every_listed_one_still_exists_test() ->
    Root = repository_root(),
    {Listed, ListProblems} = read_list(Root),
    {Found, ReadProblems} = found(Root),
    Keys = lists:usort(maps:keys(Listed) ++ maps:keys(Found)),
    Problems = lists:append([compare(Key, maps:get(Key, Found, 0), maps:get(Key, Listed, 0)) || Key <- Keys]),
    fail_on("Warning exemptions and their list disagree", ListProblems ++ ReadProblems ++ Problems).

compare({Path, Kind}, InSource, InList) when InSource > InList ->
    [io_lib:format("~ts holds the exemption ~ts ~b time(s) more than ~ts lists: remove the exemption and fix the "
                   "code, or, with the person's yes, add '~ts: ~ts  # ADR-nnnn why' per exemption",
                   [Path, Kind, InSource - InList, ?LIST_FILE, Path, Kind])];
compare({Path, Kind}, InSource, InList) when InList > InSource ->
    [io_lib:format("~ts lists '~ts: ~ts' ~b time(s) more than the code holds it: the exemption is gone, delete the "
                   "line so the list only shrinks", [?LIST_FILE, Path, Kind, InList - InSource])];
compare(_, _, _) ->
    [].

read_list(Root) ->
    case file:read_file(filename:join(Root, ?LIST_FILE)) of
        {error, _} -> {#{}, []};
        {ok, Bin} ->
            Lines = lists:zip(lists:seq(1, length(string:split(Bin, "\n", all))),
                              [string:trim(unicode:characters_to_list(L)) || L <- string:split(Bin, "\n", all)]),
            lists:foldl(fun list_line/2, {#{}, []}, [{N, L} || {N, L} <- Lines, L =/= "", hd(L) =/= $#])
    end.

list_line({N, Line}, {Listed, Problems}) ->
    case re:run(Line, "^([^:#\\s]+):\\s*([^#]*?)\\s*#\\s*(.*)$", [unicode, {capture, all_but_first, list}]) of
        nomatch ->
            {Listed, Problems ++ [io_lib:format("~ts:~b: '~ts' is not '<path>: <exemption>  # ADR-nnnn why'",
                                                [?LIST_FILE, N, Line])]};
        {match, [Path, Kind, Why]} ->
            case re:run(Why, "ADR-\\d+") of
                nomatch -> {Listed, Problems ++ [io_lib:format("~ts:~b: '~ts' names no ADR", [?LIST_FILE, N, Line])]};
                _ -> {maps:update_with({Path, Kind}, fun(C) -> C + 1 end, 1, Listed), Problems}
            end
    end.

%% The exemptions in the repository: #{{Path, Kind} => Count}.

found(Root) ->
    Sources = [{F, fun source_kinds/1} || F <- filelib:wildcard("**/*.{erl,hrl}", Root), kept(F)],
    Configs = [{F, fun config_kinds/1} || F <- filelib:wildcard("**/rebar.config", Root), kept(F)],
    {Found, Problems} =
        lists:foldl(fun({F, Kinds}, {Acc, P}) ->
                            case tokens(filename:join(Root, F)) of
                                {ok, Tokens} -> {count(F, Kinds(Tokens), Acc), P};
                                error -> {Acc, P ++ [io_lib:format("~ts cannot be read as Erlang, so its exemptions "
                                                                   "cannot be checked", [F])]}
                            end
                    end, {#{}, []}, Sources ++ Configs),
    {count("elvis.config", elvis_kinds(Root), Found), Problems}.

count(Path, Kinds, Acc) ->
    lists:foldl(fun(Kind, A) -> maps:update_with({Path, Kind}, fun(C) -> C + 1 end, 1, A) end, Acc, Kinds).

kept(Rel) ->
    not lists:any(fun(Part) -> hd(Part) =:= $. orelse hd(Part) =:= $_ end, tl(lists:reverse(filename:split(Rel)))).

tokens(File) ->
    {ok, Bin} = file:read_file(File),
    case erl_scan:string(unicode:characters_to_list(Bin)) of
        {ok, Tokens, _} -> {ok, Tokens};
        _ -> error
    end.

%% The kinds of exemption in each attribute of a source file.
source_kinds(Tokens) ->
    lists:append([attribute_kinds(Name, Rest) || [{'-', _}, {atom, _, Name} | Rest] <- forms(Tokens)]).

attribute_kinds(compile, Rest) ->
    [atom_to_list(A) || {atom, _, A} <- Rest, lists:prefix("nowarn_", atom_to_list(A))];
attribute_kinds(dialyzer, Rest) ->
    case [A || {atom, _, A} <- Rest, lists:member(A, ?DIALYZER_OFF)] of
        [] -> [];
        _ -> ["dialyzer"]
    end;
attribute_kinds(ignore_xref, _Rest) ->
    ["ignore_xref"];
attribute_kinds(_, _) ->
    [].

%% The kinds of exemption in a rebar.config.
config_kinds(Tokens) ->
    [atom_to_list(A) || {atom, _, A} <- Tokens,
                        lists:prefix("nowarn_", atom_to_list(A)) orelse A =:= xref_ignores
                            orelse (A =/= nowarn_function andalso lists:member(A, ?DIALYZER_OFF))].

forms(Tokens) -> forms(Tokens, [], []).
forms([], [], Acc) -> lists:reverse(Acc);
forms([], Form, Acc) -> lists:reverse([lists:reverse(Form) | Acc]);
forms([{dot, _} | Rest], Form, Acc) -> forms(Rest, [], [lists:reverse(Form) | Acc]);
forms([T | Rest], Form, Acc) -> forms(Rest, [T | Form], Acc).

%% The ignores in elvis.config at the root.
elvis_kinds(Root) ->
    case file:consult(filename:join(Root, "elvis.config")) of
        {ok, Terms} -> elvis_ignores(Terms, "*");
        {error, _} -> []
    end.

elvis_ignores({_Namespace, Rule, #{ignore := Ignored}}, _) when is_atom(Rule) ->
    ["elvis " ++ atom_to_list(Rule) ++ " " ++ name(I) || I <- Ignored];
elvis_ignores(#{} = Map, _) ->
    Own = case Map of
              #{ignore := Ignored} -> ["elvis * " ++ name(I) || I <- Ignored];
              _ -> []
          end,
    Own ++ elvis_ignores(maps:values(maps:without([ignore], Map)), "*");
elvis_ignores(Tuple, Rule) when is_tuple(Tuple) -> elvis_ignores(tuple_to_list(Tuple), Rule);
elvis_ignores(List, Rule) when is_list(List) -> lists:append([elvis_ignores(E, Rule) || E <- List]);
elvis_ignores(_, _) -> [].

name(A) when is_atom(A) -> atom_to_list(A);
name(Other) -> lists:flatten(io_lib:format("~0tp", [Other])).

repository_root() ->
    case os:getenv("EXEMPTIONS_REPOSITORY_ROOT") of
        Set when is_list(Set), Set =/= "" -> Set;
        _ -> holding_git(filename:dirname(filename:absname(?FILE)))
    end.

holding_git(Dir) ->
    case filelib:is_file(filename:join(Dir, ".git")) of
        true -> Dir;
        false ->
            case filename:dirname(Dir) of
                Dir -> error("no repository root above the test's folder; set EXEMPTIONS_REPOSITORY_ROOT");
                Up -> holding_git(Up)
            end
    end.

fail_on(_Header, []) -> ok;
fail_on(Header, Problems) ->
    io:format(user, "~n~ts:~n~ts~n", [Header, lists:join("\n", [lists:flatten(P) || P <- Problems])]),
    erlang:error({Header, length(Problems), "listed above"}).
