# Vistar Workspace: what an app gets when it is opened from the launcher

The launcher (`/apps` in this app) opens each Vistar app in a new tab, with a
note in the address saying who is coming:

```
https://<app>/?vsso=<base64url>&email=<addr>&src=vistar-workspace
```

or, for an app with `transport: fragment`, inside the hash route, where it is
never sent to a server:

```
https://<app>/#/login?vsso=<base64url>&email=<addr>&src=vistar-workspace
```

`vsso` is base64url (no `=` padding) of:

```json
{
  "v": 2,
  "src": "vistar-workspace",
  "app": "kra",
  "sub": "person@example.com",
  "name": "Name of the person",
  "role": "VISTAR_WORKSPACE",
  "iat": 1770000000,
  "exp": 1770000060
}
```

## What an app may do with it

Fill in the mail address on its login form. Nothing else.

**Never sign anybody in because of it.** The note is encoded, not signed:
anybody can write one with any name in it.

It used to carry the person's password as well (`pwd`). That is gone. An address
ends up in access logs and in the browser's history, and no app ever read it.

## App ids to match against

| app | id |
|-----|----|
| Vistar Pulse | `vistar-pulse` |
| VTMS | `vtms` |
| Gate App | `gate-app` |
| Sangopan | `sangopan` |
| KRA | `kra` |
| Vistar Hire | `vistar-hire` |
| Note for Approval | `note-for-approval` |
| Audit Management | `audit-management` |
| Client Entry Portal | `client-entry-portal` |
| Reminder App | `reminder-app` |
| Complaint App | `complaint-app` |

Ids are the audience claim — they are stable identifiers, not labels.
Renaming one invalidates hand-offs to that app.

## Signing in once for all apps

That needs the server:

1. An address that gives the signed-in person a short-lived, signed, single-use
   token for one app.
2. The launcher sends that token instead of the note above (only `_issueToken`
   in `services/vistar_sso_handoff.dart` changes).
3. Each app has its server check the token and open a session.
