%% Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in ?ADR_FOLDER
%% and its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
%% heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an
%% ADR whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an
%% adopted ADR kept in its own format, under "## <its file name>" in the register ?REGISTER in the ADR folder, of the form
%% - `kind`: `path` ..., and fails when there are none, a kind is unknown, a path does not exist (path:line and
%% path#Name are read as path), or a review-only line gives no reason. README.md, template* and the register are not
%% ADRs. Proposed and superseded decisions are not checked.
%%
%% Copy this file into the test folder of the application and set ?ADR_FOLDER. The root is ADR_REPOSITORY_ROOT when set,
%% else the nearest folder above this file holding .git. Runs with the other tests (rebar3 eunit).
-module(adrs_are_enforced_tests).

-include_lib("eunit/include/eunit.hrl").

%% The ADR folder, from the repository root.
-define(ADR_FOLDER, "docs/adr").
%% The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines.
-define(REGISTER, "enforced-by.md").

-define(KINDS, ["compile", "analyzer", "architecture-test", "behaviour-test", "review-only"]).

every_accepted_decision_names_an_enforcement_that_exists_test() ->
    Root = repository_root(),
    Folder = filename:join(Root, ?ADR_FOLDER),
    filelib:is_dir(Folder) orelse
        fail_on("No ADR folder", [io_lib:format("no ADR folder at ~ts: set ADR_FOLDER at the top of this test",
                                                [?ADR_FOLDER])]),
    Register = case file:read_file(filename:join(Folder, ?REGISTER)) of
                   {ok, R} -> unicode:characters_to_list(R);
                   {error, _} -> ""
               end,
    Adrs = [F || F <- lists:sort(filelib:wildcard("*.md", Folder)),
                 F =/= ?REGISTER, string:lowercase(F) =/= "readme.md",
                 not lists:prefix("template", string:lowercase(F))],
    Problems = lists:append([problems(Root, Folder, Name, Register) || Name <- Adrs]),
    fail_on("Decisions without a working enforcement", Problems).

problems(Root, Folder, Name, Register) ->
    {ok, Bin} = file:read_file(filename:join(Folder, Name)),
    Text = unicode:characters_to_list(Bin),
    case status_of(Text) of
        none ->
            [io_lib:format("~ts: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)", [Name])];
        Status ->
            case lists:prefix("accepted", Status) of
                false -> [];
                true ->
                    Lines = case section(Text, "Enforced by") of
                                [] -> section(Register, "\\Q" ++ Name ++ "\\E");
                                Own -> Own
                            end,
                    case Lines of
                        [] -> [io_lib:format("~ts: accepted, but no line under '## Enforced by'", [Name])];
                        _ -> lists:append([line_problems(Root, Name, L) || L <- Lines])
                    end
            end
    end.

line_problems(Root, Name, Line) ->
    case re:run(Line, "^- `([a-z-]+)`:\\s*(.*)$", [unicode, {capture, all_but_first, list}]) of
        nomatch ->
            [io_lib:format("~ts: '~ts' is not '- `kind`: `path` ...'", [Name, Line])];
        {match, [Kind, Rest0]} ->
            Rest = string:trim(Rest0),
            case {lists:member(Kind, ?KINDS), Kind} of
                {false, _} ->
                    [io_lib:format("~ts: unknown kind '~ts' (one of ~ts)", [Name, Kind, lists:join(", ", ?KINDS)])];
                {true, "review-only"} ->
                    case length(Rest) < 20 orelse string:find(string:lowercase(Rest), "not yet enforced") =/= nomatch of
                        true -> [io_lib:format("~ts: review-only needs the reason no check can decide it and what a "
                                               "reviewer looks for", [Name])];
                        false -> []
                    end;
                {true, _} ->
                    case re:run(Rest, "^`([^`]+)`", [unicode, {capture, all_but_first, list}]) of
                        nomatch ->
                            [io_lib:format("~ts: '~ts' names no file or setting in backticks", [Name, Kind])];
                        {match, [Path]} ->
                            File = re:replace(Path, "[:#].*$", "", [unicode, {return, list}]),
                            case filelib:is_file(filename:join(Root, File)) of
                                true -> [];
                                false -> [io_lib:format("~ts: '~ts' names ~ts, which does not exist", [Name, Kind, File])]
                            end
                    end
            end
    end.

%% The "- " lines under the level-2 heading whose text matches Heading (a regular expression).
section(Text, Heading) ->
    case re:run(Text, "^## " ++ Heading ++ "\\s*$(.*?)(?=^## |\\z)",
                [unicode, multiline, dotall, {capture, all_but_first, list}]) of
        nomatch -> [];
        {match, [Body]} ->
            [L || Raw <- string:split(Body, "\n", all), L <- [string:trim(Raw, trailing)], lists:prefix("- ", L)]
    end.

%% The status in any common form, lower-cased, or none when none can be read.
status_of(Text) ->
    Forms = ["^\\*{0,2}Status:?\\*{0,2}:?\\s*\\*{0,2}([A-Za-z]+)",          % Status: X, **Status:** X, **Status**: X
             "^#{2,3}\\s*Status\\s*$\\s*^\\s*\\*{0,2}([A-Za-z]+)",          % ## Status, then the value on its own line
             "\\A---\\s*$.*?^status:\\s*\"?([A-Za-z]+)",                     % front matter
             "^\\|\\s*\\*{0,2}Status\\*{0,2}\\s*\\|\\s*\\*{0,2}([A-Za-z]+)"],  % a table row: | **Status** | Accepted |
    first_status(Text, Forms).

first_status(_Text, []) -> none;
first_status(Text, [Form | Rest]) ->
    case re:run(Text, Form, [unicode, multiline, dotall, caseless, {capture, all_but_first, list}]) of
        {match, [S]} -> string:lowercase(S);
        nomatch -> first_status(Text, Rest)
    end.

repository_root() ->
    case os:getenv("ADR_REPOSITORY_ROOT") of
        Set when is_list(Set), Set =/= "" -> Set;
        _ -> holding_git(filename:dirname(filename:absname(?FILE)))
    end.

holding_git(Dir) ->
    case filelib:is_file(filename:join(Dir, ".git")) of
        true -> Dir;
        false ->
            case filename:dirname(Dir) of
                Dir -> error("no repository root above the test's folder; set ADR_REPOSITORY_ROOT");
                Up -> holding_git(Up)
            end
    end.

fail_on(_Header, []) -> ok;
fail_on(Header, Problems) ->
    io:format(user, "~n~ts:~n~ts~n", [Header, lists:join("\n", [lists:flatten(P) || P <- Problems])]),
    erlang:error({Header, length(Problems), "listed above"}).
