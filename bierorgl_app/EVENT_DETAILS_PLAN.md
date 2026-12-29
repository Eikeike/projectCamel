# Plan: event details as a recap

Status: planned on 2026-12-28. Steps 1 to 5 are done, next is step 6. Paths are
relative to `bierorgl_app/`.

## Goal

Opening an event shows a recap of it: numbers, podium with a race replay, funny
high- and lowlights, a timeline. It should be fun to look at the morning after.
Everything the current screen can do stays: viewing all event data and runs,
creating, editing and deleting.

An event is usually one evening, but can last several days (Hurricane festival).

Decided with Tim:

- All ten awards below, and the race replay, are part of the first version.
- A podium only compares runs of one size. It starts with the one drunk most often at
  the event; chips switch to the other sizes.
- Sharing the recap by link comes later and is **not** part of this plan
  (see "Prepared for sharing").

## Before starting

- The working tree may still hold uncommitted, finished work: flat app bar
  (`lib/main.dart`), clipped event tiles (`lib/widgets/event_list_tile.dart`) and
  `test/event_screens_test.dart`. Keep it. Ask Tim to commit it first.
- No change to the backend or the local schema is needed. Do not bump
  `schemaVersion`: that wipes runs that were never uploaded (see `SYNC.md`).

## Today

`lib/screens/event_edit_screen.dart` (`EventEditScreen`) does everything: without
an event it creates one, with an event it shows the greyed-out form plus the runs
("Verlauf"), and a pencil switches to editing. It is opened from:

- `lib/screens/new_event_screen.dart` (`NewEventScreen`, the Events tab): tile and "+"
- `lib/screens/profile_screen.dart` (`_MostEventCard`, "Meistgetrichtert")

## Screens after the change

**`EventDetailScreen(eventId)`**, new, `lib/screens/event_detail_screen.dart`

- Shows the recap. Both places above open it for an existing event.
- Watches the event by id, so edits and synced changes show up immediately.
  If the event is gone: "Dieses Event gibt es nicht mehr".
- App bar without a title (the name is the headline below it). The pencil only
  shows if `AuthState.canModifyEvent` allows it, and opens `EventEditScreen`.

**`EventEditScreen({event})`**, only the form now

- "+" still opens it empty to create an event.
- Same fields, date pickers, `LocationPicker`, validation and delete dialog as
  today. The read-only mode and the run list move out.
- Saving returns to the details. Closing discards the changes. Deleting returns
  to the screen the details were opened from, not to the deleted event.

## Layout, top to bottom

| # | Section | Content | Hidden if |
|---|---|---|---|
| 1 | Header | Name, date or date range, description, "Zwischenstand" while running | never |
| 2 | Zahlen | Litres, runs, people, one silly line | no runs |
| 3 | Podium + race | Top 3 people, race replay below | no run by a known user |
| 4 | Awards | About 6 cards, high- and lowlights | under 5 runs or under 2 people |
| 5 | Timeline | Runs per hour or per day | under 5 runs |
| 6 | Dein Abend / Dein Event | Own runs, litres, best time, podium rank, new personal best | user has no run here |
| 7 | Map | Event location, not interactive | no location |
| 8 | Alle Trichterungen | `SliverSessionList`, a tap opens `SessionScreen` | shows "Noch keine Trichterungen" |

An upcoming event therefore shows header, map and the empty message.

Silly line, for example: "14.5 L in 3:12 min reiner Trichterzeit. Das sind 1.5
Kästen." Pure drinking time is the sum of `durationMS`; one Kasten is 10 L. Below
5 L, count half litres instead of Kästen.

UI text is German, like the rest of the app. Decimals use a point ("0.5 L"), everywhere.

## Definitions

**Party day.** A night belongs to the day it started on. A party day runs from
07:00 to 07:00 local time (one constant). A run at 03:00 on Sunday belongs to
Saturday. Days come from the runs, not from the event's dates, because those are
often missing.

**Phase.** `upcoming`, `running`, `over`. An event ends with the last party day of
`dateTo ?? dateFrom` or of its last run, whichever is later. Without a date and
without runs, treat it as upcoming. Use the same rule for the green dot in
`EventListTile`: today an event with only a start date stays green forever.

