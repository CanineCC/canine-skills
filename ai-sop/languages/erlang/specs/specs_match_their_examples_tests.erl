%% The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly one
%% scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
%% scenarios while its spec still has open questions.
%%
%% A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
%% open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions".
%% A scenario is an EUnit test function (a name ending in _test, or _test_ for a generator: a scenario outline) in a
%% module under ?SCENARIO_FOLDER/<feature folder>/. Its name starts with its example id in lower case, the dash as an
%% underscore: ord_1_a_paid_order_cancelled_is_refunded_test proves ORD-1. The feature folder order_cancellation
%% (or OrderCancellation) belongs to docs/specs/order-cancellation.md.
%%
%% The same test holds the layout: a test function under ?SCENARIO_FOLDER whose name carries no example id, and a test
%% function in a module directly in ?SCENARIO_FOLDER rather than in a feature folder, fail it. Only this module is exempt.
%%
%% Copy this file into ?SCENARIO_FOLDER (test/specs, compiled with {extra_src_dirs, [{"test", [{recursive, true}]}]} in
%% the test profile) and set ?SPEC_FOLDER and ?SCENARIO_FOLDER. The root is SPEC_REPOSITORY_ROOT when set, else the
%% nearest folder above this file holding .git. Runs with the other tests (rebar3 eunit).
-module(specs_match_their_examples_tests).

-include_lib("eunit/include/eunit.hrl").

%% The spec folder, from the repository root.
-define(SPEC_FOLDER, "docs/specs").
%% The folder holding one folder per feature with its scenarios, from the repository root.
-define(SCENARIO_FOLDER, "test/specs").

