# Tehnoloogia ülevaade

Sellel lehel on ülevaade infosüsteemis kasutatavatest peamistest tehnoloogiatest ja komponentidest ning nende versioonidest. Versioonimuudatused säilitatakse versiooniajaloos.

Seis kirjeldab repo `dev`-i runtime-uuendust PR #153 ja PR #155 muudatusi, ning 2026-09-21 Ruuteri/ReSQL-i/TIM-i patch-versiooni bump'i. Git-kuupäev tähendab versiooni määrangu lisamist lähtekoodi, mitte tõendatud paigaldust DEV/PROD keskkonda. Deployment release-manifestid on eraldi devops-repos; nende keskkondade tegelikke versioone siin ei oletata.

## Hetkel kasutusel olevad tehnoloogiad ja komponendid

| Tehnoloogia / komponent | Otstarve | Versioon | Versiooni allikas | Kasutusel alates | Märkused |
|---|---|---|---|---|---|
| Ruuter | HTTP gateway ja YAML DSL | 0.14.0-rc | `docker/ruuter/Dockerfile`, `turnerrainer/ruuter:0.14.0-rc` | 2026-12-10 | Ka standalone X-Tee mock kasutab sama runtime'i. Lisab `declaration.internal` (sisemine DSL → välisel HTTP-l 404, mitte 403), kolmeastmelise vaike-poliitika (`declarations.default_internal`), `dsl-lint --require-internal-explicit` ning admin-endpoint'i `GET /_/audit/dsl` + `dsl-lint --audit`; kõik lisanduv, olemasolevad route'id ei muutu |. 0.14.0-rc: valikuline OTLP-eksport (väljas), TLS-teekide uuendus
| ReSQL | SQL endpointide HTTP executor | 0.6.0-alpha | `docker/resql/Dockerfile`, `turnerrainer/resql:0.6.0-alpha` | 2026-12-08 | Distroless UID 65532; kõik päringud nõuavad bearer-tokenit (`security.inter_service_token_env`), `/health` on avatud; CLI health-probe |
| TIM | Token & Identity Manager | 0.5.0-alpha | `docker/tim/Dockerfile`, `turnerrainer/tim:0.5.0-alpha` | 2026-12-08 | Ruuteri introspection-klient autentitakse eraldi saladusega. JWKS laetakse tundmatu `kid` korral uuesti. **Image on distroless** (UID 65532) — CA-usaldus ja JWT-võtme genereerimine kolisid eraldi `tim-init` konteinerisse (`docker/tim-init/`), mis kirjutab TARA-Mock'i self-signed CA `SSL_CERT_FILE` kaudu ja genereerib RSA-võtme jagatud volume'itesse enne `tim` teenuse käivitumist |
| PostgreSQL | Gate'i andmebaas | 18 (patch määramata) | `compose.yml`, `postgres:18`, `748f99e` | 2026-08-03 | Muutuv major-tag; runtime app-rollil SELECT/INSERT |
| PostgreSQL | TIM-i eraldi andmebaas | 18 (patch määramata) | `compose.yml`, `postgres:18`, `ed49344` | 2026-08-25 | Eraldi andmebaas ja volume |
| JVM | Kotlin teenuste build/runtime | 25 (patch määramata) | `docker/code/Dockerfile`, `eclipse-temurin:25-alpine`, `25-jre-alpine` | 2026-08-03 | eDelivery, xml-mapper |
| Kotlin | JVM teenuste keel | 2.4.20 | `code/build.gradle.kts`, commit `ea7bdcb` | 2026-09-08 | JVM toolchain 25 |
| Klite | Kotlin web raamistik | 2.0.7 | `code/build.gradle.kts`, JitPack koordinaadid | 2026-09-10 | |
| Svelte | Admin UI | 5.56.4 | `code/ui/package-lock.json`, `82fb588` | 2026-08-11 | `package.json` sisaldab semver-vahemikku |
| Vite | UI build | 7.3.6 | `code/ui/package-lock.json`, `82fb588` | 2026-08-11 | Build töötab Node 22 image'is |
| Node.js | UI build-runtime | 22 (patch määramata) | `docker/ui/Dockerfile`, `node:22-alpine` | 2026-08-13 | Build-stage |
| Nginx | UI ja reverse proxy | määramata | `docker/ui/Dockerfile`, `nginx:stable-alpine` | 2026-08-13 | Muutuv tag; patch tuleb kontrollida paigaldatava image'i digestist/runtime'ist |
| Liquibase | Skeemi migratsioonid | 4.29.2 | `docker/liquibase/Dockerfile`, `liquibase/liquibase:4.29.2` | 2026-08-03 | Master-changelog töötab nii värskel kui olemasoleval installil |
| TARA mock | OIDC arendusteenus | määramata | `docker/tara-mock/Dockerfile`, `golang:latest`, `debian:bookworm-slim` | määramata | Go builder ja Debian runtime; need ei tõenda mocki eraldi release-versiooni |

