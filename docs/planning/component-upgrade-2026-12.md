# Komponentide uuendamise plaan (2026-12-08)

Versioonid on tõstetud ühe muudatusena (kõik neli koos), mitte kolme PR-ina nagu allpool kirjas.
Keskkondade kontrollsammud kehtivad endiselt.

## Seis

| Komponent | Kasutusel | Uusim väljalase | Mis muutub meie jaoks | Risk | Prioriteet |
|---|---|---|---|---|---|
| TIM | 0.4.1-alpha | 0.5.0-alpha (03.12) | JWKS uuestilaadimine TARA võtmevahetusel, käivituse preflight, `SameSite=Strict`, libssl3 parandus, OTLP | keskmine | **1, kiire** |
| Ruuter | 0.12.1-rc | 0.13.0-rc (03.12) | OTLP (vaikimisi väljas), TLS-i teekide turvaparandused (`rustls`, `rustls-webpki`, `tokio`) | madal | 2 |
| ReSql | 0.5.1-alpha | 0.6.0-alpha (03.12) | OTLP (vaikimisi väljas), sõltuvuste turvaparandused | madal | 2 |
| CronManager | 0.2.3-alpha | 0.3.0-alpha (22.10) | `allowed_private_hosts` (0.2.4), dev-failide värav (0.3.0) | madal | 3 |

**Mitte kasutada** Docker Hubi silte `turnerrainer/tim:0.6.0-alpha` ja `0.7.0-alpha`. TIM-i CHANGELOG
nimetab need ebaõnnestunud avaldamiskatseteks, mille git-silte pole. Number on suurem, aga õige on `0.5.0-alpha`.

## Miks TIM on kiire

TIM-i CHANGELOG-i järgi on TARA ja GovSSO teatanud võtmevahetustest detsembri 2026 esimeses pooles.
0.4.1 hoiab JWKS-i vahemälus `cache_ttl_seconds` (3600 s) ja lükkab uue `kid`-iga sisselogimised kuni
vahemälu aegumiseni tagasi. 0.5.0 laeb võtmed kohe uuesti. Kui tõrge tekib enne uuendust, aitab TIM-i
taaskäivitus.

## Juba kontrollitud (lokaalselt)

- Ruuter 0.13.0-rc: `dsl-lint --audit` kõigil neljal DSL-juurel (94 faili, 0 viga, 0 hoiatust),
  `dsl-test` 86 + 28 + 25 + 113 stsenaariumi läbivad, `openapi.generated.yaml` ei muutu.
- ReSql 0.6.0-alpha: käivitub meie `resql.yaml`-iga, 48 endpointi, `/health` 200. Skeemita andmebaasil
  vastab päring täpselt nagu 0.5.1.
- TIM 0.5.0-alpha: käivitub meie `docker/tim/tim.yaml`-iga, `/jwt/custom/generate` 200. 0.4.1 käivitub
  pärast 0.5.0 samal andmebaasil, uusi migratsioone pole.
- CronManager 0.3.0-alpha: laeb kõik 7 jobi. `block_private_networks: true` +
  `allowed_private_hosts: [ruuter]` käivitub ka `APP_ENV=production` all.
- Kõigil neljal on `linux/amd64` ja `linux/arm64` image.

**Kontrollimata:** täis E2E uute versioonidega (teise sessiooni stack kasutas samu konteinerinimesid),
TARA sisselogimine läbi TIM 0.5.0, CronManageri jobi tegelik käivitumine uue allowlist'iga.

## TIM 0.5.0 preflight

`APP_ENV=prod|production|staging|stage` korral TIM **ei käivitu** (exit 78), kui puudub
`TIM_DATABASE_PASSWORD` (ka siis, kui parool on juba `TIM_DATABASE_URL` sees) või `TIM_ADMIN_TOKEN` on
alla 128 biti entroopiat. Ilma `APP_ENV`-ita on need ainult hoiatused.

`efti-devops` (`origin/HEAD`, 38febc3) chart ja values failid `APP_ENV`-i ei sea. Enne väljarulli tuleb
kinnitada, et ka `tim-secret` seda ei sisalda. Kui keskkond saab hiljem `APP_ENV=prod`, tuleb enne lisada
mõlemad muutujad.

`SameSite=Strict` meid ei mõjuta: brauser kasutab Bearer-tokenit, UI nginx eemaldab `Cookie` päise ja
Ruuter suhtleb TIM-iga serverist serverisse.

## Sammud

### PR 1: TIM 0.5.0-alpha

1. `docker/tim/Dockerfile` → `turnerrainer/tim:0.5.0-alpha`.
2. `AGENTS.md`, `docs/technology-overview.md`: versioon ja preflight'i nõuded;
   `docs/specs/deploy/resource-and-secrets-requirements.md`: `TIM_DATABASE_PASSWORD`, admin-tokeni pikkus.
3. CI `e2e` peab olema roheline.
4. Dev-keskkonnas: pod käivitub, logis pole `preflight FATAL`, TARA test-sisselogimine ja väljalogimine
   töötavad, admin-vaade avaneb (`/jwt/userinfo`).
5. Seejärel test ja prelive. Prelive'is sama sisselogimiskontroll.

Tagasipööre: eelmine image-pin. Andmebaas ei vaja midagi.

### PR 2: Ruuter 0.13.0-rc ja ReSql 0.6.0-alpha

1. Ruuter: `docker/{ruuter,ruuter-xroad,ruuter-xroad-mock,turvis-mock}/Dockerfile`,
   `.github/workflows/e2e.yml`, `.gitlab-ci.yml`, `scripts/generate-openapi.py`,
   käsunäited (`DSL-turvis-mock-tests/turvis.test.yml`, `docs/specs/turvis/dsl-contracts/README.md`).
2. ReSql: `docker/resql/Dockerfile`, `docs/book/src/api/internal/resql.md`.
3. `AGENTS.md` (seal on ka vananenud rida "Runtime: resql:0.4.3-alpha"), `docs/technology-overview.md`.
4. OTLP jääb sisse lülitamata (`OTEL_EXPORTER_OTLP_ENDPOINT` seadmata).
5. CI roheline, dev-is suitsutest (`docs/test-cases/xroad-smoke.sh`), seejärel test ja prelive.

### PR 3: CronManager 0.3.0-alpha

1. `docker/cronmanager/Dockerfile` → `0.3.0-alpha`.
2. `docker/cronmanager/cronmanager.yaml`: `block_private_networks: true`,
   `allowed_private_hosts: [ruuter]`, kommentaar uueks.
3. Lokaalselt käivitada üks job käsitsi (`/execute/efti-ops/<job>`) ja kontrollida `jobs_execution_log`-i.
4. `docs/specs/deploy/README.md`: "Open upstream gap" on lahendatud; devops chardis võib `APP_ENV: dev`
   eemaldada (siis kehtivad tokenite tugevuse nõuded).

## Hiljem

Kõigi nelja `dev` harus on väljalaskmata `serde_json` 1.0.157 turvaparandus (RUSTSEC-2026-0649, -0650).
Kui sellega väljalasked ilmuvad, tuleb teha veel üks versioonitõste.
