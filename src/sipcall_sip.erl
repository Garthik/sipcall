%%%-------------------------------------------------------------------
%% @doc sipcall_sip – NkSIP service callbacks.
%% @end
%%%-------------------------------------------------------------------
-module(sipcall_sip).

-export([call/1]).

-export([sip_get_user_pass/4,
         sip_authorize/3,
         sip_route/5,
         sip_register/2,
         sip_invite/2]).

-include_lib("nkserver/include/nkserver_module.hrl").

%%====================================================================
%% Public API
%%====================================================================

-spec call(Uri :: term()) -> ok | {error, term()}.
call(Uri) ->
    lager:info("sipcall_sip: outbound INVITE to ~p~n", [Uri]),
    case nksip_uac:invite(sipcall_sip, Uri, [auto_2xx_ack, {meta, []}]) of
        {ok, _Code, _Meta} -> ok;
        {error, Reason}    -> {error, Reason}
    end.

%%====================================================================
%% NkSIP callbacks
%%====================================================================

sip_get_user_pass(_User, _Realm, _Req, _Call) ->
    <<>>.

sip_authorize(AuthList, _Req, _Call) ->
    case lists:member(dialog, AuthList) orelse
         lists:member(register, AuthList) of
        true  -> ok;
        false -> ok
    end.

sip_route(_Scheme, <<>>, <<"localhost">>, _Req, _Call) ->
    process;
sip_route(_Scheme, _User, _Domain, Req, _Call) ->
    case nksip_request:is_local_ruri(Req) of
        true  -> process;
        false -> proxy
    end.

sip_register(Req, _Call) ->
    {ok, [{from_user, FromUser}]} =
        nksip_request:get_metas([from_user], Req),
    lager:info("sipcall_sip: REGISTER from ~p~n", [FromUser]),
    {reply, nksip_registrar:request(Req)}.

sip_invite(Req, _Call) ->
    {ok, [{from_user, FromUser}]} =
        nksip_request:get_metas([from_user], Req),

    Contacts = nksip_sipmsg:get_meta(contacts, Req),
    lager:info("sipcall_sip: INVITE from ~p contact=~p~n", [FromUser, Contacts]),

    sipcall_storage:store_caller(FromUser, Contacts),

    case sipcall_storage:notify_pending(FromUser, Contacts) of
        ok ->
            lager:info("sipcall_sip: notified pending waiter for ~p~n",
                       [FromUser]);
        no_waiter ->
            lager:info("sipcall_sip: no pending waiter for ~p~n", [FromUser])
    end,

    {reply, {487, []}}.