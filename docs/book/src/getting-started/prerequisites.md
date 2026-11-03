# Prerequisites

| Tool | Why | Check |
|---|---|---|
| **Docker** with **Compose v2** | Builds and runs both gates (about 26 long-running containers) | `docker compose version` |
| **git** | Gets the source | `git --version` |
| **python3** (standard library only) | Generates per-gate config and the Postman collection | `python3 --version` |
| **openssl** | Creates gate certificates ([chapter 4](./certificates.md)) | `openssl version` |
| **curl** | Quick checks from the shell | `curl --version` |
| **Postman** (desktop app) | Tests the endpoints by hand ([chapter 5](./postman.md)) | — |

You don't need to install Newman. `smoke.sh` runs it from the pinned Docker image
`postman/newman:6.1.3-alpine`.

## Machine

- **Memory:** about **4 GB of free RAM** for the two gates. edelivery is capped at 768 MB,
  xml-mapper at 384 MB, TIM at 256 MB and the developer mock at 128 MB per gate; PostgreSQL, Ruuter
  and ReSql take the rest.
- **Ports:** 27032, 27080–27090, 28032 and 28080–28090 must be free on `127.0.0.1`. The gates deliberately avoid
  the standard Ruuter (8086), ReSql (8090) and PostgreSQL (5432) ports, so they run next to other
  local containers. The full list is in [Ports and credentials](../reference/ports-and-credentials.md).
- **First build:** it builds every image from source, which takes several minutes. Later starts
  reuse the images and take seconds.

Check the ports are free:

```bash
ss -ltn | grep -E ':2(7|8)0(80|81|82|86|87|88|90|32)\b' || echo "all free"
```

## Get the source

```bash
git clone https://github.com/kemit-ee/efti-gate-ee.git
cd efti-gate-ee
git checkout dev
git submodule update --init     # tara-mock: TIM's login helper is built from it
```

Every command in this book runs from the repository root.

Next: [Run two gates locally](./run-locally.md).
