%%%-------------------------------------------------------------------
%% @doc sipcall_api_handler – Cowboy HTTP handler.
%% @end
%%%-------------------------------------------------------------------
-module(sipcall_api_handler).

-export([init/3, handle/2, terminate/3]).

-define(WAIT_TIMEOUT_MS, 10000).

%%====================================================================
%% cowboy callbacks
%%====================================================================

init(_Transport, Req, _Opts) ->
    {ok, Req, #{}}.

handle(Req0, State) ->
    {Method, Req1} = cowboy_req:method(Req0),
    {Path,   Req2} = cowboy_req:path(Req1),
    lager:info("sipcall_api_handler: ~s ~s~n", [Method, Path]),
    {ok, Req3} = dispatch(Method, Path, Req2),
    {ok, Req3, State}.

terminate(_Reason, _Req, _State) ->
    ok.

%%====================================================================
%% Dispatch
%%====================================================================

dispatch(<<"GET">>, <<"/healthz">>, Req) ->
    json_reply(200, #{status => <<"ok">>}, Req);

dispatch(<<"GET">>, <<"/api/users">>, Req) ->
    Rows = sipcall_storage:all_callers(),
    Callers = [#{userid => UserId, uri => UriStr}
               || {UserId, UriStr} <- Rows],
    json_reply(200, #{callers => Callers}, Req);

dispatch(<<"DELETE">>, <<"/api/users/", _/binary>>, Req0) ->
    {UserId, Req1} = cowboy_req:binding(userid, Req0),
    case sipcall_storage:delete_caller(UserId) of
        ok        -> json_reply(200, #{status => <<"deleted">>,    userid => UserId}, Req1);
        not_found -> json_reply(404, #{error  => <<"not found">>,  userid => UserId}, Req1)
    end;

dispatch(<<"GET">>, <<"/api/call/", _/binary>>, Req0) ->
    {UserId, Req1} = cowboy_req:binding(userid, Req0),
    do_call(UserId, Req1);

dispatch(_Method, _Path, Req) ->
    json_reply(404, #{error => <<"not found">>}, Req).

%%====================================================================
%% Call logic
%%====================================================================

do_call(UserId, Req) ->
    case sipcall_storage:get_caller(UserId) of

        {ok, Uri} ->
            lager:info("sipcall_api_handler: user ~p found, dialing~n", [UserId]),
            place_call(UserId, Uri, Req);

        not_found ->
            lager:info("sipcall_api_handler: user ~p not found, "
                       "waiting ~p ms for incoming SIP call~n",
                       [UserId, ?WAIT_TIMEOUT_MS]),

            sipcall_storage:register_pending(UserId, self()),

            receive
                {sip_arrived, UriTerm} ->
                    lager:info("sipcall_api_handler: SIP arrived for ~p, dialing back~n",
                               [UserId]),
                    sipcall_storage:store_caller(UserId, UriTerm),
                    place_call(UserId, UriTerm, Req)
            after ?WAIT_TIMEOUT_MS ->
                sipcall_storage:cancel_pending(UserId),
                lager:warning("sipcall_api_handler: timeout waiting for ~p~n", [UserId]),
                json_reply(408,
                           #{error  => <<"timeout: no incoming SIP call received in 30 s">>,
                             userid => UserId,
                             hint   => <<"позвоните с Twinkle на sip:ANY@localhost:5060">>},
                           Req)
            end
    end.

place_call(UserId, Uri, Req) ->
    case sipcall_sip:call(Uri) of
        ok ->
            json_reply(200,
                       #{status => <<"call initiated">>,
                         userid => UserId},
                       Req);
        {error, Reason} ->
            ErrBin = iolist_to_binary(io_lib:format("~p", [Reason])),
            json_reply(500,
                       #{error  => ErrBin,
                         userid => UserId},
                       Req)
    end.

json_reply(Code, Body, Req) ->
    Json = jsx:encode(Body),
    cowboy_req:reply(
        Code,
        [{<<"content-type">>, <<"application/json; charset=utf-8">>}],
        Json,
        Req
    ).