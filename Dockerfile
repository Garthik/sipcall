FROM erlang:21

WORKDIR /app

COPY rebar.config ./

RUN rm -f rebar.lock _build

RUN rebar3 deps

COPY . .

RUN rebar3 compile

RUN mkdir -p log && chmod -R 777 priv log

EXPOSE 5060/udp
EXPOSE 5060/tcp
EXPOSE 8080/tcp

CMD ["rebar3", "shell", "--apps", "sipcall"]
