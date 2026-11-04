# Create and exchange gate certificates

Gates trust each other through **AS4 certificates**. Every gate has:

- **its own key pair** in a PKCS#12 keystore, `own.p12`. Only this gate has it. edelivery loads it
  from `$KEYSTORE_DIR/own.p12`, with the password `KEYSTORE_PASSWORD` and the alias equal to the
  gate id (`OWN_GATE_ID`);
- **the public certificate of every peer gate**, in its registry: the `eDeliveryCert` of each
  gate entry.

The sender signs a message with its own key and encrypts it for the receiver's registered
certificate. The receiver decrypts it with its own key and checks the signature against the
sender's registered certificate. So "exchanging certificates" means **each gate's public certificate
goes into every other gate's registry**.

> The local gates run edelivery in `TURVIS_INTEGRATION_MODE=legacy`: edelivery holds the key itself.
> With Turvis the key moves into the Turvis service. The registry side stays the same.

The repository ships working keys for both local gates, so the network runs without this chapter.
Follow it to give a gate its own key, to add a gate, or to see what a broken exchange looks like
before you meet one for real.

## Where the local keys and certificates live

| Gate | Keystore folder (`GATE_CERTS_DIR`) | Registry entry | Subject, alias | Password |
|---|---|---|---|---|
| EU-EE | `code/certs/` | `local/network/EU-EE.yml` | `CN=EU-EE`, `EU-EE` | `changeit` |
| EU-LV | `local/certs/lv/` | `local/network/EU-LV.yml` | `CN=EU-LV`, `EU-LV` | `changeit` |

- **The keystore folder** holds `own.key` (private key), `own.crt` (public certificate) and `own.p12`
  (both, for edelivery). Compose mounts it read-only into the gate's edelivery as `/app/certs`.
  `.dockerignore` keeps both folders out of every image.
- **`local/network/`** holds the registry entry of every gate of the local network: id, country, AS4
  address and public certificate. Every gate's registry image is built from **all** of these files
  (`local/registry.Dockerfile`), so every gate knows every other gate's certificate. That is the
  exchange.

## The `keygen` service

One Compose service does both halves for a gate (in `local/`):

```bash
docker compose --env-file gates/lv.env run --rm keygen
```

1. If `GATE_CERTS_DIR` has no `own.p12`, it creates a new key pair and keystore. An existing key is
   kept.
2. It writes the gate's registry entry `network/<GATE_ID>.yml` from `own.crt`.

It runs in the `postgres:18` image, which ships the `openssl` CLI and is already pulled for the
databases. The commands are the same as `code/certs/generate.sh`, with a 3-year validity:

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out own.key
openssl req -new -x509 -key own.key -out own.crt -days 1095 -subj "/CN=$GATE_ID"
openssl pkcs12 -export -out own.p12 -inkey own.key -in own.crt -name "$GATE_ID" -passout pass:changeit
```

Rules edelivery and the registry build enforce:

- **The alias (`-name`) must be exactly the gate id.** Otherwise edelivery doesn't find its key.
- **The keystore password must match `KEYSTORE_PASSWORD`** (default `changeit`).
- **The certificate must be valid now.** The registry build *fails* on an expired or not-yet-valid
  `eDeliveryCert`, and edelivery refuses an invalid peer certificate.
- **edelivery runs as a non-root user**, so the files are made readable (`644`). The service gives
  them to `HOST_UID:HOST_GID` (default `1000:1000`); set both in the shell if your user id differs.

On a gate that already has a key it changes nothing but the entry:

```text
kept the existing key pair of EU-EE
wrote network/EU-EE.yml; run 'up -d --wait' on every gate to share it
subject=CN=EU-EE
serial=07EC29E39AB0B204F4BE1ADD2A6EDED0BB4CD524
notAfter=Aug 25 14:32:17 2027 GMT
```

## Rotate a gate's key: a worked example

This replaces EU-LV's key and shows what happens between the two halves of the exchange. All
commands in `local/`.

### Step 1: create the new key

Remove the old keystore, so `keygen` creates a new one:

```bash
rm certs/lv/own.key certs/lv/own.crt certs/lv/own.p12
docker compose --env-file gates/lv.env run --rm keygen
```

```text
created a new key pair for EU-LV in GATE_CERTS_DIR
wrote network/EU-LV.yml; run 'up -d --wait' on every gate to share it
subject=CN=EU-LV
serial=7B4E5776B412AEF8B2CA85BBCAB9672FF02FB4D7
notAfter=Nov  3 08:11:52 2029 GMT
```

### Step 2: update only EU-LV, and watch AS4 break

```bash
docker compose --env-file gates/lv.env up -d --wait
docker compose --env-file gates/lv.env up -d --wait --force-recreate edelivery
```

The first command rebuilds EU-LV's registry image (it is built on every `up`, so a change in
`network/` is picked up). The second restarts EU-LV's edelivery onto the new key: the keystore is a
mounted folder, so Compose doesn't see the change by itself. `--wait` matters: an edelivery that is
still starting answers nothing, and a test run started then fails.

EU-LV now signs and decrypts with the new key, but EU-EE's registry still holds the old EU-LV
certificate:

| Registry | Serial of EU-LV's certificate |
|---|---|
| `local/certs/lv/own.crt` (new) | `7B4E5776…` |
| EU-LV's registry | `7B4E5776…` |
| EU-EE's registry | `2A6DB0E1…` (old) |

AS4 breaks in **both** directions (send API, FTI019 sample):

```bash
curl -s -X POST http://127.0.0.1:27081/api/v1/send/EU-LV \
  -H 'Content-Type: text/xml' \
  -H 'X-Internal-Service-Token: dev-internal-service-token-change-me' \
  -H "X-Request-Id: $(cat /proc/sys/kernel/random/uuid)" \
  --data-binary @../code/xml-mapper/xsd/FTI019/sample.xml
