-module(hb_test_cache).
-export([request/2]).

-define(CACHE_DIR, "/tmp/hb_test_cache/").

request(Args, Opts) ->
    #{method := Method, peer := Peer, path := Path} = Args,
    case is_cacheable(Method, Peer) of
        false ->
            hb_http_client:request(Args, Opts#{http_client => gun});
        true ->
            Key = cache_key(Path),
            case read_cache(Key) of
                {ok, Response} ->
                    io:put_chars(standard_error,
                        io_lib:format("[cache] HIT ~s~s~n", [Peer, Path])),
                    Response;
                miss ->
                    Response = hb_http_client:request(Args, Opts#{http_client => gun}),
                    maybe_write_cache(Key, Response),
                    Response
            end
    end.

is_cacheable(Method, Peer) ->
    is_get(Method) andalso is_external(Peer).

is_get(<<"GET">>) -> true;
is_get(<<"get">>) -> true;
is_get(get) -> true;
is_get(_) -> false.

is_external(<<"http://localhost", _/binary>>) -> false;
is_external(<<"http://127.0.0.1", _/binary>>) -> false;
is_external("http://localhost" ++ _) -> false;
is_external("http://127.0.0.1" ++ _) -> false;
is_external(_) -> true.

cache_key(Path) ->
    Hash = crypto:hash(sha256, to_bin(Path)),
    lists:flatten([io_lib:format("~2.16.0b", [B]) || <<B>> <= Hash]).

to_bin(B) when is_binary(B) -> B;
to_bin(L) when is_list(L) -> list_to_binary(L).

read_cache(Key) ->
    case file:read_file(cache_path(Key)) of
        {ok, Data} ->
            try {ok, binary_to_term(Data)}
            catch _:_ -> miss
            end;
        {error, _} -> miss
    end.

maybe_write_cache(Key, {ok, Status, _, _} = Response) when Status < 400 ->
    Path = cache_path(Key),
    filelib:ensure_dir(Path),
    file:write_file(Path, term_to_binary(Response));
maybe_write_cache(_, _) ->
    ok.

cache_path(Key) ->
    ?CACHE_DIR ++ Key ++ ".bin".
