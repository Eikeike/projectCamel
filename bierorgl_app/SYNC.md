# Local database & sync

The app is offline-first: everything is read from a local SQLite database, and
`SyncService` keeps it in sync with the Trichter API. Server-side rules are in
the trichter-api readme ("Sync rules").

## Where things live

| What | Where |
| --- | --- |
| Opening the DB, schema, migrations, sync cursor | `lib/services/database_helper.dart` |
| Data types (`User`, `Event`, `Session`, leaderboard filters) | `lib/models/` — each has `fromDb`/`toDb` and, if synced, `fromServer`/`toServer`. Raw maps only exist inside those. |
| Reading/writing a table | `lib/repositories/` (one repository per table) |
| Pending/synced bookkeeping shared by Event and Session | `lib/repositories/synced_table.dart` |
| Push/pull with the server | `lib/services/sync_service.dart` |
| The user's groups, and the active one | `lib/repositories/group_repository.dart`, `activeGroupProvider` in `lib/providers.dart` |
| Join, invite, leave, manage a group | `lib/services/group_service.dart` |
| Invite links (`bierorgl://join/<code>`) | `lib/services/invite_link.dart`, opened by `AuthGate` in `lib/main.dart` |
| When a sync runs (debounce, one at a time) | `lib/services/auto_sync_controller.dart` |
| Profile pictures: upload, download, local files | `lib/services/avatar_store.dart` |
| Taking/choosing a photo and cropping it | `lib/services/avatar_picker.dart` |
| How a user is displayed (guest, deleted user) | `User.displayName` / `userDisplayNameSql` in `lib/models/user.dart` |
| Tests for all of the above | `test/sync_service_test.dart`, `test/groups_test.dart`, `test/group_screens_test.dart`, `test/avatar_test.dart` |

Screens never touch the database directly. They watch StreamProviders in
`lib/providers.dart`, which re-run their query when a repository announces a
change on the change bus (`DbTopic`).

## Rules for local writes

- Only repositories write to User/Event/Session.
- A local write sets `syncStatus` to `PENDING_CREATE` / `PENDING_UPDATE` /
  `PENDING_DELETE`, increments `localRev`, adds a `DbTopic` to the bus and
  calls `onLocalChange` (which schedules a sync).
- Deletes are tombstones (`localDeletedAt` + `PENDING_DELETE`) until the
  server confirmed them; every query filters `localDeletedAt IS NULL`.
- Ids are client-generated UUIDs, so a run exists before the server knows it.

## Groups

Every event, run and guest belongs to one group, and the server only sends what
the user's groups own. `groupID` never changes.

- `AppGroup` and `GroupMember` are a copy of `GET /api/groups/`, replaced as a whole
  with every sync. `GroupMember` has the current members. People who left are still in
  `User`, because their runs stay.
- **What a screen shows:** events and leaderboard show the **active group**
  (`activeGroupProvider`, remembered per environment). The save form shows the people
  and events of the run's group. The own profile counts the runs in all groups.
- **`groupID` is null** if we don't know the group: the row was saved before the app had
  groups, or while the user was in none. It then shows in every group. The upload
  leaves the group out, the server picks one and the feed brings it back.
- **No groups in the table** means "in none" only if `Metadata.groupsLoaded` is set.
  Otherwise we haven't asked yet, or the server has no groups (`404`). Then nothing is
  filtered. In none, `NoGroupScreen` replaces the tabs.
- Joining, inviting, leaving and managing need a connection, they are never queued.
  `GroupService` writes the server's answer into the tables right away and starts a sync
  for the rest.
- Joining or leaving a group changes the epoch the server sends, so the next pull is
  a full resync (below). That is what adds or removes the group's rows.

## One database per account

The database survives a logout, so the same user finds their data again, including
what wasn't uploaded yet. `Metadata.loggedInUserID` says whose it is. When someone else
signs in, `DatabaseHelper.claimFor` empties it first; the logout dialog warns about rows
that would be lost. A sync that is still running for the previous user stops.

## How a sync works

**Push** (guests → events → runs, because runs reference the other two):
each pending row is uploaded. Afterwards it is marked `SYNCED` *only if its
`localRev` is unchanged*, so an edit made during the upload is uploaded next
time instead of being lost. Retrying is always safe: the server treats a
repeated POST as an update, and a 404 on DELETE counts as done.

**Groups**: `GET /api/groups/`, see above. If it fails, the sync goes on with the groups
we know.

**Permissions**: only the owner or an admin may change a row (a run belongs
to the user it is assigned to, an event to its creator; see
`AuthState.canModifySession`/`canModifyEvent`, which mirror the server). The
app hides edit buttons otherwise. If the server still answers 403 on PUT or
DELETE, the local change is dropped and the server's row fetched and restored.
A POST answers with the row the server stored; the app adopts it, because for
a known id the caller may not change, the server keeps its own version.

**Pull**: `GET /api/sync/?since=<cursor>` page by page until `has_more` is
false. An event or run whose payload has no `group` belongs to the entry's `scope`.
Each page is applied as one batch, in one transaction together with the
new cursor.
A row that still has unsent local changes is not overwritten (deletes from the
server still win). An entry that can't be parsed is logged and skipped, so it
can never block the sync for good.

## Profile pictures

The feed only carries a user's `avatar_version`, stored as `User.avatarVersion`
(no version: no picture). `UserAvatar` shows the file for that version;
`AvatarStore` downloads it once into the cache folder and deletes files no user
refers to after each sync. A failed download shows the initial and is tried
again after the next sync.

Changing one's own picture is the one write that is **not** queued: it goes to
the server directly and fails when offline. The app sends the section the user
picked (JPEG, at most 512x512), the server converts it to WebP.

## Full resync

The server's feed has an **epoch** (a random id, new for every database). The
app stores it next to the cursor and sends it with every pull (empty if it has
none yet, which also tells the server the app can handle resets). The server
answers `reset: true` when the cursor can't be continued: other epoch (database
was recreated, different server), cursor newer than anything on the server
(restored backup), or cursor older than a feed cleanup (`prune_seq`).

On `reset` the app sets the cursor to 0 and pulls everything, recording each
received id in `ResyncSeen`. Only after the last page it deletes `SYNCED` rows
that weren't received (`DatabaseHelper.finishResync`). Nothing is deleted up
front, so screens keep their data; rows with unsent changes are never
deleted; an interrupted resync (`Metadata.resyncPending`) continues on the
next sync. A second reset within one pull is treated as an error.

Sync runs on login, on returning to the app, on tab switches, after every local
write (debounced) and from the button in the settings.

## Changing the schema

Edit `_onCreate` and bump `DatabaseHelper.schemaVersion`. There are no
upgrade steps: an install with another version drops all tables, recreates
them and pulls everything again from cursor 0. Rows that were never uploaded
are lost; that is accepted. The exceptions are the steps from 6 (groups) and from 7
(event icons), which keep all rows and only pull again. Write values with `upsertRow`,
never `ConflictAlgorithm.replace` (it deletes and re-inserts the row, which
resets columns such as `localRev`).
