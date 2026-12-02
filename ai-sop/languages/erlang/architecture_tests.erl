%% The architecture decisions as a test: "code under path P (or in module M) must not call X". The decisions are lines
%% in architecture-rules.txt at the repository root, each naming its ADR after '#':
%%
%%   forbid path:apps/shop_domain/ -> shop_store            # ADR-0002 the domain knows nothing of storage
%%   forbid module:shop_order* -> epgsql*                    # ADR-0002 the domain knows nothing of storage
%%   forbid path:apps/ -> erlang:system_time                 # ADR-0007 time comes from the clock module
%%
%% path: matches source files by their path from the repository root; module: by the name of the module the code is
%% compiled into (a trailing * matches every module starting with what comes before it). The right-hand side is a
%% module (every function of it), module:function (every arity), module:function/arity, or a prefix ending in *
%% (epgsql* is every module whose name starts with epgsql). A use is a call written with the module's name
%% (shop_store:save(Order)), a fun reference (fun shop_store:save/1), a call to an imported function, and a call to an
%% auto-imported built-in (system_time(second) is erlang:system_time/1). A call through a variable or apply/3 is not
%% seen. Test modules count.
%%
%% A breach is reported with its file and line:
%%
%%   ARCH001 apps/shop_domain/src/order.erl:12 must not use shop_store (ADR-0002 ...; rule 'forbid path:apps/shop_domain/ -> shop_store'), calls shop_store:save/1
%%
%% Today's known breaches are lines in architecture-exceptions.txt, one per file and target, the target written as in
%% the rule (apps/shop_domain/src/order.erl -> shop_store). An exception covers that target in that file only: another
%% target used by that file, or the same target in another file, still fails. An exception that matches nothing any
%% more is ARCH002, so the list can only shrink. A line that cannot be read, a rule that names no ADR, or a module
%% compiled without debug_info is ARCH003.
%%
%% The code is read from the compiled modules on the code path (rebar3 eunit compiles them, with debug_info by default)
%% whose source lies under the repository root, outside _build and folders starting with '.'. Copy this file into the
%% test folder of the application (an umbrella: of one application); it uses OTP only and runs with the other tests
%% (rebar3 eunit). The root is ARCHITECTURE_REPOSITORY_ROOT when set, else the nearest folder above this file holding
%% .git.
-module(architecture_tests).

-include_lib("eunit/include/eunit.hrl").

-define(RULES_FILE, "architecture-rules.txt").
-define(EXCEPTIONS_FILE, "architecture-exceptions.txt").

every_module_keeps_the_architecture_decisions_test_() ->
    {timeout, 600, fun check/0}.

