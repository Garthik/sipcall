%%%-------------------------------------------------------------------
%% @doc sipcall public API – application callback.
%% @end
%%%-------------------------------------------------------------------
-module(sipcall_app).
-behaviour(application).

-export([start/2, stop/1]).

start(_StartType, _StartArgs) ->
    lager:info("sipcall_app: starting~n"),
    sipcall_sup:start_link().

stop(_State) ->
    lager:info("sipcall_app: stopping~n"),
    ok.