every_agreed_example_has_one_scenario_and_every_scenario_an_example_test() ->
    Root = repository_root(),
    Specs = read_specs(Root),
    {Scenarios, LayoutProblems} = scenarios(Root),
    Ids = lists:usort([Id || #{id := Id} <- Scenarios]),
    PerId = lists:append([id_problems(Id, [S || S = #{id := I} <- Scenarios, I =:= Id], Specs) || Id <- Ids]),
    PerSpec = lists:append([spec_problems(Spec, Scenarios) || Spec <- Specs]),
    fail_on("Specs and scenarios disagree", LayoutProblems ++ PerId ++ PerSpec).

id_problems(Id, Group, Specs) ->
    Twice = case Group of
                [_, _ | _] ->
                    [io_lib:format("~ts is proved by ~b scenarios (~ts): one example, one scenario",
                                   [Id, length(Group), lists:join(", ", [N || #{name := N} <- Group])])];
                _ -> []
            end,
    Home = [N || #{name := N, examples := Examples} <- Specs, lists:member(Id, Examples)],
    Twice ++ lists:append(
               [case Home of
                    [] -> [io_lib:format("~ts proves ~ts, which no spec in ~ts holds", [Name, Id, ?SPEC_FOLDER])];
                    [H | _] when H =:= Feature -> [];
                    [H | _] -> [io_lib:format("~ts proves ~ts from ~ts.md, but sits in the feature folder for ~ts.md",
                                              [Name, Id, H, Feature])]
                end || #{name := Name, feature := Feature} <- Group]).

spec_problems(#{name := Name, status := Status, examples := Examples, open := Open}, Scenarios) ->
    Proved = [S || S = #{feature := F} <- Scenarios, F =:= Name],
    Questions = case Open =/= [] andalso (Status =:= "Agreed" orelse Proved =/= []) of
                    true -> [io_lib:format("~ts.md has open questions (~ts): answer them before it is agreed or built",
                                           [Name, lists:join("; ", Open)])];
                    false -> []
                end,
    Missing = case Status of
                  "Agreed" -> [io_lib:format("~ts in ~ts.md has no scenario", [Id, Name])
                               || Id <- Examples, not lists:any(fun(#{id := I}) -> I =:= Id end, Scenarios)];
                  _ -> []
              end,
    Questions ++ Missing.

%% The specs.

read_specs(Root) ->
    Folder = filename:join(Root, ?SPEC_FOLDER),
    [read_spec(Folder, File) || File <- lists:sort(filelib:wildcard("*.md", Folder))].

read_spec(Folder, File) ->
    {ok, Bin} = file:read_file(filename:join(Folder, File)),
    Text = unicode:characters_to_list(Bin),
    Open = case string:find(Text, "## Open questions") of
               nomatch -> [];
               After -> all(After, "^- \\[ \\] (.+)$")
           end,
    Status = case all(Text, "^Status:\\s*(\\w+)") of [S | _] -> S; [] -> "Agreed" end,
    #{name => filename:basename(File, ".md"), status => Status, open => [string:trim(Q) || Q <- Open],
      examples => all(Text, "^### Example ([A-Z][A-Z0-9]*-\\d+):")}.

all(Text, Pattern) ->
    case re:run(Text, Pattern, [unicode, multiline, global, {capture, all_but_first, list}]) of
        {match, Matches} -> [M || [M] <- Matches];
        nomatch -> []
    end.

%% The scenarios: every test function in an .erl file under the scenario folder.

scenarios(Root) ->
    Folder = filename:join(Root, ?SCENARIO_FOLDER),
    Files = lists:sort(filelib:wildcard("**/*.erl", Folder)),
    lists:foldl(fun(Rel, {Scenarios, Problems}) ->
                        {S, P} = file_scenarios(Folder, Rel),
                        {Scenarios ++ S, Problems ++ P}
                end, {[], []}, Files).

file_scenarios(Folder, Rel) ->
    {ok, Bin} = file:read_file(filename:join(Folder, Rel)),
    case erl_scan:string(unicode:characters_to_list(Bin)) of
        {error, _, _} ->
            {[], [io_lib:format("~ts cannot be read as Erlang, so its scenarios cannot be checked", [Rel])]};
        {ok, Tokens, _} ->
            Tests = lists:usort([atom_to_list(F) || F <- function_names(Tokens), is_test(atom_to_list(F))]),
            case filename:split(Rel) of
                [_File] when Rel =:= "specs_match_their_examples_tests.erl" -> {[], []};
                [_File] ->
                    {[], [io_lib:format("~ts:~ts is a scenario outside a feature folder: move it into the folder of "
                                        "its spec", [Rel, T]) || T <- Tests]};
                [Dir | _] ->
                    lists:foldl(fun(T, {S, P}) ->
                                        Name = Rel ++ ":" ++ T,
                                        case example_id(T) of
                                            none ->
                                                {S, P ++ [io_lib:format("~ts carries no example id: start its name with "
                                                                        "the id, ord_1_..._test for ORD-1", [Name])]};
                                            Id ->
                                                {S ++ [#{id => Id, name => Name, feature => kebab(Dir)}], P}
                                        end
                                end, {[], []}, Tests)
            end
    end.

%% The names of the functions defined in a module: the atom that starts a form, or a clause after ';', before '('.
function_names(Tokens) ->
    function_names([{dot, 0} | Tokens], []).

function_names([{dot, _}, {atom, _, Name}, {'(', _} | Rest], Acc) ->
    function_names(Rest, [Name | Acc]);
function_names([_ | Rest], Acc) ->
    function_names(Rest, Acc);
function_names([], Acc) ->
    lists:reverse(Acc).

is_test(Name) ->
    lists:suffix("_test", Name) orelse lists:suffix("_test_", Name).

example_id(Name) ->
    case re:run(Name, "^([a-z][a-z0-9]*)_(\\d+)_", [{capture, all_but_first, list}]) of
        {match, [Prefix, Number]} -> string:uppercase(Prefix) ++ "-" ++ Number;
        nomatch -> none
    end.

%% PayInAWeek, pay_in_a_week and pay-in-a-week are all pay-in-a-week; ImportCSVFile is import-csv-file.
kebab(Folder) ->
    Split = re:replace(Folder, "(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])", "-", [global, {return, list}]),
    string:lowercase(lists:flatten(string:replace(Split, "_", "-", all))).

repository_root() ->
    case os:getenv("SPEC_REPOSITORY_ROOT") of
        Set when is_list(Set), Set =/= "" -> Set;
        _ -> holding_git(filename:dirname(filename:absname(?FILE)))
    end.

holding_git(Dir) ->
    case filelib:is_file(filename:join(Dir, ".git")) of
        true -> Dir;
        false ->
            case filename:dirname(Dir) of
                Dir -> error("no repository root above the test's folder; set SPEC_REPOSITORY_ROOT");
                Up -> holding_git(Up)
            end
    end.

fail_on(_Header, []) -> ok;
fail_on(Header, Problems) ->
    io:format(user, "~n~ts:~n~ts~n", [Header, lists:join("\n", [lists:flatten(P) || P <- Problems])]),
    erlang:error({Header, length(Problems), "listed above"}).