check() ->
    Root = repository_root(),
    {Rules, RuleProblems} = read_rules(Root),
    {Exceptions, ExceptionProblems} = read_exceptions(Root),
    {Uses, ReadProblems} = uses(Root),
    Breaches = lists:usort([{File, Line, Rule, Call}
                            || {Module, File, Line, Call} <- Uses,
                               Rule <- Rules,
                               applies(Rule, Module, File),
                               targets(Rule, Call)]),
    Excepted = fun(File, #{target := Target}) -> lists:member({File, Target}, Exceptions) end,
    New = [breach(B) || B = {File, _, Rule, _} <- Breaches, not Excepted(File, Rule)],
    Used = lists:usort([{File, Target} || {File, _, #{target := Target}, _} <- Breaches]),
    Stale = [io_lib:format("ARCH002 The exception '~ts -> ~ts' matches nothing any more: remove it from ~ts so the "
                           "list only shrinks", [File, Target, ?EXCEPTIONS_FILE])
             || {File, Target} <- Exceptions, not lists:member({File, Target}, Used)],
    fail_on("Architecture decisions broken", RuleProblems ++ ExceptionProblems ++ ReadProblems ++ New ++ Stale).

breach({File, Line, #{target := Target, adr := Adr, text := Text}, {M, F, A}}) ->
    io_lib:format("ARCH001 ~ts:~b must not use ~ts (~ts; rule '~ts'), calls ~ts:~ts/~b. Fix the dependency; do not add "
                  "an exception to make the test pass.", [File, Line, Target, Adr, Text, atom_to_list(M),
                                                           atom_to_list(F), A]).

%% The rules and the exceptions.

read_rules(Root) ->
    case file:read_file(filename:join(Root, ?RULES_FILE)) of
        {error, _} ->
            {[], [io_lib:format("ARCH003 no ~ts at the repository root ~ts", [?RULES_FILE, Root])]};
        {ok, Bin} ->
            lists:foldr(fun rule/2, {[], []}, lines(Bin))
    end.

rule(Line, {Rules, Problems}) ->
    case re:run(Line, "^forbid\\s+(path|module):(\\S+)\\s+->\\s+(\\S+)\\s*(?:#\\s*(.*))?$",
                [unicode, {capture, all_but_first, list}]) of
        nomatch ->
            {Rules, [io_lib:format("ARCH003 '~ts' is not a rule: write 'forbid path:<folder/> -> <module>  # ADR-<n> "
                                   "<why>' or 'forbid module:<module or prefix*> -> ...'", [Line]) | Problems]};
        {match, [Kind, From, Target | Comment]} ->
            Adr = case Comment of [C] -> string:trim(C); [] -> "" end,
            case re:run(Adr, "ADR-\\d+") of
                nomatch ->
                    {Rules, [io_lib:format("ARCH003 '~ts' names no ADR after '#': every rule says which decision it "
                                           "enforces", [Line]) | Problems]};
                _ ->
                    Text = io_lib:format("forbid ~ts:~ts -> ~ts", [Kind, From, Target]),
                    {[#{by => Kind, from => From, target => Target, adr => Adr, text => lists:flatten(Text)} | Rules],
                     Problems}
            end
    end.

read_exceptions(Root) ->
    case file:read_file(filename:join(Root, ?EXCEPTIONS_FILE)) of
        {error, _} -> {[], []};
        {ok, Bin} -> lists:foldr(fun exception/2, {[], []}, lines(Bin))
    end.

exception(Line, {Exceptions, Problems}) ->
    case re:run(Line, "^(\\S+)\\s+->\\s+(\\S+)$", [unicode, {capture, all_but_first, list}]) of
        {match, [File, Target]} ->
            {[{File, Target} | Exceptions], Problems};
        nomatch ->
            {Exceptions, [io_lib:format("ARCH003 '~ts' is not an exception: write '<file from the repository root> "
                                        "-> <target as written in the rule>'", [Line]) | Problems]}
    end.

%% The non-empty lines that are not comments.
lines(Bin) ->
    [L || Raw <- string:split(unicode:characters_to_list(Bin), "\n", all),
          L <- [string:trim(Raw)], L =/= "", hd(L) =/= $#].

applies(#{by := "path", from := From}, _Module, File) -> lists:prefix(From, File);
applies(#{by := "module", from := From}, Module, _File) -> name_matches(From, atom_to_list(Module)).

targets(#{target := Target}, {M, F, A}) ->
    case string:split(Target, ":") of
        [Mod] -> name_matches(Mod, atom_to_list(M));
        [Mod, FunArity] ->
            Mod =:= atom_to_list(M) andalso
                case string:split(FunArity, "/") of
                    [Fun] -> Fun =:= atom_to_list(F);
                    [Fun, Arity] -> Fun =:= atom_to_list(F) andalso Arity =:= integer_to_list(A)
                end
    end.

name_matches(Pattern, Name) ->
    case lists:reverse(Pattern) of
        [$* | Prefix] -> lists:prefix(lists:reverse(Prefix), Name);
        _ -> Pattern =:= Name
    end.

%% The calls in the compiled modules whose source is under the root: [{Module, File, Line, {M, F, A}}].

uses(Root) ->
    Beams = project_beams(Root),
    lists:foldl(fun({Module, Beam}, {Uses, Problems}) ->
                        case forms(Module, Beam) of
                            {ok, Forms} -> {calls(Module, Forms, Root) ++ Uses, Problems};
                            error ->
                                {Uses, [io_lib:format("ARCH003 ~ts was compiled without debug_info, so no rule can be "
                                                      "checked in it: keep debug_info in erl_opts", [Beam]) | Problems]}
                        end
                end, {[], []}, Beams).

project_beams(Root) ->
    Otp = realpath(code:root_dir()),
    Dirs = [D || D <- code:get_path(), filelib:is_dir(D), not lists:prefix(Otp ++ "/", realpath(D))],
    Found = [{Module, Beam}
             || Dir <- Dirs,
                Beam <- filelib:wildcard(filename:join(Dir, "*.beam")),
                {ok, {Module, [{compile_info, Info}]}} <- [beam_lib:chunks(Beam, [compile_info])],
                Source <- [proplists:get_value(source, Info)],
                Source =/= undefined,
                in_project(relative(realpath(Source), Root))],
    first_of_each_module(Found, #{}).

first_of_each_module([], _Seen) -> [];
first_of_each_module([{Module, Beam} | Rest], Seen) ->
    case maps:is_key(Module, Seen) of
        true -> first_of_each_module(Rest, Seen);
        false -> [{Module, Beam} | first_of_each_module(Rest, Seen#{Module => true})]
    end.

in_project(outside) -> false;
in_project(Rel) ->
    not lists:any(fun(Part) -> Part =:= "_build" orelse hd(Part) =:= $. end, filename:split(Rel)).

forms(Module, Beam) ->
    case beam_lib:chunks(Beam, [debug_info]) of
        {ok, {Module, [{debug_info, {debug_info_v1, Backend, Data}}]}} ->
            case catch Backend:debug_info(erlang_v1, Module, Data, []) of
                {ok, Forms} -> {ok, Forms};
                _ -> error
            end;
        _ -> error
    end.

calls(Module, Forms, Root) ->
    Defined = [{N, A} || {function, _, N, A, _} <- Forms],
    Imported = maps:from_list([{{F, A}, M} || {attribute, _, import, {M, FAs}} <- Forms, {F, A} <- FAs]),
    NoAutoImport = lists:append([FAs || {attribute, _, compile, Opts} <- Forms,
                                        {no_auto_import, FAs} <- lists:flatten([Opts])]),
    Resolve = fun(F, A) ->
                      case lists:member({F, A}, Defined) of
                          true -> local;
                          false ->
                              case maps:find({F, A}, Imported) of
                                  {ok, M} -> {M, F, A};
                                  error ->
                                      case erl_internal:bif(F, A) andalso not lists:member({F, A}, NoAutoImport) of
                                          true -> {erlang, F, A};
                                          false -> local
                                      end
                              end
                      end
              end,
    {Calls, _} = lists:foldl(fun({attribute, _, file, {File, _}}, {Acc, _}) -> {Acc, File};
                                (Form, {Acc, File}) -> {walk(Form, File, Resolve, Acc), File}
                             end, {[], ""}, Forms),
    [{Module, Rel, Line, Call} || {File, Line, Call} <- Calls,
                                  Rel <- [relative(realpath(File), Root)], in_project(Rel)].

walk({call, Anno, {remote, _, {atom, _, M}, {atom, _, F}}, Args}, File, Resolve, Acc) ->
    walk(Args, File, Resolve, [use(Anno, File, {M, F, length(Args)}) | Acc]);
walk({call, Anno, {atom, _, F}, Args}, File, Resolve, Acc) ->
    Acc1 = case Resolve(F, length(Args)) of
               local -> Acc;
               Call -> [use(Anno, File, Call) | Acc]
           end,
    walk(Args, File, Resolve, Acc1);
walk({'fun', Anno, {function, {atom, _, M}, {atom, _, F}, {integer, _, A}}}, File, _Resolve, Acc) ->
    [use(Anno, File, {M, F, A}) | Acc];
walk({'fun', Anno, {function, F, A}}, File, Resolve, Acc) when is_atom(F), is_integer(A) ->
    case Resolve(F, A) of
        local -> Acc;
        Call -> [use(Anno, File, Call) | Acc]
    end;
walk(Term, File, Resolve, Acc) when is_tuple(Term) ->
    walk(tuple_to_list(Term), File, Resolve, Acc);
walk([H | T], File, Resolve, Acc) ->
    walk(T, File, Resolve, walk(H, File, Resolve, Acc));
walk(_, _File, _Resolve, Acc) ->
    Acc.

use(Anno, File, Call) ->
    InFile = case erl_anno:file(Anno) of undefined -> File; F -> F end,
    {InFile, erl_anno:line(Anno), Call}.

%% Paths.

relative(Path, Root) ->
    case lists:prefix(Root ++ "/", Path) of
        true -> lists:nthtail(length(Root) + 1, Path);
        false -> outside
    end.

%% The path with every symbolic link resolved (rebar3 links _build/<profile>/lib/<app>/src to the source).
realpath(Path) -> resolve(filename:split(filename:absname(Path)), "/", 0).

resolve(_, _, 40) -> error(too_many_links);
resolve([], Acc, _) -> Acc;
resolve(["/" | Rest], _Acc, N) -> resolve(Rest, "/", N);
resolve(["." | Rest], Acc, N) -> resolve(Rest, Acc, N);
resolve([".." | Rest], Acc, N) -> resolve(Rest, filename:dirname(Acc), N);
resolve([Part | Rest], Acc, N) ->
    Next = filename:join(Acc, Part),
    case file:read_link(Next) of
        {ok, Target} -> resolve(filename:split(Target) ++ Rest, Acc, N + 1);
        {error, _} -> resolve(Rest, Next, N)
    end.

repository_root() ->
    case os:getenv("ARCHITECTURE_REPOSITORY_ROOT") of
        Set when is_list(Set), Set =/= "" -> realpath(Set);
        _ -> realpath(holding_git(filename:dirname(filename:absname(?FILE))))
    end.

holding_git(Dir) ->
    case filelib:is_file(filename:join(Dir, ".git")) of
        true -> Dir;
        false ->
            case filename:dirname(Dir) of
                Dir -> error("no repository root above the test's folder; set ARCHITECTURE_REPOSITORY_ROOT");
                Up -> holding_git(Up)
            end
    end.

fail_on(_Header, []) -> ok;
fail_on(Header, Problems) ->
    io:format(user, "~n~ts:~n~ts~n", [Header, lists:join("\n", [lists:flatten(P) || P <- Problems])]),
    erlang:error({Header, length(Problems), "listed above"}).
