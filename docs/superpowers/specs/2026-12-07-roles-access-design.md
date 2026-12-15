# Roles & user access — design (as built)

**Preview (locked 2026-12-07):** `docs/web-view/permissions_rbac_ubac_preview.html`

## Why
Five fixed roles and 16 per-user switches left most actions unchecked, and waiter
and cashier defaults could open Table Master.

## Rules
- Admin has everything and cannot be changed.
- Otherwise: the user's own Allow / No / Ask manager, else the role's, else No.
- A role made by the restaurant stands alone (preview
  `docs/previews/independent_role_preview.html`, approved 2026-12-14). It starts
  with no access or a one-time copy of another role's switches. If it cannot be
  found or read, its users have no access, never another role's. "Is waiter" is
  set per user.
- "Ask manager": a user whose own access is Allow for that action enters their
  username and password. It signs nobody in or out.
- Existing users follow the new roles; the old switches are no longer read
  (user's decision).
- Only an admin can edit an admin account. Non-admins cannot change their own access.

## Storage
`access_role` (saved or custom roles) and `user_access` (custom role + own
settings). `user_role` only accepts built-in names, so users on a custom role
hold the placeholder `kitchen` there, and `access_role.base_role` is unused.
Built-in roles live in `lib/models/access.dart` until saved.

## Not covered
Checks are made by the app, not the database.
