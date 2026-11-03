# Summary

[Introduction](./introduction.md)

# Getting started

- [Prerequisites](./getting-started/prerequisites.md)
- [Run two gates locally](./getting-started/run-locally.md)
- [Load the sample data](./getting-started/sample-data.md)
- [Create and exchange gate certificates](./getting-started/certificates.md)
- [Verify with Postman](./getting-started/postman.md)
- [Run the checks from the command line](./getting-started/newman.md)
- [What to read next](./getting-started/next-steps.md)

# Use cases

- [Overview](./use-cases/index.md)
- [A platform registers a consignment](./use-cases/platform-registers-consignment.md)
- [An authority checks a transport means](./use-cases/authority-checks-transport-means.md)
- [An authority searches for consignments](./use-cases/authority-searches.md)
- [An authority retrieves a dataset](./use-cases/authority-retrieves-dataset.md)
- [An authority sends a follow-up](./use-cases/authority-follow-up.md)
- [A peer gate asks this gate](./use-cases/peer-gate-request.md)
- [An administrator manages the gate](./use-cases/administrator.md)
- [Operations: health and scheduled jobs](./use-cases/operations.md)

# API reference

- [Endpoint map](./api/index.md)
- [Conventions](./api/conventions.md)
- [Competent authorities (X-Road)](./api/authorities/index.md)
  - [openapi](./api/authorities/openapi.md)
  - [echo](./api/authorities/echo.md)
  - [subsets](./api/authorities/subsets.md)
  - [search](./api/authorities/search.md)
  - [transport-means](./api/authorities/transport-means.md)
  - [dataset](./api/authorities/dataset.md)
  - [follow-up](./api/authorities/follow-up.md)
  - [Developer mock](./api/authorities/developer-mock.md)
- [Freight platforms](./api/platforms/index.md)
  - [Upload identifiers (REST)](./api/platforms/upload-rest.md)
  - [Upload identifiers (eDelivery)](./api/platforms/upload-edelivery.md)
  - [What the gate calls on a platform](./api/platforms/platform-side-api.md)
  - [Mock platform](./api/platforms/mock-platform.md)
- [Peer gates (AS4)](./api/gates/index.md)
  - [AS4 endpoint](./api/gates/as4-endpoint.md)
  - [Identifier search: FTI019 / FTI021](./api/gates/search-fti019.md)
  - [Dataset: FTI009 / FTI010](./api/gates/dataset-fti009.md)
  - [Follow-up: FTI025 / FTI030](./api/gates/follow-up-fti025.md)
  - [edelivery send API](./api/gates/send-api.md)
  - [Inbound handlers](./api/gates/inbound-handlers.md)
- [Administrators](./api/admin/index.md)
  - [Login and session](./api/admin/auth.md)
  - [Users](./api/admin/users.md)
  - [Gates, platforms, authorities](./api/admin/registries.md)
  - [Consignments](./api/admin/consignments.md)
  - [Audit log](./api/admin/audit.md)
  - [Frontend error reports](./api/admin/js-error.md)
- [Operations](./api/operations/index.md)
  - [Health and diagnostics](./api/operations/health.md)
  - [Scheduled jobs](./api/operations/jobs.md)
- [Gate internals](./api/internal/index.md)
  - [Core authority API](./api/internal/core-authority.md)
  - [Local platform handlers](./api/internal/local-handlers.md)
  - [Auth helpers](./api/internal/auth-helpers.md)
  - [xml-mapper](./api/internal/xml-mapper.md)
  - [ReSql endpoints](./api/internal/resql.md)
  - [Registry documents](./api/internal/registry.md)
  - [Turvis](./api/internal/turvis.md)

# Data and messages

- [UIL: the dataset address](./data/uil.md)
- [eFTI subsets](./data/subsets.md)
- [Search criteria](./data/search-criteria.md)
- [Dataset content (FTI010)](./data/dataset-fields.md)
- [Error catalogue](./data/errors.md)
- [Permissions matrix](./data/permissions.md)

# Reference

- [Ports and credentials](./reference/ports-and-credentials.md)
- [Sample data](./reference/sample-data.md)
- [The Postman collection](./reference/collection.md)
- [Troubleshooting](./reference/troubleshooting.md)
- [Known issues](./reference/known-issues.md)