**Main size.** The `volumeML` with the most runs, preferring standard sizes
(`VolumeFilter.isStandardSize`). Tie: the size more people drank, then the larger.

**People.** Guests count like everyone else. Runs of deleted accounts
(`userID == null`) count for totals and the timeline, but never win anything.

## Podium and race

- Podium: each person's fastest run in the main size, top 3. Reuse `PodiumSession`
  (`lib/widgets/leaderboard/podium_widget.dart`). Tapping a step opens the run.
- Several standard sizes (`VolumeFilter`): a chip for each, smallest first, main size
  chosen. The race below belongs to the chosen size. Awards and "Dein Abend" always go
  by the main size. Only one size: no chips, the size is in the heading.
- Odd sizes get no chip. They only have a podium if nobody drank a standard size.
- Race: a card below the podium with one funnel per podium run and a button
  "Rennen starten". The funnels empty in real time along the real measurements,
  each one right below its podium step (2, 1, 3). They stay small. A funnel that is
  done shows its time and place. Can be replayed.
- Funnel (`FunnelPainter`): valve closed and a head of foam before the start, then the
  valve opens. The level goes from the rim (100 %) to the bottom of the funnel (0 %),
  not of the hose, so the last second can be followed. The hose is only full or empty.
  Theme colours only, no beer colours.
- Fill level at time `t`: share of ticks in `valuesJSON` that are `<= t`,
  interpolated between ticks. **Use the raw ticks, not `flowCurve`:** `flowCurve`
  starts at the first tick, but `durationMS` is the last tick counted from the
  start signal. With `flowCurve`, finish times would not match the podium.
- A run without a measurement gets no funnel, its column stays empty. Under two
  funnels: no race card.
- Does not start by itself. With `MediaQuery.disableAnimationsOf`, show the end
  state directly.

## Awards

Lowlights joke about a run, never about someone drinking little.

| Award | Tone | Rule | Only if |
|---|---|---|---|
| Feuerwehrschlauch | high | Highest `peakFlow` | run has a measurement |
| Über sich hinausgewachsen | high | Largest improvement in % on the person's earlier best in the same size | they had an earlier run in that size |
| Jungfernfahrt | high | First run ever (can be several people) | not everyone's first; above 3 people show the count |
| Uhrwerk | high | Smallest standard deviation / mean of times in one size | 3 or more runs in that size |
| Fass ohne Boden | high | Most litres | 2 or more runs, no tie |
| Genießer des Abends | low | Slowest run in the main size | 4 or more runs in that size, not on the podium |
| Denkpause | low | Longest gap between two ticks, with a small curve marking it | 0.5 s or more; ignore the last 5 % of ticks (foam dripping) |
| Formkurve | low | Largest slowdown in % from first to last run of a party day, same size | 10 % or more |
| Doppelschlag | low | Shortest time between two runs of one person | 10 min or less |
| Letzte Runde | low | Latest run, by time since the start of its party day: "04:37 Uhr, Max" | event is over |

- "Earlier" means before the event's first run, so an old recap never changes when
  new runs are added elsewhere.
- **Choosing about 6:** up to 3 per tone, filled up from the other tone if one is
  short. Pick one at a time, always the award whose person appears least so far
  (podium included); ties go by the order of the table. Same input, same result.
- The thresholds are guesses. Check them against real events (step 6).
- `startedAt` is when a run was **saved**, not when it was drunk
  (`new_session_screen.dart`, `_handleSave`). Accepted; "Doppelschlag" can be a
  little off.
- For an event of several days, "Genießer des Abends" becomes "Genießer des
  Events".

## Timeline

**One party day (the normal case):** bars per hour from the first to the last run,
no day picker. Below: "Primetime 23:00–24:00 Uhr". Hours without runs stay visible.

**Several party days:** chips "Gesamt", "Fr 19.6.", "Sa 20.6.", … with "Gesamt"
selected first.

