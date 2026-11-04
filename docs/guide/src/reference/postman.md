# Postman collections

> **Goal:** you can import the collection for your role, point it at a gate, and run the example
> requests.

There is one collection per connecting party, plus one shared environment. They live in
`docs/guide/postman/`.

| File | For | Covers |
|---|---|---|
| `CA.postman_collection.json` | competent authority | the X-Road provider requests and the developer-mock equivalents |
| `Platform.postman_collection.json` | freight platform | _(in the full patch)_ |
| `PeerGate.postman_collection.json` | peer gate | _(in the full patch)_ |
| `guide-local.postman_environment.json` | all | base URLs + sample ids for the local test stack |

## Import and run

1. In Postman, **Import** the collection file and the environment file.
2. Select the environment **eFTI Gate — local (G1)** (top-right).
3. Open a request and **Send**. `X-Road-Id` / `X-Request-Id` are filled automatically by a
   collection pre-request script.

## Point it at a real deployment

The environment holds the base URLs as variables (`xroad`, `ruuter`, `devmock`, …) and the sample
`client_*` ids and dataset ids. To test a real gate, edit the environment: set `xroad` to your
Security Server route and the `client_*` values to your own X-Road client ids. Everything else stays
the same.

> Run from the command line instead? See [Test it thoroughly](../deploy/test.md).
