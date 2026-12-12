# How the security rules protect each feature

The rules live in [`firestore.rules`](../firestore.rules). [`test/rules/rules.test.mjs`](../test/rules/rules.test.mjs) tests them against the Firestore emulator.

The core invariant is that **a user can read only their own profile, their partner's profile, and documents inside the one space they belong to.** Membership is decided by `spaces/{id}.memberIds`. The client never decides it.

## 1. Profiles

| Rule | Feature it enables / protects |
|---|---|
| `users` **get**: own uid, or `sharesSpaceWith(userId)` | The map and the feed show the partner's name. `sharesSpaceWith` loads the caller's `spaceId` and checks that both uids are in that space's `memberIds`, so a stranger's profile is unreadable even if they guess the uid. |
| `users` **list**: denied | Nobody can enumerate users. |
| `users` **update** `photoData`: own profile, string ≤ 60,000 chars | The profile photo lives on the profile because Storage needs the paid plan. The cap keeps every partner-profile read small. |
| **create**: own doc, fixed field set, `spaceId == null` | You can't sign up already attached to someone else's space. |
| **update** of `spaceId`: unchanged, `null`, or a space where `getAfter(space).memberIds` contains you | You can't point your profile at a space you aren't in, which would otherwise pass the partner check. |

## 2. Pairing with a 6-digit code

The app runs these in [`FirestoreSpaceRepository`](../lib/data/repositories/firestore_space_repository.dart).

**Create invite** happens in one transaction: it creates `spaces/{new}`, creates `inviteCodes/{code}`, and updates `users/{me}`.

- `spaces` **create** requires `memberIds == [me]`, `status == 'pending'`, and that `inviteCodes/{inviteCode}` exists *after* the commit and points back at this space.
- `inviteCodes` **create** requires an id that is exactly 6 digits, `createdBy == me`, and `expiresAt` no more than 25 h ahead. It also requires that the space it names, after the commit, was created by me, is pending, and carries this exact code.
- The two `getAfter` checks reference each other, so neither document can be forged without the other.

**Join** is a transaction that reads `inviteCodes/{code}`, updates the space, deletes the invite, and updates `users/{me}`. It is enforced by `isJoining()`:

- I'm not already a member, the space is `pending` with exactly 1 member, and the new `memberIds` equals the old list plus me. That last check makes it impossible to add a third person or anyone other than yourself.
- The invite still exists before the commit, has not expired, and is **gone** after it (`!existsAfter`). Deleting a doc requires knowing its id, so this proves the joiner knew the code without the code ever being readable from the space.
- `inviteCodes` **delete** for a non-creator is allowed only if the caller wasn't a member before and is a member of an `active` space after.
- Two people racing with the same code: the second commit fails, because the invite no longer exists.

**Code secrecy.** `inviteCodes` allows `get` but not `list`, so you must already have the code. Codes come from `Random.secure()`, are single-use, and expire within 24 h. Rotation goes through `isRotatingCode()`, which only the creator can do and only while pending.

**Leaving** goes through `isLeaving()`. A member can remove only themselves, and the space becomes `ended`. Once removed, every rule below denies them access, including the old location history.

## 3. Space isolation (multi-couple)

Every couple's data lives under its own `spaces/{spaceId}`. All subcollection rules call `isMemberOf(spaceId)`, which does a `get()` on the space and checks `request.auth.uid in memberIds`. Two couples on the same backend therefore never see each other's data.

`spaces` **list** is allowed only for queries constrained by `memberIds array-contains me`. Unconstrained queries are rejected.

## 4. Live map and background location

| Rule | Why |
|---|---|
| `liveLocations/{memberId}` **write** only when `memberId == me` and the space is `active` | Nobody can move their partner's pin. Nothing is shared before pairing completes. |
| Coordinates are range-checked, battery must be an int from 0 to 100, and `updatedAt == request.time` | The "last seen" time is server-stamped, so it can't be backdated or faked. |
| **read**: members | The live map listens to this collection: two tiny docs. |

## 5. Location history

| Rule | Why |
|---|---|
| **create**: `uid == me`, active member, `createdAt == request.time`, `recordedAt` not in the future | You write only your own trail. |
| **update**: denied | The trail is evidence for accountability, so nobody can rewrite it. |
| **delete**: author only | Each person can erase their own history, but not their partner's. |

## 6. Saved places and geofence arrivals

| Rule | Why |
|---|---|
| `places` **create/update** by active members with a validated name, coordinates, and `radiusMeters` from 50 to 5000 | Tiny fences cause GPS-noise false alarms, and huge ones are meaningless. |
| Geofence state lives on the device (SharedPreferences) | Inside/outside changes cost no writes. Only a real transition produces a `checkIns` doc, which passes the same check-in rules as a manual one. |

## 7. Check-ins and acknowledgements

| Rule | Why |
|---|---|
| **create**: `uid == me`, `type` one of `manual`, `arrival`, `departure` or `request`, message ≤ 280, `createdAt == request.time`, ack fields null | You can't post a check-in as your partner, backdate one, or pre-acknowledge it. |
| **update**: only the *other* member, only the `acknowledgedAt` and `acknowledgedBy` fields, only once, server-stamped | The "seen ✓" marker can be trusted, and the author can't edit what they reported. |
| **delete**: author only | |

## What the rules can't do (and how we handle it)

- **Rate limiting.** The rules can't count writes. The client throttle (`LocationThrottle`) caps write frequency. Add App Check before launch to block scripted clients.
- **Push when both apps are killed.** Partner alerts come from the background isolate's Firestore listener. For delivery when the service is stopped, add a Cloud Function on `checkIns` create that sends FCM.
