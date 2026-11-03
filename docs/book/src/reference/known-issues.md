# Known issues

Defects found while building the collection. They are recorded here and not fixed in the stack.
Folder **9. Known issues** of the collection reproduces the first one.

## `POST /efti/api/v1/ping` sends a 204 with a body length

`ping` answers:

```http
HTTP/1.1 204 No Content
content-type: application/json
content-length: 2
```

…and then sends no body. The route returns `""` with `status: 204`, and the 2 bytes of the JSON
`""` end up as the `content-length`. A 204 must not carry content.

- **curl** shows `204` and moves on.
- **Postman/Newman** wait for the 2 bytes: they time out on a kept-alive connection, or abort with
  `Connection: close`. That's why the request is in folder 9 and `smoke.sh` skips it.
- **Other HTTP clients** that trust Content-Length can hang the same way.

The same `return: ""` + `status: 204` pattern is in four admin routes. They are not part of this
stack and were not tested here:
- `admin/POST/v1/js-error.yml`
- `admin/POST/v1/users/revoke-token.yml`
- `admin/DELETE/v1/users.yml`
- `admin/DELETE/v1/consignments.yml`

## The transport-means poll loses the identifier

A `transport-means` request with `scope: allgates` that fans out returns, on its poll,
`"identifier": ""` instead of the identifier that was searched. The `consignments` themselves are
right. See requests "… transport-means - poll …" in folders 1a/1b.

## Not a bug: the `gateId` on `search-xml`

On the receiving gate, edelivery calls `POST /efti/api/v1/consignments/search-xml?gateId=<own gate>`.
The edelivery log line `Handling 'FTI019SearchIdentifierRequest' from EU-EE:<id>:EU-LV` reads as
if `EU-EE` were the gate being searched. It isn't: the key prints as
`receiverId:requestId:senderId` and is built from the reply's point of view. So the search runs on
the receiving gate's own rows, as it should.
