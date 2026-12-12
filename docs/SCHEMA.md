# Firestore schema

```
users/{uid}
spaces/{spaceId}
  places/{placeId}
  liveLocations/{uid}
  locationHistory/{pointId}
  checkIns/{checkInId}
  trips/{uid}
  pauses/{uid}
inviteCodes/{code}
```

## `users/{uid}`

| field | type | notes |
|---|---|---|
| displayName | string | 1–50 chars |
| email | string? | |
| photoUrl | string? | from Google sign-in |
| photoData | string? | profile photo picked in Looma: base64 JPEG, ≤ 60,000 chars (rule-enforced). Shown instead of `photoUrl` |
| spaceId | string? | the user's couple space; `null` when unpaired |
| createdAt | timestamp | server time |
| updatedAt | timestamp? | server time |

## `spaces/{spaceId}`: one isolated room per couple

| field | type | notes |
|---|---|---|
| memberIds | string[] | 1 uid while pending, 2 when active |
| createdBy | string | uid of the inviter |
| status | `pending` \| `active` \| `ended` | |
| inviteCode | string? | 6 digits, only while pending |
| inviteExpiresAt | timestamp? | at most 24 h ahead |
| createdAt / pairedAt / endedAt | timestamp | server time |

## `inviteCodes/{code}`: lookup from code to space

The document id is the 6-digit code. It exists only while the invite is open, and the pairing transaction deletes it.

| field | type |
|---|---|
| spaceId | string |
| createdBy | string |
| createdAt | timestamp |
| expiresAt | timestamp |

## `spaces/{id}/places/{placeId}`: saved places (geofences)

`name` (1–60), `lat`, `lng`, `radiusMeters` (50–5000), `createdBy`, `createdAt`, `updatedAt?`

## `spaces/{id}/liveLocations/{uid}`: latest position

There is one doc per member, overwritten in place, and the live map reads only this collection.

`lat`, `lng`, `accuracy?`, `speed?`, `heading?`, `batteryLevel?` (0–100), `isCharging`, `profile` (`high|balanced|saver`), `updatedAt` (server time)

## `spaces/{id}/locationHistory/{pointId}`: breadcrumbs

This collection is append-only. A point is written only when the user actually moved, not on heartbeats.

`uid`, `lat`, `lng`, `accuracy?`, `speed?`, `batteryLevel?`, `recordedAt` (GPS time), `createdAt` (server time), `expireAt` (TTL)

Composite index: `uid ASC, recordedAt DESC`. `lat` and `lng` are excluded from indexing. `expireAt` is set 30 days ahead on every point. Turning on a TTL policy for it makes Firestore delete old points automatically. TTL needs billing (the Blaze plan), so it isn't in `firestore.indexes.json`. On the free plan, the background service deletes the user's own points older than 30 days, at most once a day (`HistoryCleanup`); the rules already let owners delete their own points. To turn it on, upgrade the project, then run `gcloud firestore fields ttls update expireAt --collection-group=locationHistory --enable-ttl --project=looma-a46ed`, or use Firestore → TTL in the console.

## `spaces/{id}/checkIns/{checkInId}`: accountability pings

| field | type | notes |
|---|---|---|
| uid | string | author |
| type | `manual` \| `arrival` \| `departure` \| `request` \| `sos` \| `lowBattery` \| `sharingStopped` \| `locationOff` | arrival and departure come from geofences; request asks the partner to check in; `sos` is the emergency button; `lowBattery` (under 15%, once per discharge) and `locationOff` (GPS off or permission revoked) are written by the background tracker; `sharingStopped` is written when the user turns sharing off; `tripStarted` / `tripArrived` belong to shared trips; `sharingPaused` / `sharingResumed` belong to open pauses; `quickMessage` is a one-tap message (text in `message`) |
| message | string? | ≤ 280 chars |
| placeId / placeName | string? | set for geofence events, or when a manual check-in happens inside a place |
| lat / lng / batteryLevel | number? | |
| createdAt | timestamp | server time |
| acknowledgedAt / acknowledgedBy | timestamp? / string? | set once, by the partner only |

## `spaces/{id}/trips/{uid}`: shared trip ("heading to X")

There is one doc per member. Starting a trip overwrites the previous one. Only the owner writes it; both members read it.

| field | type | notes |
|---|---|---|
| destName | string | 1–60 chars, a saved place name or the partner's name |
| destLat / destLng | number | fixed when the trip starts |
| arriveRadius | number | 50–5000 m; the place's radius, or 150 m |
| destPlaceId | string? | set when heading to a saved place |
| status | `active` \| `arrived` \| `cancelled` | the background tracker sets `arrived`, or `cancelled` after 12 h |
| startedAt / updatedAt | timestamp | server time |
| etaAt | timestamp? | estimated arrival, updated at most every 2 min (sooner if it shifts by 3+ min) |
| remainingMeters | number? | straight-line distance × 1.3 |
| endedAt | timestamp? | server time when it ended |

## `spaces/{id}/pauses/{uid}`: open pause

The doc exists only while the member has paused sharing. Deleting it resumes sharing. Only the owner writes it; both members read it.

| field | type | notes |
|---|---|---|
| pausedAt | timestamp | server time |
| until | timestamp? | at most 24 h ahead; `null` means until resumed. The tracker deletes the doc when it passes |