```

| Direction | Answer | Why | Receiver's log |
|---|---|---|---|
| EE → LV | `500 … EBMS:0004 - XML_PARSE_FAIL` | EE encrypts for the *old* LV certificate; LV can't decrypt it | `reason=XML_PARSE_FAIL` |
| LV → EE | `500 … EBMS:0101 - SIG_CRYPTO_FAIL` | LV signs with the *new* key; EE checks it against the old certificate | `reason=SIG_CRYPTO_FAIL` |

```bash
docker logs --since 5m efti-ee-edelivery 2>&1 | grep -oE 'reason=[A-Z_]+' | sort | uniq -c
```

`XML_PARSE_FAIL` looks like a malformed message, but here it means the payload couldn't be
decrypted. When you see it right after a key change, suspect the certificates first.

### Step 3: complete the exchange

Give the other gate the new certificate. A plain `up` is enough; it rebuilds EU-EE's registry from
`network/` and restarts what depends on it:

```bash
docker compose --env-file gates/ee.env up -d --wait
```

EU-EE's registry now serves serial `7B4E5776…` too, and AS4 works again both ways (`200`, an
`FTI021SearchIdentifierResponse`). With more gates, run the same `up` on every gate.

### Step 4: verify

1. **edelivery logs the key it loaded at startup.** The serial is printed in decimal; compare it with
   the certificate's (hexadecimal):

   ```bash
   docker logs efti-lv-edelivery 2>&1 | grep -oE 'SerialNumber: [0-9]+' | tail -1
   openssl x509 -in certs/lv/own.crt -noout -serial
   ```

   Convert one to the other, e.g. `echo "ibase=16; 7B4E5776B412AEF8B2CA85BBCAB9672FF02FB4D7" | bc`.

2. **Every gate's registry serves the new certificate.** The registry serves ids in lower case:

   ```bash
   curl -s http://127.0.0.1:27080/gates/eu-lv.json
   ```

3. **Both gates pass their tests** ([chapter 6](./newman.md)):

   ```bash
   docker compose --env-file gates/ee.env run --rm newman
   docker compose --env-file gates/lv.env run --rm newman
   ```

   Folder **2. G2G -> peer gate** of each run is the AS4 round trip in that direction.

To go back to the committed key: `git checkout -- certs/lv network/EU-LV.yml`, then `up -d --wait` on
both gates and `up -d --wait --force-recreate edelivery` on EU-LV.

This sequence was run for the book; after step 3 both gates passed 199 of 199 assertions.

## Exchanging certificates with a real gate

Two deployed gates follow the same model, but the exchange is a coordination between two
operators, not a Compose service. This is what the repository documents (see
[`registry/README.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/registry/README.md) and the
runbook
[`docs/runbooks/certificate-expiry.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/docs/runbooks/certificate-expiry.md)):

1. **Create your gate's key pair and `own.p12`** with alias = `OWN_GATE_ID`. In production the
   keystore is a secret (SSM → ExternalSecret), never a file in the repository.
2. **Send only `own.crt`**, the public certificate, to the peer operator, out of band. Receive theirs.
3. **Add the peer to `registry/gates/<PEER-ID>.yml`:**

   ```yaml
   id: EU-LV                     # equals the file name
   countryCode: LV
   eDeliveryUrl: https://<peer AS4 access point>/services/msh
   eDeliveryCert: |
     -----BEGIN CERTIFICATE-----
     ...
     -----END CERTIFICATE-----
   tlsCert: |                    # optional: the peer's TLS certificate, if its HTTPS endpoint
     -----BEGIN CERTIFICATE-----  #   is not signed by a CA the JVM already trusts
     ...
     -----END CERTIFICATE-----
   status: ONLINE
   ```

   A gate without `eDeliveryCert` is left out of edelivery's party map. With Turvis,
   `allowedChainAnchors` switches that gate from pinning (the signer certificate must equal
   `eDeliveryCert`) to chain-of-trust against `registry/trust-anchors/<alias>.pem`.
4. **Keep your own entry current.** Update `eDeliveryCert` in `registry/gates/<OWN_GATE_ID>.yml`
   whenever your key changes.
5. **Build and deploy the `registry` image.** The build validates every entry and fails on a bad or
   expired certificate. Then restart edelivery, as the runbook does.
6. **Verify** with the serial-number check above. Then send one real request each way, e.g. an
   authority search that fans out.

**Rotating a key** works like steps 2 and 3 above. There is an unavoidable gap: until a peer has
your new certificate, messages between you fail exactly as in the table in step 2. So agree a
cutover time with every peer operator and switch together. The full procedure is in the runbook.

Next: [Verify with Postman](./postman.md).
