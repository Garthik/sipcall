%%%-------------------------------------------------------------------
%% @doc sipcall_storage – gen_server wrapping ETS + JSON persistence.
%% @end
%%%-------------------------------------------------------------------
-module(sipcall_storage).
-behaviour(gen_server).

-export([start_link/0,
         store_caller/2,
         get_caller/1,
         all_callers/0,
         delete_caller/1]).

-export([register_pending/2,
         notify_pending/2,
         cancel_pending/1]).

-export([init/1, handle_call/3, handle_cast/2,
         handle_info/2, terminate/2, code_change/3]).

-define(TABLE,     sipcall_callers).
-define(JSON_FILE, "priv/users.json").

%%====================================================================
%% Public API – callers
%%====================================================================

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-spec store_caller(UserId :: binary(), UriTerm :: term()) -> ok.
store_caller(UserId, UriTerm) ->
    gen_server:call(?MODULE, {store, UserId, UriTerm}).

-spec get_caller(UserId :: binary()) -> {ok, term()} | not_found.
get_caller(UserId) ->
    gen_server:call(?MODULE, {get, UserId}).

-spec all_callers() -> [{binary(), binary()}].
all_callers() ->
    gen_server:call(?MODULE, all).

-spec delete_caller(UserId :: binary()) -> ok | not_found.
delete_caller(UserId) ->
    gen_server:call(?MODULE, {delete, UserId}).

%%====================================================================
%% Public API – pending call requests
%%====================================================================

-spec register_pending(UserId :: binary(), WaiterPid :: pid()) -> ok.
register_pending(UserId, WaiterPid) ->
    gen_server:call(?MODULE, {register_pending, UserId, WaiterPid}).

-spec notify_pending(UserId :: binary(), UriTerm :: term()) -> ok | no_waiter.
notify_pending(UserId, UriTerm) ->
    gen_server:call(?MODULE, {notify_pending, UserId, UriTerm}).

-spec cancel_pending(UserId :: binary()) -> ok.
cancel_pending(UserId) ->
    gen_server:call(?MODULE, {cancel_pending, UserId}).

%%====================================================================
%% gen_server callbacks
%%====================================================================

init([]) ->
    lager:info("sipcall_storage: init, loading ~s~n", [?JSON_FILE]),
    ets:new(?TABLE, [named_table, set, public, {read_concurrency, true}]),
    load_from_json(),
    {ok, #{pending => #{}}}.

handle_call({store, UserId, UriTerm}, _From, State) ->
    UriStr = uri_to_binary(UriTerm),
    lager:info("sipcall_storage: store ~p uri=~s~n", [UserId, UriStr]),
    ets:insert(?TABLE, {UserId, UriStr, UriTerm}),
    persist_to_json(),
    {reply, ok, State};

handle_call({get, UserId}, _From, State) ->
    Reply = case ets:lookup(?TABLE, UserId) of
                [{UserId, _UriStr, UriTerm}] -> {ok, UriTerm};
                []                           -> not_found
            end,
    {reply, Reply, State};

handle_call(all, _From, State) ->
    Rows = [{UserId, UriStr}
            || {UserId, UriStr, _} <- ets:tab2list(?TABLE)],
    {reply, Rows, State};

handle_call({delete, UserId}, _From, State) ->
    Reply = case ets:lookup(?TABLE, UserId) of
                [] -> not_found;
                _  ->
                    ets:delete(?TABLE, UserId),
                    persist_to_json(),
                    ok
            end,
    {reply, Reply, State};


handle_call({register_pending, UserId, WaiterPid}, _From,
            #{pending := Pending} = State) ->
    lager:info("sipcall_storage: register pending waiter for ~p~n", [UserId]),
    NewPending = maps:put(UserId, WaiterPid, Pending),
    {reply, ok, State#{pending => NewPending}};

handle_call({notify_pending, UserId, UriTerm}, _From,
            #{pending := Pending} = State) ->
    case maps:find(UserId, Pending) of
        {ok, WaiterPid} ->
            lager:info("sipcall_storage: notify waiter ~p for user ~p~n",
                       [WaiterPid, UserId]),
            WaiterPid ! {sip_arrived, UriTerm},
            NewPending = maps:remove(UserId, Pending),
            {reply, ok, State#{pending => NewPending}};
        error ->
            {reply, no_waiter, State}
    end;

handle_call({cancel_pending, UserId}, _From,
            #{pending := Pending} = State) ->
    {reply, ok, State#{pending => maps:remove(UserId, Pending)}};

handle_call(_Req, _From, State) ->
    {reply, {error, unknown_request}, State}.

handle_cast(_Msg, State)   -> {noreply, State}.
handle_info(_Info, State)  -> {noreply, State}.
terminate(_Reason, _State) -> ok.
code_change(_OldVsn, State, _Extra) -> {ok, State}.

%%====================================================================
%% JSON persistence
%%====================================================================

load_from_json() ->
    case file:read_file(?JSON_FILE) of
        {ok, Binary} ->
            try
                Map     = jsx:decode(Binary, [return_maps]),
                Callers = maps:get(<<"callers">>, Map, []),
                lists:foreach(fun load_caller/1, Callers),
                lager:info("sipcall_storage: loaded ~p caller(s) from ~s~n",
                           [length(Callers), ?JSON_FILE])
            catch _:Err ->
                lager:warning("sipcall_storage: parse error ~s: ~p~n",
                              [?JSON_FILE, Err])
            end;
        {error, enoent} ->
            lager:info("sipcall_storage: ~s not found, starting empty~n",
                       [?JSON_FILE]),
            write_json([]);
        {error, Reason} ->
            lager:warning("sipcall_storage: cannot read ~s: ~p~n",
                          [?JSON_FILE, Reason])
    end.

load_caller(#{<<"userid">> := UserId, <<"uri">> := UriStr}) ->
    ets:insert(?TABLE, {UserId, UriStr, UriStr});
load_caller(Other) ->
    lager:warning("sipcall_storage: skipping bad entry: ~p~n", [Other]).

persist_to_json() ->
    Rows    = ets:tab2list(?TABLE),
    Callers = [#{<<"userid">> => UserId, <<"uri">> => UriStr}
               || {UserId, UriStr, _} <- Rows],
    write_json(Callers).

write_json(Callers) ->
    Json = jsx:encode(#{<<"callers">> => Callers}, [space, {indent, 4}]),
    case file:write_file(?JSON_FILE, Json) of
        ok ->
            lager:info("sipcall_storage: wrote ~p caller(s) to ~s~n",
                       [length(Callers), ?JSON_FILE]);
        {error, Reason} ->
            lager:error("sipcall_storage: write failed ~s: ~p~n",
                        [?JSON_FILE, Reason])
    end.

uri_to_binary(UriTerm) when is_binary(UriTerm) ->
    UriTerm;
uri_to_binary(UriTerm) ->
    try
        iolist_to_binary(nksip_unparse:uri(UriTerm))
    catch _:_ ->
        iolist_to_binary(io_lib:format("~p", [UriTerm]))
    end.