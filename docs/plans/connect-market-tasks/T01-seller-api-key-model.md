# T01 — Seller API key model and migration

Read `README.md` in this folder first.

## Goal

Create the database table and the model for seller API keys. A seller API key lets one person act for one seller on the Seller API from a server, without a browser. This task builds only the model. Authentication (T07) and the HTTP endpoints (T08) come later and will call the methods you write here, so every method name below must match exactly.

## You own these files (create them)

- `deploy/connect-market/server/db/migrate/20261207100000_create_connect_seller_api_keys.rb`
- `deploy/connect-market/server/app/models/connect_market/seller_api_key.rb`
- `deploy/connect-market/server/spec/models/connect_market/seller_api_key_spec.rb`

You may also edit `deploy/connect-market/server/db/schema.rb`, but only by copying it back from the VPS run (step 4). Do not hand-edit it.

## Forbidden

- Any file under `spree/` or `packages/`.
- The table `spree_api_keys` and the model `Spree::ApiKey`. Do not add columns to it and do not subclass it. You only *call* `Spree::ApiKey.compute_token_digest(plaintext)`.
- Storing the plaintext token in the database.

## Step 1 — migration

Create the migration with exactly this content:

```ruby
class CreateConnectSellerApiKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_seller_api_keys do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }
      t.references :user, null: false, foreign_key: { to_table: :spree_admin_users }
      t.string :name, null: false
      t.string :token_prefix, null: false
      t.string :token_digest, null: false
      t.jsonb :scopes, null: false, default: []
      t.datetime :last_used_at
      t.datetime :expires_at
      t.datetime :revoked_at
      t.references :revoked_by, foreign_key: { to_table: :spree_admin_users }
      t.timestamps
    end
    add_index :connect_seller_api_keys, :token_digest, unique: true
  end
end
```

## Step 2 — model

Create `app/models/connect_market/seller_api_key.rb`. It must provide exactly this public API:

| Method | Behaviour |
| --- | --- |
| `PREFIX` | constant `'csk_'` |
| `belongs_to :seller` | `class_name: 'Spree::Seller'` |
| `belongs_to :user` | `class_name: 'Spree::AdminUser'` |
| `belongs_to :revoked_by` | `class_name: 'Spree::AdminUser'`, `optional: true` |
| `scope :active` | `revoked_at IS NULL AND (expires_at IS NULL OR expires_at > now)` |
| `#plaintext_token` | the full token, only on the object that was just created (an `attr_reader` set in the callback); `nil` after reload |
| `.authenticate(token)` | Returns the active key for a plaintext token, or `nil`. `nil` when token is not a String, does not start with `PREFIX`, or is longer than 100 chars. Looks up `active.find_by(token_digest: Spree::ApiKey.compute_token_digest(token))`. Then returns the key only if `#usable?`, else `nil`. |
| `#usable?` | `true` only when not revoked, not expired, the user is not deactivated (`!(user.respond_to?(:deactivated?) && user.deactivated?)`), and the user is still a member of the seller (`user.sellers.exists?(seller_id)`) |
| `#revoke!(by:)` | sets `revoked_at: Time.current, revoked_by: by` and saves; raises nothing if already revoked (keeps the first time) |
| `#touch_last_used!` | `update_column(:last_used_at, Time.current)` only if `last_used_at` is nil or older than 1 hour |
| `include Spree::PrefixedId` + `has_prefix_id :skey` | Spree's standard public IDs (`skey_` + a sqids hash), exactly like `Spree::Seller` uses `has_prefix_id :sel`. Gives `#prefixed_id`, `.find_by_prefix_id(value)`, `.find_by_prefix_id!(value)`, `.decode_own_prefixed_id(value)`. This public ID never starts with `csk_` — the token prefix — so an ID can never be mistaken for a token. Do not write your own prefixed-ID methods. |
| `#permission_keys` | `Spree.permissions.expand_keys(scopes)` (an Array of Strings) |

On create (callback `before_validation :generate_token, on: :create`):
- `@plaintext_token = PREFIX + SecureRandom.base58(40)`
- `self.token_prefix = @plaintext_token[0, 12]`
- `self.token_digest = Spree::ApiKey.compute_token_digest(@plaintext_token)`

