# T27 — Buyer consent uses the public address, not the request host

Read `README.md` in this folder first.

## Goal

The storefront may call Rails by an internal address such as `http://web:3000`. A buyer grant must still carry the public resource address. Otherwise the app cannot exchange its code for a token.

## Context

- `deploy/connect-market/server/app/controllers/connect_market/buyer_oauth_authorizations_controller.rb:97-99`: `buyer_resource` is `"#{request.base_url}#{Spree::Api::Oauth.resources[:store]}"`. The storefront server calls this controller, so `request.base_url` becomes the internal address.
- The AI app then sends the public address as `resource` in the token request. Doorkeeper requires it to be part of the resources stored on the grant (RFC 8707), so a grant that stores the internal address ends in `invalid_target`.
- The registered store resource is `/api/v3/store`. Afterwards `buyer_mcp_controller.rb` compares only the path of the token's resource, not the host.
- `SPREE_HOST` is the canonical public host (host, optionally with a port) and is always set in production. `config/environments/production.rb` uses `https` with it.

## You own these files

Edit:
- `deploy/connect-market/server/app/controllers/connect_market/buyer_oauth_authorizations_controller.rb`
- `deploy/connect-market/server/spec/requests/connect_market/buyer_oauth_spec.rb`

## Steps

1. In `buyer_resource`, use `https://<SPREE_HOST>` as the origin when `ENV['SPREE_HOST']` is present, otherwise `request.base_url`. Keep it to this one method. Do not read any `X-Forwarded-*` header by hand.
2. Change existing examples only where they relied on the request host. Prefer sending the spec's requests to the host in `SPREE_HOST` over weakening an assertion.

## Tests

1. With `SPREE_HOST=market.test` and a request to the host `web:3000`, `GET authorization` returns the resource `https://market.test/api/v3/store`.
2. With the same setup, the grant created by `POST authorization` stores that resource.
3. The code from that grant is exchanged at the token endpoint with `resource=https://market.test/api/v3/store`, and the token works on `POST /api/v3/store/mcp`. A token request with a resource on another host gets `invalid_target`.
4. Without `SPREE_HOST`, the request host is used as before.

## Acceptance

- The whole app suite passes, not only this file.
- RuboCop has no new offences in the two files.
- `git status` shows only the two files.

## Forbidden

Other files, `spree/`, `packages/`, commits and pushes, any connection to the server.

## Report

The files, the real output of the suite, every decision this brief did not cover, and any other place where an internal request host would end up in a stored value or a response for a browser (`file:line`, without fixing it).
