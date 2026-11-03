# Create and exchange gate certificates

Gates trust each other through **AS4 certificates**. Every gate has:

- **its own key pair** in a PKCS#12 keystore, `own.p12`. Only this gate has it. edelivery loads it
  from `$KEYSTORE_DIR/own.p12`, with the password `KEYSTORE_PASSWORD` and the alias equal to the
  gate id (`OWN_GATE_ID`);
- **the public certificate of every peer gate**, in its registry: the `eDeliveryCert` of
  `registry/gates/<peer>.yml`.

The sender signs a message with its own key and encrypts it for the receiver's registered
certificate. The receiver decrypts it with its own key and checks the signature against the
sender's registered certificate. So "exchanging certificates" means **each gate's public certificate
goes into the other gate's registry**.

> This stack runs edelivery in the default `TURVIS_INTEGRATION_MODE=legacy`: edelivery holds the key
> itself. With Turvis the key moves into the Turvis service. The registry side stays the same.

The repo ships working keys for both local gates, so the stack runs without this chapter. Follow it
to make your own keys, or to see what a broken exchange looks like before you meet one for real.

## Where the local keys live

| Gate | Keystore folder (`GATE_CERTS_DIR`) | Subject | Alias | Password |
|---|---|---|---|---|
| EU-EE | `code/certs/` | `CN=EU-EE` | `EU-EE` | `changeit` |
| EU-LV | `local/two-gate/certs/lv/` | `CN=EU-LV` | `EU-LV` | `changeit` |

Each folder holds `own.key` (private key), `own.crt` (public certificate) and `own.p12` (both, for
edelivery). Compose mounts the folder read-only into edelivery as `/app/certs`. `.dockerignore` keeps
both folders out of every image.

You never copy certificates into a registry by hand here. On every `gate.sh up`, `prepare.py`
reads both gates' `own.crt` and writes both of them into **both** gates' generated registries. That
is the exchange.

## Step 1: create a key pair and keystore

This replaces EU-LV's key; for EU-EE use `code/certs/` and `EU-EE`. These are the same commands as
`code/certs/generate.sh`:

```bash
cd local/two-gate/certs/lv
GATE=EU-LV
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out own.key
openssl req -new -x509 -key own.key -out own.crt -days 1095 -subj "/CN=$GATE"
openssl pkcs12 -export -out own.p12 -inkey own.key -in own.crt -name "$GATE" -passout pass:changeit
chmod 644 own.*        # edelivery runs as a non-root user and must be able to read the mount
cd -
```

Rules edelivery and the registry build enforce:

- **The alias (`-name`) must be exactly the gate id.** Otherwise edelivery doesn't find its key.
- **The keystore password must match `KEYSTORE_PASSWORD`** (default `changeit`).
- **The certificate must be valid now.** The registry build *fails* on an expired or not-yet-valid
  `eDeliveryCert`, and edelivery refuses an invalid peer certificate.

Check what you made:

```bash
openssl x509 -in local/two-gate/certs/lv/own.crt -noout -subject -serial -enddate
# subject=CN = EU-LV
# serial=2D9553597742FD092626FE8E7F75B74E1E769F22
# notAfter=Nov  2 13:52:01 2029 GMT
```

## Step 2: what a half-done exchange looks like

Restart **only** the gate whose key changed:

```bash
local/two-gate/gate.sh up lv
```

EU-LV now signs and decrypts with the new key, but EU-EE's registry still holds the old EU-LV
certificate. AS4 breaks in **both** directions:

```bash
curl -s -X POST http://127.0.0.1:27081/api/v1/send/EU-LV \
  -H 'Content-Type: text/xml' \
  -H 'X-Internal-Service-Token: dev-internal-service-token-change-me' \
  -H "X-Request-Id: $(cat /proc/sys/kernel/random/uuid)" \
  --data-binary @code/xml-mapper/xsd/FTI019/sample.xml
```

```json
{"detail":"eDelivery request failed with status 500: EBMS:0004 - XML_PARSE_FAIL", "status":500, ...}
```

| Direction | What happens | Where to see it |
|---|---|---|
| EE → LV | EE encrypts for the *old* LV certificate; LV can't decrypt it | caller: `500 … EBMS:0004 - XML_PARSE_FAIL`; LV edelivery log: `reason=XML_PARSE_FAIL` |
| LV → EE | LV signs with the *new* key; EE checks it against the old certificate | caller: 500; EE edelivery log: `reason=SIG_CRYPTO_FAIL` |

```bash
docker logs --since 5m efti-ee-edelivery-1 2>&1 | grep -oE 'reason=[A-Z_]+' | sort | uniq -c
```

`XML_PARSE_FAIL` looks like a malformed message, but here it means the payload couldn't be
decrypted. When you see it right after a key change, suspect the certificates first.

## Step 3: complete the exchange

Give the other gate the new certificate:

```bash
local/two-gate/gate.sh up ee      # or simply: local/two-gate/gate.sh up
```

`prepare.py` has already written the new EU-LV certificate into EU-EE's generated registry. `up ee`
rebuilds EU-EE's registry image from it and restarts EU-EE's edelivery.

## Step 4: verify

1. **Each edelivery logs the key it loaded at startup.** The serial is printed in decimal; compare
   it with the certificate's:

   ```bash
   docker logs efti-lv-edelivery-1 2>&1 | grep -oE 'partyId: [^,]+, KeyIdentifier/SKI: [^,]+, SerialNumber: [0-9]+' | tail -1
   python3 -c "print(int('$(openssl x509 -in local/two-gate/certs/lv/own.crt -noout -serial | cut -d= -f2)', 16))"
   ```

   Both lines must show the same number.

2. **The peer's registry serves the new certificate:**

   ```bash
   curl -s http://127.0.0.1:27080/gates/eu-lv.json | python3 -c "import json,sys; print(json.load(sys.stdin)['eDeliveryCert'])" \
     | openssl x509 -noout -serial
   ```

   The registry serves ids in lower case: `/gates/eu-lv.json`.

3. **AS4 works both ways again.** Run the G2G folders of the collection:

   ```bash
   local/two-gate/smoke.sh "2a. G2G EU-EE -> EU-LV (AS4 via edelivery :27081)" \
                           "2b. G2G EU-LV -> EU-EE (AS4 via edelivery :28081)"
   ```

   All six AS4 requests (FTI019, FTI009 and FTI025 in each direction) return 200 or 201. The
   [Postman chapter](./postman.md) runs everything else.

To go back to the committed keys: `git checkout -- local/two-gate/certs/lv` (or `code/certs`), then
`local/two-gate/gate.sh up`.

## Exchanging certificates with a real gate

Two deployed gates follow the same model, but the exchange is a coordination between two
operators, not a script. This is what the repository documents (see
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

**Rotating a key** works like steps 2 and 3 of this chapter. There is an unavoidable gap: until a
peer has your new certificate, messages between you fail exactly as in the table above. So agree a
cutover time with every peer operator and switch together. The full procedure is in the runbook.

Next: [Verify with Postman](./postman.md).
