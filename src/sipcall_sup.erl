%%%-------------------------------------------------------------------
%% @doc sipcall top-level supervisor.
%% @end
%%%-------------------------------------------------------------------
-module(sipcall_sup).
-behaviour(supervisor).

-export([start_link/0, init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    lager:info("sipcall_sup: init~n"),

    StorageSpec = #{
        id       => sipcall_storage,
        start    => {sipcall_storage, start_link, []},
        restart  => permanent,
        shutdown => 5000,
        type     => worker,
        modules  => [sipcall_storage]
    },

    SipSpecs = nksip:get_sup_spec(sipcall_sip, #{
        sip_local_host => "127.0.0.1",
        plugins        => [nksip_registrar],
        sip_listen     => "sip:0.0.0.0:5060;transport=udp"
    }),

    HttpSpec = #{
        id       => sipcall_http,
        start    => {sipcall_http, start_link, []},
        restart  => permanent,
        shutdown => 5000,
        type     => worker,
        modules  => [sipcall_http]
    },

    SupFlags = #{
        strategy  => one_for_one,
        intensity => 10,
        period    => 60
    },

    {ok, {SupFlags, [StorageSpec, SipSpecs, HttpSpec]}}.
