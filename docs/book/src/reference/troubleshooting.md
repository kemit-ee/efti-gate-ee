# Troubleshooting

Start with `local/two-gate/gate.sh ps` and the logs of the service that answered:
`local/two-gate/gate.sh logs <ee|lv> <service>`.

## `gate.sh up` fails or hangs

| Symptom | Cause | Fix |
|---|---|---|
| `Bind for 127.0.0.1:27086 failed: port is already allocated` | another process uses the port | find it with `ss -ltnp \| grep 27086`; stop it or change the port in the env file |
| `liquibase-seed` is `Exited (1)` and ReSql never starts | the seed failed, e.g. a changed changeset that was already applied (checksum) | `gate.sh logs <gate> liquibase-seed`; then `gate.sh reset <gate> && gate.sh up <gate>` |
| the `registry` build fails | an entry is invalid: unknown key, id ≠ file name, expired or unparseable certificate | the build log names the file; a new keystore is usually the culprit ([certificates](../getting-started/certificates.md)) |
| edelivery restarts in a loop with no `partyId: …` log line | `own.p12` missing in the keystore folder, wrong `KEYSTORE_PASSWORD`, or alias ≠ gate id | check the folder and recreate the keystore with `-name <gate id>` |
| containers are killed (`Exited (137)`) | out of memory | free about 4 GB, or start one gate at a time: `gate.sh up ee` |

## AS4 between the gates fails

| Symptom | Cause | Fix |
|---|---|---|
| send API `500 … EBMS:0004 - XML_PARSE_FAIL`; receiver log `reason=XML_PARSE_FAIL` | the sender encrypted for an **old** certificate of the receiver | `gate.sh up` (both gates), so each registry has the other's current certificate |
| send API 500; receiver log `reason=SIG_CRYPTO_FAIL` | the receiver checks the signature against an **old** certificate of the sender | same: rebuild both gates |
| send API `400 Unknown party: EU-XX` | the party id is not in this gate's registry | check `curl 127.0.0.1:27080/gates.json` |
| send API `401` | missing or wrong `X-Internal-Service-Token` | use the token from [Ports and credentials](./ports-and-credentials.md) |
| connection refused or timeout to the peer | the peer's edelivery is down, or not on `efti-g2g` | `docker network inspect efti-g2g`; `gate.sh up` the other gate |

Find the reason code quickly:

```bash
docker logs --since 10m efti-ee-edelivery-1 2>&1 | grep -oE 'reason=[A-Z_]+' | sort | uniq -c
```

## Postman

| Symptom | Cause | Fix |
|---|---|---|
| every request: `Could not send request` / `ECONNREFUSED` | the stack isn't running, or the wrong environment is selected | `gate.sh ps`; select **eFTI two-gate (local)** |
| `{{ee_ruuter}}` appears in the URL | no environment selected | select **eFTI two-gate (local)** |
| a poll returns `x-poll-more: true` again | the peer hasn't answered yet | press Send again; the Runner retries by itself |
| a poll returns 400 | the search request before it didn't run, so `{{…_search_id}}` is empty | send the "… starts fan-out" request first |
| `ping` never returns | [known issue](./known-issues.md) | use curl for `ping` |
| `status/{datasetId}` without an id returns 502 `Data layer unavailable` | the route needs the path parameter | use the request as shipped |
| a full FTI004 upload returns 403 | the `GateID` in the XML is not the gate you sent it to | upload to the gate the UIL names |
| counts differ from this book | earlier uploads added rows | `gate.sh reset && gate.sh up` |