- "Gesamt": one bar per party day and "Stärkster Tag: Samstag".
- A day: the hourly view of that day.
- Only days with runs get a chip. The row scrolls horizontally.

If the last third of a day's runs is at least 10 % slower (median L/s) than the
first third, add a line such as "Gegen Ende 18 % langsamer". Needs 9 runs that day.

Use `fl_chart` (already a dependency). The day chips only change the timeline;
podium and awards always cover the whole event.

## Code structure

Keep all calculation out of the widgets:

- `lib/models/event_recap.dart`: immutable result (`EventRecap`, `RecapAward`,
  `RecapDay`, …). Awards carry a type and values; the widget writes the text.
- `lib/services/event_recap_service.dart`: a pure function from event, runs with
  measurements, participants' earlier runs and `now` to an `EventRecap`. No
  Flutter, Riverpod or database imports. Extend `SessionCalculatorService` where
  it fits.
- `lib/repositories/sesion_repository.dart`: two queries: the event's runs **with**
  `valuesJSON` (`_query(withValues: true)`), and earlier runs of a set of users
  without it.
- `lib/providers.dart`: `eventRecapProvider`, a `StreamProvider.family` by event id
  using `watchQueryMulti` on events, sessions and users.
- `lib/widgets/event_recap/`: one widget per section.
- "Dein Abend" is calculated separately from the recap. It is personal and will
  not be shared.

Bad or missing `valuesJSON` must only drop that run from measurement-based awards
and the race, never break the page.

Reuse `SectionTitle`, `SectionCard`, `UserAvatar`, `LocationPicker(isEditing:
false)`, `SliverSessionList` and `core/formatters.dart`. Colours come from the
theme, so light, dark and legacy mode all work.

## Steps

Each step leaves the app working. Run `flutter analyze` and `flutter test` after each.

1. **Split the screens.** `EventDetailScreen` with header, map and runs;
   `EventEditScreen` reduced to the form; both callers switched. Test create, edit,
   cancel, delete and the pencil's visibility.
2. **Calculation.** Models, service, queries, provider, unit tests. No UI.
3. **Numbers, podium, "Dein Abend".**
4. **Awards and timeline.**
5. **Race replay.**
6. **Tune with real data.** Dev has a copy of prod's data. Look at a small, a normal
   and a multi-day event with Tim and adjust thresholds and texts.

## Tests

- Service: party day around 07:00 and midnight; one evening and a festival; main
  size and its ties; every award with a winner and with its condition not met;
  award choice is stable and spreads people; deleted users; missing or broken
  measurements; events with 0, 1 and 4 runs; phases without `dateTo`.
- Widgets: upcoming, running and finished event; day chips only for several days;
  race ends with the times shown on the podium.
- `test/event_screens_test.dart` opens an event and scrolls it, looking for
  "Veranstaltungsort" and a `CustomScrollView`. Adapt it to the new screen but keep
  what it checks: the app bar must not change colour while scrolling. It also
  shows how to start the real app with fake providers.

## Poster

The share button in the app bar opens `EventPosterScreen`: the event as a festival
poster (`EventPoster`, 1080 x 1920 for stories), shared as a PNG. Decided with Tim on
2026-12-29:

- Podiums for 0.5 L and 0.33 L, only the one there is. Without both, the main size.
- Everyone else in the lineup below, most beer first. All names may be on it.
- The coordinates are optional, off by default. No address, no place name.
- Always the same look, independent of the theme. No awards, no profile pictures.
- Only the story format for now.

## Prepared for sharing

Later, a link should open the recap for people without the app. For now this only
means: `EventRecap` holds plain data, and "Dein Abend" stays out of it. Still open
for that plan: whether the server calculates the recap or the app uploads a
finished one, which time zone applies, and whether names, guests and the location
may be public.

## Not part of this

Noticed on the way, separate from this work:

- Event search: the X clears the filter but leaves the text in the field.
- `EventListTile` shows English text ("From", "Until", "No date").
- `NewEventScreen` is a misleading name for the event list.
- The admin flag only reaches the app at login, not on token refresh. Fix before
  the next backend release to prod.
