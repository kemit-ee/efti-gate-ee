# Test it thoroughly

> **Goal:** you can prove, with one command, that every surface of the gate works — including the
> gate-to-gate AS4 round trip — and read the result.

## Run the whole suite

_(stage 2: `docker compose --env-file gates/g1.env run --rm newman`; expected 119 requests / 199
assertions / 0 failed; run it on both gates)_

## What "passing" proves

_(stage 2: which folders cover which surface; the G2G folder is the cross-gate round trip)_

## Run it on a schedule or on demand

_(stage 2: the test-scheduler service; on-demand trigger)_

## Test against a real deployment

_(stage 2: point the Postman environment base URLs at the real gate; which checks still apply)_

See also: [Postman collections](../reference/postman.md), [Mock and real services](../reference/mocks.md).
