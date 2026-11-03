# Run the checks from the command line

The same collection runs headless with Newman, Postman's CLI runner. You don't need to install it:
`smoke.sh` runs the pinned Docker image `postman/newman:6.1.3-alpine` on the host network, so it
reaches the `127.0.0.1` ports.

```bash
local/two-gate/gate.sh smoke          # same as local/two-gate/smoke.sh
```

It runs every folder except **9. Known issues** and prints each request with its tests, then a
summary. `requests` counts 173 collection requests plus the logins that the admin folder's
pre-request scripts send:

```text
┌─────────────────────────┬───────────────────┬──────────────────┐
│                         │          executed │           failed │
├─────────────────────────┼───────────────────┼──────────────────┤
│              iterations │                 1 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│                requests │               174 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│            test-scripts │               173 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│      prerequest-scripts │               201 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│              assertions │               307 │                0 │
├─────────────────────────┴───────────────────┴──────────────────┤
│ total run duration: 14.9s                                      │
└────────────────────────────────────────────────────────────────┘
```

The exit code is non-zero if any test fails, so you can use it in a script or CI job.

## Run only some folders

Pass top-level folder names, exactly as in the collection:

```bash
local/two-gate/smoke.sh "0. Health"
local/two-gate/smoke.sh "2a. G2G EU-EE -> EU-LV (AS4 via edelivery :27081)" \
                        "2b. G2G EU-LV -> EU-EE (AS4 via edelivery :28081)"
```

List the folder names:

```bash
python3 -c "import json; [print(f['name']) for f in json.load(open('local/two-gate/postman/eFTI-Gate-two-gate.postman_collection.json'))['item']]"
```

## Reading a failure

Newman prints each failure at the end with the request it belongs to:

```text
  #  failure         detail
 1.  AssertionError  status 200
                     expected response to have status code 200 but got 500
                     at assertion:0 in test-script
                     inside "2a. G2G EU-EE -> EU-LV (AS4 via edelivery :27081) / EE->LV FTI019 search TST-001"
```

Then look at the logs of the gate that answered:

```bash
local/two-gate/gate.sh logs ee edelivery          # Ctrl-C to stop following
docker logs --since 5m efti-lv-edelivery-1 2>&1 | grep -i error
```

[Troubleshooting](../reference/troubleshooting.md) lists the failures seen so far and what caused
them.

Next: [What to read next](./next-steps.md).
