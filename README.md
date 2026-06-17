# sipcall

## Running with Docker

```bash
# Build image
docker build -t sipcall .

# Run
docker run --network host --rm -it sipcall
```

---

## HTTP API

### Health check
```
GET http://localhost:8080/healthz
{"status":"ok"}
```

### List stored callers
```
GET http://localhost:8080/api/callers
[{"userid":"3003","uri":"..."}]
```

### Call back a user
```
GET http://localhost:8080/api/call/3003
{"status":"call initiated","userid":"3003"}
{"error":"user not found","userid":"3003"}   # if no prior call received
```

---

## SIP workflow

1. Configure Twinkle with server `localhost:5060`, user `3003`.
2. Place a call from Twinkle, the server drops it with **487** and saves the Contact URI for user `3003`.
3. Issue `curl http://localhost:8080/api/call/3003` – the server places an outbound INVITE back to Twinkle.

---

## Local development (without Docker)

```bash
rebar3 shell --apps sipcall
```
