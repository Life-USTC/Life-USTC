# Life@USTC iOS capabilities

The [server specifications](https://github.com/Life-USTC/server/tree/5bfae602cf1bdf0ee4e719d530a827ee9c5bbe50/docs/features)
define business behavior and permissions. [The client inventory](server-capabilities.json)
maps each capability at that revision to its native, website or service entry
point. It records where to find the code. Verification is tracked separately.
The complete delivery outcome and remaining work live in
[Task #101](https://github.com/Life-USTC/Life-USTC/issues/101).

## Navigation and accounts

The app opens with a Life@USTC sign-in or anonymous browsing choice. University
CAS setup remains optional for grades and Blackboard assignments. The four main
destinations are Workspace, Calendar, Campus and Activities. The account menu
appears in the iPhone toolbar and the iPad sidebar. Each primary toolbar opens
Messages and returns to the same area on Back. Campus includes the university
tools and news reader.

Life@USTC uses Authorization Code with PKCE through ASWebAuthenticationSession.
The fixed public client is `life-ustc-ios`; its redirect is
`dev.tiankaima.life-ustc://auth/callback`. Tokens stay in Keychain. Logout and
backend changes discard in-flight private responses and clear the learning
cache used by timetable and Widget views. Grades, Blackboard data and feeds
remain independent university/local data sources.

Production registration and a real native grant are tracked separately in
[#100](https://github.com/Life-USTC/Life-USTC/issues/100). Fixture tests do not
establish production authentication.

## University grades

The app reads all terms directly from the university and saves one local
report. While signed in, a failed refresh keeps the previous report visible
with a retry action. Starting a new university sign-in or opening the
interactive login browser hides the old report until a fresh request succeeds.

The importer rejects errors, marked partial results, malformed rows, duplicate
lesson codes and omissions of previously saved terms in the same session.
An empty list of semesters can clear the report. An explicitly empty semester
can clear that term. The university response has no guaranteed course count
for a term. If an otherwise valid response silently omits just one course from
a listed term, the app treats that change as a correction.

## Catalog and subscriptions

- Courses, teaching sections and teachers have public searchable, paginated
  native lists and details. Sections can be filtered by semester; courses by
  education level. Course and teacher histories include retired sections through
  the dedicated history routes. Historical detail retains calendar export and
  suppresses new subscriptions. Teacher details include returned telephone and
  mobile values.
- Catalog includes an anonymous public schedule query with exact section and
  teacher codes, university room ID, weekday and Shanghai date filters. Results
  retain separate teacher identities and participation facts and open native
  section and teacher details. Pages load on request; reaching the server's
  100-page limit asks the user to narrow the filters.
- Section details use stable server IDs for schedules, exams and subscription
  actions. Meeting lists exhaust the scoped section-schedules pagination,
  including retired sections. No course-name search fallback chooses a write target.
- Catalog and timetable meetings use the Shanghai date of each timestamp.
  The room label falls back from a nonblank custom place to the supplied room
  name or code. Older section details that only include a numeric room ID
  leave the location blank. The timetable makes no extra request per room.
- Owners can inspect all subscribed semesters, append/remove one membership,
  and change its regular, auditor or teaching-assistant kind. These changes do
  not alter official university enrollment or replace other memberships.
- The app calls saved teaching sections Favorite Classes. The import preview
  applies the same labels to saved and newly selected classes.
- Subscriptions accept pasted course or teaching-section codes for a selected
  semester. The preview shows matches, unmatched codes and suggestions; users
  confirm selected sections before appending them. Existing memberships and
  their kinds are preserved.
- Subscriptions group by semester and show teachers. Meeting rows retain their
  teaching week, teacher links and available campus/building context.
- A combined refresh builds the timetable and exam cache from the same set of
  subscribed section details. Explicit meeting dates win over weekly patterns.
  An exam-only refresh reads the current subscriptions and pages through
  `/api/workspace/exams` for active sections. Retired sections still use their
  individual details so earlier exams remain available. Failed or partial reads
  preserve the previous cache. Empty subscriptions clear the corresponding data.
- The personal calendar reads the complete paginated date-range endpoint and
  includes classes, exams, assignment/task deadlines and Young activities.

The native subscription journey uses `/api/workspace/subscriptions/current`,
PATCH/DELETE `/api/workspace/subscriptions`, and PATCH
`/api/workspace/subscriptions/{jwId}`. Code import previews with POST
`/api/workspace/subscriptions/query` and appends confirmed internal section IDs
with POST `/api/workspace/subscriptions/batch`. Catalog identities and permissions
follow the pinned OpenAPI contract.

### Local university timetable

When signed out of Life@USTC, students can import a timetable through their
university login. The app checks the public semester list before sign-in.
Undergraduate timetables use the school's section IDs. Graduate timetables
cover the current semester in Shanghai. The app matches graduate course codes
on the device using the complete public list for that semester.

The catalog client reads the public terms, the section index at
`GET /api/catalog/semesters/{jwId}/section-index` and individual section
details by school ID. It sends no cookies, authorization headers or private
enrollment lists. Adding Life@USTC subscriptions requires the separate preview
and confirmation flow.

Choose **Add** during setup or **Extra Courses** in Settings. Search by title,
teacher or code, then refresh the local timetable to apply selections. Retry
keeps saved choices. After a successful refresh with confirmed enrollment,
the app can remove an unchanged extra course that the same university sign-in
added and the student deselected. It keeps older copies, edited courses and
entries whose ownership is uncertain.

The app saves the timetable once all selected courses and lectures finish
loading. A failed or incomplete read, a failed save, a change of account or
entering demo mode keeps the last saved timetable available. Retry starts the
full import again.

After a restart, a signed-out student can still see the imported timetable
and exams offline when the stored session matches the university sign-in.
The first import into an empty learning cache records a random session ID
alongside that data. Older caches with no record of their origin, mixed
sessions and interrupted account resets require a fresh import. This check
leaves grades, assignments and feed articles alone.

## Learning workspace

Workspace shows the current focus, urgent and upcoming items, and deadlines
grouped by today, the next three days and all pending work. Workspace and
Calendar rows open the matching section, exam, homework, todo or activity.
Each cached snapshot belongs to one account and period. A failed refresh
keeps the last complete result for that selection and offers a retry.

Blackboard keeps your saved assignments if a refresh fails or returns events
without any readable deadlines. Choose Retry to try again. If some deadlines
are readable, the list uses the last valid one for each assignment and course.
An empty calendar clears the list.

Opening a todo from Workspace or Calendar reads only that item with
`GET /api/workspace/todos/{id}`. A temporary failure keeps the last
confirmed item visible with a Retry button. A missing item or a change of
account clears the detail. On older servers that return HTTP 405 for this
request, the app reads pages until it finds the item or reaches the end.

The todo list loads all filtered pages and keeps the overall completion
counts. Editors send only changed fields and can clear notes or due dates.
A failed change keeps the draft or the last confirmed state.

Shared homework includes complete subscription coverage and server completion
timestamps. For teaching assistants, a passed deadline archives work without
manual completion. Compact homework rows identify major assignments and group
work when those flags are set. Workspace and teaching-section rows show a short
preview when the server supplies an assignment description.

The exam list and detail share one account-scoped snapshot. Upcoming, undated
and past exams stay separate. “Show these exams last” changes the order within
each group. The semester filter survives a refresh while that semester remains
available.

Exam times follow the Shanghai campus calendar. An end earlier than the start
falls on the following day. An exam moves to the past at its published end,
or at the last millisecond of its campus day when no end was provided.
Unknown dates stay in the list and have no widget or calendar entry.
The personal agenda uses midnight only to group untimed exams by date.
An end time without a start is labeled as an end. An incomplete interval
exports as a single calendar day with the known time in its notes.

The calendar subscription screen copies or shares the private URL supplied by
the server. Missing access and failed reads have explicit recovery states; the
app does not construct a feed token or place that URL in logs.

Personal calendars provide day, Sunday-first week, month and subscribed-semester
agendas, period navigation and Today. Weeks retain all seven day headings.
Section details share or copy the public iCal URL using the section JW identity;
combined exports select up to 50 subscriptions and use sorted, unique internal
section IDs.

Save to Calendar in the timetable and exam views writes separate calendars
for classes and exams. The app replaces only its own previously saved events
that are still in their original destination. Server accounts, the local
university schedule and demo data have separate records. When the current
account cannot be verified, reload the account and schedule before retrying.

After an upgrade or a device restore, Calendar may show duplicate events
from an earlier export. In Apple's Calendar app, open Calendars and temporarily
hide the older calendar to compare the schedules. Check individual entries
for personal notes or edits before removing any confirmed duplicates. Keep
the calendar and any entries you are unsure about.

## Community and files

Course, section, teacher, teaching-assignment and homework entries lead to their
own comments. Replies, reactions and focused threads use the server's viewer
permissions; suspended and hidden nodes do not expose contribution actions.
Comment drafts support visibility, anonymous posting and attachments, including
preserving or removing existing attachments when editing.

Uploads use reservation, byte transfer and completion before their IDs can be
submitted with a comment. Failed stages remain retryable. My Files provides
complete owned-file listing, quota, rename, deletion and authenticated local
previews. Public profiles show the server's public contribution projection.

Descriptions expose collaborative editing and the latest 20 changes. Teaching
sections expose shared-homework creation, editing, creator deletion and up to
50 audit entries. Public homework text can be read while signed out; personal
completion requires a Life@USTC account. Section homework editors include
collapsible writing suggestions that do not add validation restrictions.

Current comments and descriptions consume the canonical server HTML through
the shared native WebKit reader. Publications use the server's rendered body,
retaining block content and image order. Description history keeps exact source
Markdown because its API does not provide historical rendered HTML.

## Campus and activity discovery

Campus includes server publications and source filters, searchable campus links,
account pins, bus routes and saved boarding preferences, weather provenance and
forecasts, and room-map lookup. Campus search opens native catalog details. The
legacy feed reader remains under University services.

Public activity filters retain search, category, module, activity level,
organizer, source signup-list membership and time context across pagination and
undated results. Activity rows preserve upstream category, module and level
values; publication source rows identify their allowed hosts.

Public activity lists and calendars display each received page while remaining
pages load. An interrupted read keeps received activities visible; Continue
loading retries the unfinished page. Changing filters or calendar periods starts
a fresh read. Empty-calendar messages appear only after a successful complete
read. Complete cache replacement and export still require complete results.

Favorite activities and organizers retain confirmed settings on failed writes.
Canonical school organizers can be favorited when the server advertises support
for that identity. Messages shows the available activity changes in the app’s
language and names favorite organizers that publish new activities. The unread
filter refreshes after a message is read. Activity-time calendars compare only
server-provided known occupied intervals, separately from registration windows.
Unknown times and broad activity windows do not establish availability. Private
lists clear when the account changes.
Public Young week/month views use Sunday-first start-day grouping; the day view
also retains continuing events. Source signup-list membership is distinct from
registration status, and official signup remains the primary action.
Activity details prioritize the school organizing unit and show sponsors and
delivery organizations separately. Each organization opens its own activity
page. Series and individual sessions link to each other using public activity
IDs. Legacy organizer favorites retain their original records.

The shuttle planner uses the server's next trip, including service after a gap
in the timetable. It labels service dates and overnight arrivals in Shanghai
time. Older responses retain the published clocks and day type. Bus maps show
timetable estimates and refresh each minute without reporting GPS positions.
Valid recent local routes are restored, while authenticated bus preferences
take priority. Version selection uses localized effective dates.

## Account management

Account management opens the supported website pages for profile/avatar,
preferences, linked logins and passkeys, sessions and security activity,
authorizations, and account deletion. The website authenticates its own session
and confirms destructive actions. Administration uses the same supported Web
entry; an ordinary app grant does not confer administrator rights. Returning
refreshes the account and notifies workspace views to reload changed state.

This App's Activity reads only the current OAuth authorization's activity and
paginates using the server cursor. Failed pages retain already loaded history.
`AccountJourneyTests` exercises website handoff, return refresh, activity-page
retry and signed-out access; production account actions still need real-account
acceptance.

## Remaining parity

The final acceptance pass verifies native rendering, calendar exports, content
links and the remaining presentation requirements on iPhone and iPad. Public
details share canonical website URLs; registered custom URLs and associated
website links route to native destinations. Production associated-link delivery
requires the server association file, and publication rendering and complete
catalog history use their dedicated server routes.

Campus search uses the public catalog scope and provides a workspace-search
website entry. Campus links use the canonical resolver; workspace search and
counted link visits require the website's own session. Help links open the public
mobile, bot, MCP, CLI, Markdown and comment guides.
Account security and administration retain their declared session-only Web
boundaries. Service transports such as ingestion, GraphQL/MCP hosting and
operational metrics do not require mobile screens.

The native university demo uses a separate in-memory data store. It supplies
sample data locally and grants no server account access.

Private Blackboard data is never automatically published as shared homework.

## Verification

`ServerLearningTests` verifies native catalog/subscription wire contracts and
state transitions. `ServerDataProviderTests` covers snapshot identity, dates,
empty/failed reads and independent cached data. Session/auth tests cover stale
responses and token/callback binding. `ServerJourneyTests` drives the actual
app and URLSession against a bounded loopback HTTP fixture; it does not claim
server-side permission enforcement. Existing university/demo tests remain.

`WorkspaceJourneyTests` exercises home destinations, todo mutations, homework
completion, unknown-date exams and private calendar-feed actions using HTTP
fixtures. CI runs all unit tests and native journey suites on iPhone 17 and
iPad Pro 13-inch (M5). Both device jobs must pass the required Test gate
before the signed IPA build runs.
Manual branch validation uses `ci.yaml` with `beta=false`; the workflow's normal
main-branch delivery handles TestFlight. Visual changes include matched evidence
in their PR. macOS runner configuration belongs in personal environment setup,
not this repository's product documentation.

`CampusJourneyTests` and `YoungCampusJourneyTests` cover native discovery,
preferences, reminder recovery, publication filters and source navigation.
`CatalogParityJourneyTests` and `ParityNavigationJourneyTests` cover historical
catalog presentation, calendar modes and exports, sharing and guide handoff.

Each CI device job exports its named `after-*` PNG attachments into
`ios-server-screenshots-<iPhone|iPad>-<run-id>`. Download the artifact from its job
summary, extract it, and open `index.html` to browse by feature. Original PNG
bytes, including EXIF metadata, remain unchanged; the report records each
capture's test, device, attachment name and hash. The readable
[`required capture list`](../scripts/server_screenshot_coverage.json) covers 93
states per device, including the existing English and Chinese journeys. The
exporter maps the capture names to the selected device family; each device
must independently provide all 93 states. Test bundles remain in separate
`test-results-<iPhone|iPad>` artifacts, and one failed device job does not cancel
the other.
Missing captures or failed exports fail CI while preserving the partial gallery
and its missing-capture report. The UI test outcome is reported separately.
This is fixture evidence from the existing native suite; it does not establish
all-screen, all-locale or production-account coverage. Fastlane snapshots
continue in their existing workflow.

### Native calendar week policy

All native calendar week and date-picker boundaries use Sunday-first Gregorian
dates in Asia/Shanghai, including personal calendars, the timetable and Widget.
Public Young Sunday grids retain their existing start-day grouping. The first
teaching-calendar row is the Sunday-containing week of the stored semester
start; the final row may extend past the term for display. Week/day membership
uses an exclusive next-day/week boundary. Actual meeting dates and deadlines
are not changed to fill a row. Explicit meeting dates win over stored week
positions; undated meetings retain the API's stored weekIndex and Mon1…Sun7
weekday encoding, clipped to the stored semester dates. A selected calendar
week label does not rewrite a rescheduled meeting's teaching week.

Lecture cards, details, the landscape chart and widgets show Shanghai clock
times and localized weekdays. The grid uses published period numbers 1–13
when available. If numbers are missing or invalid, it estimates the occupied
rows from the meeting times and keeps the card within the grid. This fallback
never changes the original meeting times or claims estimated period numbers
in the detail sheet. The chart marks out-of-hours meetings with their actual
start time. Widget entries update at meeting boundaries and campus midnight.
