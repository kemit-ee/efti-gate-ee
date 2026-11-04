# Mock and real services

> **Goal:** for each integration you can decide whether to use the mock or the real service, and know
> how to switch.

The gate ships mock services so you can test without the real counterpart. Each has a mock mode and a
real mode.

| Integration | Mock | Real | Where |
|---|---|---|---|
| X-Road (authority) | developer mock `/developer/**` | Security Server `/xroad/provide/**` | [authority mock vs real](../connect/authority/xroad-mock-vs-real.md) |
| Platform | built-in mock platform | your platform | [platform mock vs real](../connect/platform/mock-vs-real.md) |
| Login (admin/authority UI) | dev-login | TARA | _(stage 2)_ |

_(stage 2: one short paragraph each on what the mock does and the single switch to go real)_