## Versiooniajalugu

| Tehnoloogia / komponent | Versioon | Kasutusel alates | Kasutusel kuni | Allikas või muudatus |
|---|---|---|---|---|
| Ruuter | 0.9.15-rc | 2026-09-10 | 2026-09-14 | `7d6c5d3`; asendatud runtime-PR #153 commit'is `c678bc5` |
| Ruuter | 0.10.0-rc | 2026-09-14 | 2026-09-21 | `c678bc5`, mõlemad Ruuteri Dockerfile'id |
| Ruuter | 0.11.0-rc | 2026-09-21 | 2026-10-08 | Minor-bump (`parallel_http`, `detach`, `declaration.proxy`), mõlemad Ruuteri Dockerfile'id + `.github/workflows/e2e.yml` + `.gitlab-ci.yml` |
| Ruuter | 0.12.1-rc | 2026-10-08 | 2026-12-08 | Minor-bump (`declaration.internal` + audit-endpoint), mõlemad Ruuteri Dockerfile'id + `.github/workflows/e2e.yml` + `.gitlab-ci.yml` |
| Ruuter | 0.13.0-rc | 2026-12-08 | 2026-12-10 | OTLP-eksport (valikuline), TLS-teekide turvaparandused |
| Ruuter | 0.14.0-rc | 2026-12-10 | | Konstantidena registreeritud saladused ei satu enam sammulogisse (`[#NAME]` logitakse sümboolselt), `serde_json` parandus, käivituse preflight (`APP_ENV`/`ENVIRONMENT`/`DEPLOY_ENV` = prod/staging/test) |
| ReSQL | 0.2.0-alpha | 2026-09-07 | 2026-09-14 | `ff56a3c`; PR #153 eelne `docker/resql/Dockerfile` |
| ReSQL | 0.4.2-alpha | 2026-09-14 | 2026-09-21 | `c678bc5` |
| ReSQL | 0.4.3-alpha | 2026-09-21 | 2026-10-30 | Patch-bump |
| ReSQL | 0.5.1-alpha | 2026-10-30 | 2026-12-08 | Bearer-värav (`inter_service_token_env`) asendab `trust_network`-i |
| ReSQL | 0.6.0-alpha | 2026-12-08 | | OTLP-eksport (valikuline), turvaparandused |
| TIM | 0.3.0-alpha | 2026-09-07 | 2026-09-14 | `c119fa9` |
| TIM | 0.4.0-alpha | 2026-09-14 | 2026-09-21 | `c678bc5` |
| TIM | 0.4.1-alpha | 2026-09-21 | 2026-12-08 | Distroless base — `docker/tim/Dockerfile` rewritten, uus `docker/tim-init/` sidecar, `compose.yml` healthcheck ja `depends_on` muudetud |
| TIM | 0.5.0-alpha | 2026-12-08 | | JWKS uuestilaadimine, käivituse preflight, libssl3 parandus |

## Runtime-uuenduse ja PR #155 mõju

Ruuteri inbound timeout on 90 sekundit, et G2G timeout-ahel mahuks ära. XML-i vastused edastatakse toore XML-ina õige Content-Type'iga. ReSQL non-2xx staatust kontrollitakse enne tühja massiivi käsitlemist puuduva kirjena; DB-rikke readiness on 503.