Validations:
- `name`: presence, length maximum 100.
- `scopes`: must be a non-empty Array of Strings, and every entry must be included in `Spree.permissions.grantable_keys(:seller).map(&:to_s)`. Error message for unknown entries: `"contains unknown scopes: x, y"`.
- `scopes` cannot change after creation (`validate :scopes_unchanged, on: :update` adds an error if `scopes_changed?`).
- On create only: the user must be a member of the seller (`user.sellers.exists?(seller_id)`). Error on `:user`: `"is not a member of this seller"`.
- `expires_at`, if present, must be in the future on create.

Use `self.table_name = 'connect_seller_api_keys'`. Put the class inside `module ConnectMarket`. Inherit from `ApplicationRecord` (check `deploy/connect-market/server/app/models/application_record.rb` exists; if not, inherit from `Spree::Base`'s parent `ActiveRecord::Base` and report it). Read `spree/core/app/models/concerns/spree/prefixed_id.rb` before writing the prefix line.

## Step 3 — spec

Create `spec/models/connect_market/seller_api_key_spec.rb` with `require 'rails_helper'`. Use the setup from the README (store, seller, seller_role with `%w[write_products read_orders]`, seller_user). Cover every case:

1. Creating a key returns `plaintext_token` starting with `csk_`; `token_prefix` is its first 12 chars; `token_digest` is not the plaintext; after `reload`, `plaintext_token` is nil.
2. `.authenticate(plaintext)` returns the key; `.authenticate('csk_wrong')`, `.authenticate(nil)`, `.authenticate('sk_x')` and a 200-char string return nil.
3. A revoked key is not returned by `.authenticate`; `revoke!(by: seller_user)` sets `revoked_at` and `revoked_by`.
4. An expired key (`update_column(:expires_at, 1.minute.ago)`) is not returned.
5. When the user loses the seller role (`Spree::RoleUser.where(user: seller_user).destroy_all`), `.authenticate` returns nil.
6. A deactivated user: if `Spree::AdminUser` has `deactivated_at`, set it (`seller_user.update_column(:deactivated_at, Time.current)`) and expect nil. Wrap in `if Spree::AdminUser.column_names.include?('deactivated_at')`.
7. Unknown scope `write_everything` is invalid; a staff-only scope such as `write_settings` is invalid; an empty array is invalid.
8. Changing scopes after create is invalid.
9. A user who is not a member of the seller cannot get a key (`create(:admin_user, :without_admin_role)`).
10. `#touch_last_used!` sets `last_used_at`, and a second call within the hour does not change it.
11. `key.prefixed_id` starts with `skey_`, does not contain the integer id in plain form, and `described_class.find_by_prefix_id(key.prefixed_id)` returns the key; `find_by_prefix_id('csk_whatever')` returns nil.

## Step 4 — run and copy the schema

```bash
cd /Users/zurabmagomadov/projects/connect-marketplace
deploy/connect-market/server/script/vps-rspec.sh t01 spec/models/connect_market
scp marketplace:/root/ci-t01/deploy/connect-market/server/db/schema.rb deploy/connect-market/server/db/schema.rb
git diff --stat deploy/connect-market/server/db/schema.rb
git diff deploy/connect-market/server/db/schema.rb | head -60
```

The schema diff must add only the `connect_seller_api_keys` table, its foreign keys, and the schema version line. If it changes anything else, run `git diff` and report it; do not keep unrelated changes (restore by copying only the new table block into the original file by hand, then show the diff).

Finally run the whole suite: `deploy/connect-market/server/script/vps-rspec.sh t01`.

## Checklist

- [ ] Migration file exists with the exact content.
- [ ] Model provides every method in the table, with exactly those names.
- [ ] No plaintext token is stored; only digest and prefix.
- [ ] Scopes are validated against `grantable_keys(:seller)`.
- [ ] Spec covers cases 1–11 and passes.
- [ ] Full suite passes (`0 failures`).
- [ ] `schema.rb` diff contains only the new table.
- [ ] No file outside "You own" was changed (`git status` shows only those files).