Autentimine on fail-closed: puuduv credential annab 401, vigane/mitmene identiteedivastus ei autentida. Dev-login on image'i vaikeseadistuses keelatud ja lubatakse arenduse/CI build'is eraldi. Platform-upload kontrollib UIL-i omanikku; X-Road request-ID peab olema hex UUID.

Append-only latest-valik kasutab `(created_at, revision)`. Viiele põhitabelile lisatakse identity-revision ja latest-indeksid; nelja registri INSERT-id võtavad logical-ID järgi advisory transaction lock'i. Kasutaja revocation ja mitteaktiivsus säilivad ning stale INSERT ei taasta kustutatud registrikirjet ega vanemat API-võtit.

`DSL/Liquibase/init.sql` on tühja andmebaasi koondatud skeem ilma dev-seedita; master-changelog säilitab olemasolevate installide migratsiooniajaloo. Mõlemat skeemiteed kontrollivad samad 27 SQL-regressiooni. Acceptance'i tulemused ja juhised asuvad `acceptance_test_preparation.md` failis.

Confluence'i olemasolevat versiooniajalugu tuleb sünkroonimisel säilitada; see fail ei asenda seal varem talletatud ajalookirjeid.

## 2026-09-21 patch-bump: Ruuter, ReSQL, TIM

Ruuter 0.10.0-rc → 0.10.1-rc ja ReSQL 0.4.2-alpha → 0.4.3-alpha on tavapärased patch-bump'id ilma juhtme peal nähtava käitumise muutuseta, mis meid puudutaks (vt versioonitabeli märkused). Mõlema `dsl-lint`/`dsl-test` (kohalikult käivitatud vastu uut Ruuteri image't) ja täisstacki tervisekontroll läbisid muudatusteta.

TIM 0.4.0-alpha → 0.4.1-alpha on suurem muudatus: TIM-i image on nüüd **distroless** (`gcr.io/distroless/cc-debian12:nonroot`, ReSQL-iga sama UID 65532), millel pole shelli, `apt`-i ega `tini`-t. Varasem `docker/tim/entrypoint.sh` tegi kolm asja käivitumisel — ootas TARA-Mock'i self-signed CA-sertifikaati, importis selle OS-i usaldusjuurde (`update-ca-certificates`) ja genereeris RSA JWT-allkirjastusvõtme — millest ükski distroless-image'is enam ei tööta.

Lahendus: uus `tim-init` teenus (`docker/tim-init/`, tavaline `debian:bookworm-slim` põhine image koos `openssl`-iga) teeb kõik kolm sammu jagatud volume'itesse **enne** kui `tim` teenus üldse käivitub (`compose.yml`: `tim` `depends_on: tim-init: condition: service_completed_successfully`). CA-usaldus lahendatakse `update-ca-certificates` asemel `SSL_CERT_FILE` keskkonnamuutujaga, mis osutab `tim-init`-i kirjutatud bundle-failile — see toimib, sest reqwest/rustls-native-certs loevad seda muutujat otse (openssl-probe konventsioon), ilma OS-i paketihalduseta. Healthcheck kasutab TIM-i enda `tim healthcheck` alamkäsku `curl` asemel, samamoodi nagu ReSQL juba kasutab `/app/resql health`.

Kohapeal valideeritud täisstacki käivitusega: `tim-init` kirjutab CA bundle'i ja võtme, `tim` laeb võtme, käivitub ja vastab `healthy`, ning `GET /auth/login/tara` tõi reaalselt TARA-Mock'i OIDC discovery dokumendi HTTPS üle kätte (st CA-usaldus töötab tegelikkuses, mitte ainult teoreetiliselt). Testiti ka olemasoleva (vana entrypoint'iga loodud, teise UID omanikuga) `tim-jwt-key` volume'i peal — `tim-init` parandab omandi/õigused iga käivituse juures, mitte ainult võtme esmasel loomisel, nii et olemasolevatelt keskkondadelt uuendamine ei jää katki kinni.
