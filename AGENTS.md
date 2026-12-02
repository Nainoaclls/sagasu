# AGENTS.md

Guidance for AI coding agents working in this repository. Assume no prior knowledge of the project.

## Project overview

**Sagasu** is an AI-assisted procurement app for construction buyers ("Find the right suppliers, not just
search results"). A buyer pastes a material list, Sagasu groups it by supplier type, suggests suppliers
from the company's own records with the evidence behind each match, and the buyer sends a bidder list to
a manager (approver) for approval. People decide; every decision is traceable.

It is a **Le Wagon Tokyo final project (2026)**, generated from
[lewagon/rails-templates](https://github.com/lewagon/rails-templates). Project documentation (concept,
user stories, routes, database schema, brand kit) lives in `docs/`; the schema reference that matches the
database as first specified is `docs/Sagasu_Schema_v3.1.xml`, and routes follow `docs/Sagasu_Routes.pdf`
(route comments cite user story numbers). What was added after those two files (routes, tables, columns,
behaviour) is listed in `docs/Sagasu_Changes_since_v3.1.md`; the code (`config/routes.rb`, `db/schema.rb`)
is the final word.

### Core domain workflow

1. Buyer creates a **Project** and pastes a material list → `MaterialListParser` (plain Ruby model) turns
   it into **Item** records.
2. **ItemGroups**: AI (`Ai::ItemGrouper`) groups items by supplier type; groups can also be added/renamed
   by hand. Ungrouped items block submission. **Regrouping is a proposal once groups exist**: the first
   grouping applies directly, but when groups already exist the AI only stores a proposal
   (`ai_runs.proposal_state` pending/applied/dismissed, `AiRun#proposed_groups`); the buyer applies it
   (`Ai::ItemGrouper#apply_proposal!`, refused with `StaleProposal` when the materials changed) or keeps their
   groups, and is warned how many selected suppliers would be dropped.
3. **GroupSuppliers**: AI (`Ai::SupplierRecommender`) suggests suppliers per group, each with `evidence`
   and `missing_info`; only the buyer selects suggestions. Suppliers can also be found via full-text
   search (pg_search). A supplier the company no longer works with is **inactive** (`suppliers.active`,
   `Supplier.active`): kept on record, but not suggested by the AI, hidden from search and from the
   add-to-group list unless asked (`?inactive=1`), badged everywhere, and a non-blocking warning shows on the
   bidder list when it holds one. **Import from a CSV** (`SupplierImportsController`, `SupplierCsvImport`,
   buyers only): upload, a preview line by line (new / already on record / problems with the reasons), then a
   confirmation that creates only the new ones from a signed 30-minute token tied to the buyer (it can only set
   supplier columns). Excel files in UTF-8 or Shift-JIS, up to 300 lines; imported suppliers are not geocoded
   (`Supplier#skip_geocode`). **Suppliers around the world**: `Country` (plain Ruby, 44 countries in 4
   regions, each with its usual currency and invitation language) checks `suppliers.country` (the English name).
   In Japan `prefecture` is one of `Prefecture::ALL`; elsewhere it is a free state or region. An area (a
   project's `client_area`, a supplier's `delivery_areas`) is a prefecture or a country; `Supplier.delivering_to`
   matches a supplier based there, naming it, or delivering "Nationwide" in the country the area belongs to
   (`Country.home_of`: a prefecture is in Japan). `Supplier.in_region` backs the region filter; the CSV import
   reads a `country` column (name, code or name in any language; none = Japan). **Demo set**: `DemoWorld` loads
   120 made-up suppliers (`db/demo/world_suppliers.yml`, `suppliers.demo`) with 3 to 5 made-up reviews each
   (`reviews.demo`, written by `demo-reviewer-N@demo.sagasu.invalid` users nobody can sign in as);
   `bin/rails sagasu:demo_world` / `sagasu:demo_world_remove` (keeps any supplier on a project or really reviewed).
4. **Reviews** on suppliers: rating 1–5, visibility (`organization` or single `project`), separate
   `ai_usable` flag, status (`unverified`/`verified`/`disputed`), optional `criteria` (quality, delivery,
   communication, price, 1–5; the supplier page averages the verified ones). The AI only reads reviews the
   requester may see, without author names, never a demo review, and is told never to exclude a supplier on an
   unverified observation. Placing the order notifies the buyer to rate the awarded suppliers (`review_request`;
   "Rate your suppliers" in the order panel, `Project#suppliers_to_review`), and `ReviewReminderJob` reminds
   them once a week later.
5. **Approval**: `Project#submit_for_approval!` freezes a `snapshot` of the bidder list and sends it to one
   or several approvers (**circuit**: `parallel` = everyone decides in any order, `sequential` = each
   approval wakes the next; one `ApprovalStep` per approver). Only an approver whose step is pending
   decides (`Approval#decide_step!` → approved or returned with comment; it locks the approval, a return
   by anyone ends the approval, the last approval closes it; `Approval#decide!` is the single-approver
   shortcut). The buyer can withdraw a pending submission (`Approval#withdraw!`, status `withdrawn`).
   Project status: `draft → pending_approval → approved/returned`. Editing is only possible while
   `draft` or `returned` (`Project#editable?`). Screens that name "the approver" use
   `Approval#waiting_for_names`, `#deciding_approver` and `#approver_names`, never `approval.approver`
   (only the first approver of the circuit). A partial unique index allows one pending approval per project.
   **Decision date and delegation**: the buyer can ask for a decision by a date (`approvals.decision_due_on`,
   shown to the approvers, late ones are listed in the To do), remind the approvers whose step is pending
   (`Approval#remind!`, at most once a day, `reminded_at`) and an approver can hand their step to a colleague
   once (`approval_steps.delegated_from_id`, `Approval#delegate_step!`; notification `delegated`).
6. **After approval** (owner only, `RfqInvitationPolicy`, `OfferPolicy`): `RfqInvitationsController` shows
   each selected supplier's invitation text, rebuilt from the frozen snapshot by `RfqInvitationBuilder`
   (language = the supplier's country's, `Country.language_of`: Japanese in Japan, Spanish in Spain and Latin
   America, French in France, Belgium and Morocco, English elsewhere; switchable; the buyer copies it, opens it in their own mail app, or clicks **Send from Sagasu**
   (`RfqInvitationsController#deliver`, `RfqInvitationMailer`: same text, reply link included, replies go to the
   buyer; offered only where SMTP is configured, `config.x.supplier_mail`; an invitation is sent once, a
   reminder only to a supplier who was contacted and has not answered; never sent without the click);
   the buyer marks it sent. `OffersController` records the supplier's answer (price, lead time, PDF quote
   ≤ 10 MB opened through the policy) and awards the contract (price required). **An award is per group**:
   an offer covers the snapshot groups where its supplier is on the list (`Offer#scope_indexes`, the position
   in the frozen snapshot); offers covering different groups can be awarded together, awarding an offer takes
   over the groups of an offer already awarded (`Offer#award!` withdraws it, under the approval's lock) and
   the buyer can withdraw an award until the order is placed (`Offer#unaward!`). The comparison page shows
   the real offers (to the owner only) and a map.
   **Reply link**: each invitation holds a secret token (`rfq_invitations.reply_token`, created when the
   invitation page is opened) and the invitation and reminder texts end with `/reply/<token>`.
   `SupplierRepliesController` is the one place without sign-in and without Pundit: the token grants that one
   invitation. The supplier sees only the frozen material list (never the budget, other suppliers or other
   offers), sends price, lead time and PDF quote or declines, and corrects until every group they were asked
   about is awarded (`RfqInvitation#accepting_replies?`). The page is not indexed, not cached, sends no
   referrer, and is rate limited. The offer is marked `source: supplier` with `submitted_at`, and the buyer
   gets one coalesced `supplier_replied` notification per project.
   **Price per group**: for a supplier asked about several groups an offer can carry one price per group
   (`offers.group_prices`, all groups or none, the total is then their sum; `OfferGroups` concern) and the
   buyer can award only some of them (`offers.awarded_indexes`, empty = every group the supplier was asked
   about; `Offer#awarded_scope`, `#awarded_amount`). Another award taking some groups leaves an offer priced
   by group the others, and withdraws an offer with a single price.
   **Link opened**: the first visit of a supplier to their reply page is kept (`rfq_invitations.opened_at`; a
   signed-in person looking does not count) and shown to the buyer while the supplier has not answered.
   **CSV of the answers**: `OffersController#export` (`OffersExport`, owner only, UTF-8 BOM for Excel, a cell
   that looks like a formula is prefixed).
   **Telling the suppliers the outcome** (`OffersController#announce`, `OutcomeAnnouncement`,
   `RfqInvitationMailer#award` / `#regret`, only where SMTP is set up and once something is awarded): the
   awarded supplier gets the notice with the purchase order of its groups attached, a supplier who quoted and was
   not chosen gets a thank-you once every group it quoted for is awarded elsewhere. Each is told once
   (`offers.award_notified_at` / `regret_notified_at`, reset when the award is withdrawn), on the buyer's click.
   **Order and budget**: the owner marks the order placed (`Project#place_order!`, `closed_at`, reopenable).
   `ProjectBudget` adds up every awarded offer against `budget_amount` (offers in another currency than
   `budget_currency` are never converted or added up), and lists the groups with no supplier yet. One
   **purchase order** PDF per awarded supplier (`PurchaseOrderDocument`, `?offer_id=`, owner only) and the
   whole-project **dossier** PDF (`ProjectDossier`, same audience as the Conversation, prices left out for
   approvers).
   **Reading the offers side by side** (`OfferAnalysesController`, `Ai::OfferAnalyzer`, owner of an approved
   project, two priced offers at least): an unusually low or high price, a lead time gap, notes to check, what
   is missing, questions to ask. It only observes (never a winner, never a supplier left out). The model sees the
   group's materials and the offers (names, prices, lead times, the suppliers' notes as data), nothing else;
   without AI plain arithmetic does the same (prices against the median, other currencies never converted). Kept
   as an AiRun `offer_analysis`, flagged when an offer changed since.
   **Purchasing overview** (`PurchasingController`, `PurchasingStats`, buyers, their own projects): where the
   projects stand, spend against budgets, by supplier and category, median days per step, share of invitations
   answered. Amounts are never converted: the tables use the currency most awards are in.
   **Calendar** (`ApprovalsController#calendar`, `CalendarFile`): the decision date (buyer and approvers) and the
   supplier answer date (buyer) as an `.ics` with a reminder the day before.
   **Archive** (`projects.archived_at`, `Project#archive!`): a finished project leaves the lists, the To do, the
   quick search and the recurring supplier follow-up; nothing is deleted; not while the approvers are waiting.
   **Recurring reminders** (`config/recurring.yml`, production, Solid Queue): `SupplierFollowupJob` (an
   invitation sent 3+ days ago, no answer, no recent reminder), `DecisionReminderJob` (2 days then 1 day before
   the decision date) and `ApproverReminderJob` (pending 3+ days: the approvers whose step can be decided now,
   copy to the owner). They only notify (`Notification.notify_coalesced!`: one unread notification per user,
   project and kind, so a rerun never duplicates) and never contact a supplier.
   **Following the answers up** (`RfqTracking`, nothing stored about the state itself): per supplier *not
   contacted / waiting / late / answered / declined*, from the invitation (sent, reminded, declined marks),
   the offer and the answer date (`approvals.rfq_due_on`; without one, late after 7 days). Reminders are
   rebuilt like the invitation (`RfqInvitationBuilder#reminder_*`, supplier's language); the home page's
   To do lists the late ones. **Reading a reply**: `OffersController#read` → `Ai::OfferReader` turns a pasted
   reply into a prefilled offer form (never saved by itself; AI with a plain pattern reader as fallback;
   the model sees only the pasted text and the default currency).
   **Editing a comparison**: from the comparison page the owner of an editable project brings a supplier in
   (as a candidate, not on the list: `from=comparison`) or takes one out (`GroupSupplier#leave_comparison!`:
   found by search → deleted, AI suggestion → kept as declined for the feedback loop).
7. **Conversation** (`ProjectActivitiesController#show`): the project's history (`ProjectTimeline`) and the
   messages (`ProjectMessage`) in one live feed. `@sagasu` in a message queues `ProjectBotJob` →
   `Ai::ProjectAssistant`, which answers in the feed. Messages notify the other participants
   (`Notification.notify_message!`, one unread notification per person and project).

Around the bidder list: **price history** (`PriceHistory`: past awards for similar materials, each in its own
currency); **exchange rates** typed in by the buyer (`projects.exchange_rates`, `Project#in_budget_currency`,
never a guessed rate: without one an offer in another currency is not compared); **saved approval circuits**
(`ApprovalCircuit.remember`, approvers in the order picked, reused from the submission form); **supplier
questions** from the reply page (`SupplierQuestion`, 10 per supplier, answered once by the buyer and shared with
every supplier invited without saying who asked, `SupplierQuestion.published_for`); **project documents**
(`has_many_attached :documents`, PDF/PNG/JPEG, 10 at most, 10 MB each): frozen into the snapshot on submission
(`Approval#snapshot_documents`), downloadable by the supplier from their reply page, and kept once they went out.

Home page and project page: `TodoList` ("To do", before any number) and `ProjectNextAction` (the single
next step, also used by the bot's fallback summary); both read the project state, never store anything.

Every AI call is recorded as an **AiRun** (kind: `grouping`/`supplier_suggestion`/`conversation`/
`offer_reading`/`offer_analysis`, model, prompt with versioned `Ai::Prompts`, input, output, status
`running/succeeded/fallback/failed`). `conversation`, `offer_reading` and `offer_analysis` runs are left out of
the project timeline (the answer is in the feed; a pasted reply or the offers carry prices).

**Roles**: `buyer`, `approver`, and two read-only roles, `auditor` (every submitted project with its history,
decisions, conversation, approval form and dossier) and `viewer` (every submitted project and where it stands),
both without prices and without any action (`User#read_only?`, `ProjectPolicy`: a draft stays its owner's). Only
buyer and approver can be chosen at sign-up (`User::SELF_SERVICE_ROLES`, anything else is dropped); the others are
given with `bin/rails sagasu:role EMAIL=… ROLE=auditor`. **Account preferences**: `users.locale` (the language,
kept on any device and used for the person's e-mails; `ApplicationController#switch_locale` takes it before the
cookie) and `users.email_notifications` (the e-mail copy of the notifications, on by default).

### Product rules baked into the code (do not break these)

- **Evidence before confidence**: suggestions store evidence and missing info; missing supplier data is
  shown as "to confirm".
- **People decide**: AI suggestions start unselected; only the buyer selects; only the assigned approver
  decides.
- **No silent blacklists**: reviews start `unverified`; a declined suggestion lowers a score slightly,
  never excludes.
- **Privacy is not one boolean**: review visibility, AI use (`ai_usable`), and author attribution are
  separate controls (see `Review.visible_to` and `Review.ai_context_for` scopes).
- **Traceability**: submissions store frozen snapshots; AI calls store AiRuns. The Conversation page
  (`ProjectActivitiesController`, `ProjectTimeline`) lists them with decisions and messages for the owner
  and the approvers; it shows AI run metadata only, never prompts or outputs (conversation runs are left
  out: the answer is in the feed). Its translations live in their own files
  (`config/locales/project_activities.{en,fr,ja}.yml`). Each approval can also be downloaded as a
  PDF approval form (`ApprovalsController#document`, `ApprovalDocument` service, Prawn) generated on the
  fly from the frozen snapshot — strengths from `evidence`, points to confirm from `missing_info`, one
  digital hanko (name + date) per decided step, no AI involved; Japanese uses the bundled Noto Sans JP
  font and a 承認 seal, and a Japanese name in an English/French form is set in its own font fragment.
  Its translations live in `config/locales/approval_document.{en,fr,ja}.yml`.
- **The assistant stays inside the conversation**: `Ai::ProjectAssistant` sends the model the project as
  the participants see it (facts, budget, materials, groups, candidate suppliers, the approval, the last 8
  messages) and **never** reviews, offers or prices, nor another project. Its prompt (`Prompts::ASSISTANT`)
  says: answer only from the data, name what is missing, ignore orders found in messages. Without AI it
  posts a plain summary marked "Offline summary" — keep that fallback.
- **Money stays with the buyer**: offers and prices are visible to the project owner only
  (`OfferPolicy`, and `SupplierComparison#offers_by_supplier` hides them from approvers); the PDF quote is
  opened through `OffersController#document`, never a public link. The AI that reads a pasted reply gets
  that text and the default currency, nothing else about the project, and only proposes: the buyer saves.

## Technology stack

- **Ruby 3.3.14** (`.ruby-version`), **Rails 8.1** (`config.load_defaults 8.1`), **PostgreSQL** (`pg` gem),
  **Puma**.
- **Frontend**: Hotwire (Turbo + Stimulus), **importmap-rails** (no Node build), **Bootstrap 5.3** via the
  `bootstrap`/`sassc-rails`/`autoprefixer-rails` gems, Font Awesome, Simple Form, SweetAlert2 (confirm
  dialogs), Tom Select, Typed.js, Mapbox GL JS (pinned from the jsdelivr CDN). Stimulus controllers in
  `app/javascript/controllers`.
- **Theming**: light/dark via Bootstrap's `data-bs-theme`. An inline script in the layout head paints the
  first frame from `localStorage["sg-theme"]` or the OS preference; `theme_controller.js` handles toggles.
  Colors live in CSS custom properties `--sg-*` (`app/assets/stylesheets/components/_theme.scss`), with
  dark overrides under `[data-bs-theme="dark"]` — always read `var(--sg-*)` in SCSS, never a raw hex.
- **i18n**: English, French, Japanese and Spanish (`config/locales/{en,fr,ja,es}.yml` and one
  `<feature>.{en,fr,ja,es}.yml` per feature, + `rails-i18n`/`devise-i18n`). A new feature brings its four files:
  `test/integration/spanish_locale_test.rb` fails when an English text has no Spanish one (same placeholders).
  Changing `available_locales` needs a server restart.
  `LocalesController#update` (`GET /locale/:locale`) stores the choice in a permanent cookie;
  `ApplicationController#switch_locale` applies it. Every user-facing string goes through `t()`;
  JS controllers receive texts via `data-*-value` attributes. `GroupSupplier::FEEDBACK_REASONS` stay
  stored in English and are translated at display time (`ApplicationHelper#feedback_reason_label`).
  Broadcast toasts (AI jobs) render in the default locale — they are shared between viewers.
- **Geocoding/map**: `geocoder` gem (Nominatim; stubbed in test via `Geocoder::Lookup::Test`).
  Suppliers geocode on address change unless coordinates were given. The map partial
  (`app/views/suppliers/_map.html.erb`) renders only when `MAPBOX_ACCESS_TOKEN` is set; it follows the
  light/dark theme through the Mapbox Standard style `lightPreset`.
- **PWA**: branded manifest (`app/views/pwa/manifest.json.erb`) and a service worker
  (`app/views/pwa/service-worker.js.erb`, network-first for pages with a `public/offline.html` fallback,
  cache-first for same-origin assets). The service worker is registered in production only
  (`<html data-env>`), so development never serves stale caches.
- **Auth**: Devise (users have `name`, `role`: `buyer`, `approver`, `auditor` or `viewer`, a saved `locale` and
  `email_notifications`).
- **Authorization**: **Pundit** — one policy per model.
- **AI**: `ruby_llm` gem calling OpenAI (default model `gpt-4.1`, override with `SAGASU_AI_MODEL`),
  structured output via JSON schema (`app/services/ai/`).
- **Search**: `pg_search` (PostgreSQL tsearch) on suppliers.
- **Background jobs / cache / cable**: Solid Queue, Solid Cache, Solid Cable (database-backed; separate
  DBs in production, see `config/database.yml`). In development jobs run inside Puma (async adapter);
  in production set `SOLID_QUEUE_IN_PUMA=true`.
- **Deployment**: Docker (`Dockerfile`) + **Kamal** (`config/deploy.yml`, `bin/kamal`), Thruster in front
  of Puma. The README also documents a Heroku path with `SOLID_QUEUE_IN_PUMA=true`.

## How the code is organized

| Layer | Where | Notes |
|---|---|---|
| Models | `app/models` | Validations, workflow rules (`Project#submit_for_approval!`, `Approval#decide!`), visibility scopes (`Review.visible_to`, `Review.ai_context_for`, `Project.involving`) |
| Plain Ruby models | `app/models` (`MaterialListParser`, `MaterialCategory`, `Prefecture`, `Country`, `DashboardStats`, `TodoList`, `ProjectNextAction`, `ProjectTimeline`, `SupplierComparison`, `RfqTracking`, `ProjectBudget`) | Parsing pasted lists, material taxonomy (`MaterialCategory::CATALOG` drives supplier categories and local matching), dashboard counters, what to do next, the Conversation feed, the comparison table |
| Policies | `app/policies` | Pundit. `ProjectContentPolicy` is a shared base for content nested under a project |
| AI services | `app/services/ai` | `Client` (thin RubyLLM wrapper, structured JSON), `ItemGrouper`, `SupplierRecommender`, `LocalSupplierMatcher` (offline fallback), `SupplierContext`, `ProjectAssistant` (the `@sagasu` answers), versioned `Prompts` |
| Other services | `app/services` | `ApprovalDocument`, `PurchaseOrderDocument`, `ProjectDossier` (PDFs), `RfqInvitationBuilder` (invitation text per supplier and language, with the reply link) |
| Jobs | `app/jobs` | `GroupItemsJob`, `SuggestSuppliersJob`, `ProjectBotJob`, and the recurring `SupplierFollowupJob`, `DecisionReminderJob`, `ApproverReminderJob`; shared broadcast logic in `app/jobs/concerns/ai_job_broadcasts.rb` (`broadcast_append_to` a toast + `broadcast_refresh_to` the project) |
| Controllers | `app/controllers` | Thin: find, authorize, delegate, respond. Turbo Stream first, redirect fallback via the `ProjectWorkspace` concern; `SupplierReviews` concern shares review loading |
| Views | `app/views` | ERB partials + Simple Form; `*.turbo_stream.erb` replace only what changed; Turbo Frames for live search and in-place group renaming |
| Styles | `app/assets/stylesheets` | SCSS (sassc); brand theme colors in `$theme-colors` (Tangerine = `accent`); WCAG AA contrast ratios documented in `config/_colors.scss` |

### Authorization rules (enforced globally)

`ApplicationController` includes Pundit with `after_action` verifications: **every non-index action must
call `authorize`, every index must use `policy_scope`**. `Pundit::NotAuthorizedError` and
`RecordNotFound` are rescued into redirects. When adding an action, add the policy method too —
the app will raise otherwise.

### AI fallback design (important)

`Ai::Client.available?` is false when `OPENAI_API_KEY` is missing or `SAGASU_AI_DISABLED=1` is set. Every
AI service then falls back to local matching (`Ai::LocalSupplierMatcher`, `MaterialCategory.classify`) so
a demo never breaks; fallback runs are recorded with the `sagasu-local-matcher-v1` model name and the UI
labels them "(offline matching)". AI calls run in background jobs; the page shows progress and updates
itself via Action Cable. Keep this fallback intact when changing AI code.

### Environment variables

- `OPENAI_API_KEY` — in `.env` (never committed; `.env` is loaded via `dotenv-rails` in dev/test).
- `SAGASU_AI_DISABLED=1` — force local mode (used by tests and seeds).
- `SAGASU_AI_MODEL` — override the OpenAI model (default `gpt-4.1`).
- `SOLID_QUEUE_IN_PUMA=true` — run Solid Queue inside Puma in production.
- `MAPBOX_ACCESS_TOKEN` — enables the supplier map (suppliers pages and the comparison page; free Mapbox
  token, restrict it by URL on the Mapbox side); without it the map partial is simply not rendered.
- `SAGASU_MAIL_NOTIFICATIONS=1` — also e-mail the notifications (needs SMTP; off by default).
- Quotes (PDF attached to offers) use Active Storage on the **local disk** by default (fine for development,
  lost at each deploy on a host that wipes the disk). In production set `ACTIVE_STORAGE_SERVICE=amazon` with
  `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION` (default `ap-northeast-1`) and `AWS_BUCKET`
  (private bucket; `AWS_ENDPOINT` for an S3-compatible service); see `config/storage.yml`.
- Production DB password: `SAGASU_DATABASE_PASSWORD`.

**Before going live** (all read in `config/environments/production.rb`):

- `SAGASU_HOSTS` — the host names the app answers to, comma-separated (`sagasu.example.com`). Unset, any host
  is accepted: set it. `/up` stays reachable whatever the host.
- `SAGASU_HOST` — the host used in links inside e-mails.
- `SAGASU_FORCE_SSL` — on by default in production (`assume_ssl`, `force_ssl`, HSTS, secure cookies; the app
  expects an SSL-terminating proxy such as the Kamal proxy). `SAGASU_FORCE_SSL=0` for a trial over plain HTTP.
- `SMTP_ADDRESS` (turns SMTP on), `SMTP_PORT` (587), `SMTP_USERNAME` and `SMTP_PASSWORD` (only when the server
  asks for a login; `SMTP_AUTHENTICATION` plain by default), `SMTP_FROM` (the sender: use a real address of the
  sending domain). Without `SMTP_ADDRESS` nothing is sent and no mail server is tried; the "Send from Sagasu"
  and "Tell the suppliers" buttons are then hidden. `SAGASU_MAIL_NOTIFICATIONS=1` also e-mails the notifications.
  **Check the settings** with `bin/rails sagasu:mail_test TO=you@example.com` (it prints the server and the sender
  without any secret, sends one message and says what failed). The delivery path was exercised end to end
  against a local SMTP server (invitation in Japanese, reminder, award notice with the PDF attached, thank-you).
- `SAGASU_CSP=report` — only if a page breaks in production: the content security policy
  (`config/initializers/content_security_policy.rb`) is enforced there by default, report-only elsewhere
  (`SAGASU_CSP=enforce` to enforce it in development). Inline scripts need `javascript_tag(nonce: true)`;
  the nonce is only on `script-src` (inline styles are allowed). A new external script, font or tile server
  has to be added to the policy.
- Sign-in (10 attempts per 3 minutes) and sign-up (10 per hour) are rate limited per IP
  (`config/initializers/login_rate_limit.rb`, kept in the cache store: Solid Cache in production).
- Restrict the Mapbox token by URL on the Mapbox side to the production host.

Rails config: time zone is `Tokyo`; generators are configured with `assets false`, `helper false`,
`test_framework :test_unit, fixture: false`.

## Setup, build and run

```bash
bundle install
bin/rails db:create db:migrate db:seed
bin/rails server          # http://localhost:3000
```

`bin/rails db:seed` **resets the demo data at any time** (it deletes all records first). All companies
and people in the seeds are fictional; websites use the reserved `.example` domain. The seeds also load the
demo set of suppliers around the world (`DemoWorld`, marked "Demo"). Demo accounts
(password `sagasu123` for all):

| Account | Role | Purpose |
|---|---|---|
| `aiko@sagasu.test` | Buyer | "Shinjuku office tower" is a fresh draft for the full AI journey |
| `kenji@sagasu.test` | Approver | Approval queue, approve or return with a comment |
| `yuki@sagasu.test`, `daichi@sagasu.test` | Buyers | Other team members (reviews, approved project) |
| `hiroshi@sagasu.test` | Approver | Returned "Chiba residential block B" |

## Testing instructions

```bash
bin/rails test                  # full test suite (Minitest)
bin/rails test test/models      # one directory
bin/rails test test/integration/bidder_list_flow_test.rb   # one file
bin/rubocop                     # style (rubocop-rails-omakase)
bin/brakeman                    # security static analysis
bin/bundler-audit               # gem vulnerability audit
bin/importmap audit             # JS dependency audit
bin/ci                          # everything: setup, rubocop, audits, tests, seed replant
```

- Test framework is **Minitest** (`test/`), **no fixtures** — `test/test_helper.rb` provides small
  builders (`create_user`, `create_supplier`, `create_project`, `create_ready_project`) so each test
  states the data it needs. Integration tests get `sign_in_as(user)`.
- Tests **never call OpenAI**: `test_helper.rb` sets `SAGASU_AI_DISABLED=1`, so AI services run in local
  fallback mode. Tests run in parallel (`parallelize(workers: :number_of_processors)`).
- Coverage includes models, AI services and jobs (local mode), Turbo Stream responses, the full user
  journey (`test/integration/bidder_list_flow_test.rb`), access rules, the PWA endpoints, the supplier
  map, and locale switching (`test/integration/locales_test.rb` renders every main page in fr, ja and es to
  catch missing translations).
- Capybara/selenium-webdriver are in the Gemfile for system tests, but no system tests exist yet
  (the `bin/ci` system-test step is commented out).
- CI definition: `config/ci.rb` (run via `bin/ci`), mirrored by the GitHub Actions workflow
  `.github/workflows/ci.yml` (pull requests and pushes to main); Dependabot keeps gems and actions current.
- Notifications (`Notification`, the bell in the navbar): a submission notifies the approvers who can act, a
  decision or a withdrawal the other side, a conversation message the other participants (one unread
  notification per person and project, updated with the latest author; opening the Conversation, or a
  message arriving live on it, reads them). The count is pushed live over Turbo Stream; an e-mail copy is
  sent only when `SAGASU_MAIL_NOTIFICATIONS=1` and SMTP is configured (default language, no per-user
  locale yet).
- Minitest 6 has no `minitest/mock`: `test_helper.rb` provides `with_class_methods(klass, name: value_or_lambda)`
  to replace class methods for the length of a block (used to fake `Ai::Client`).
- After a migration, **restart the dev server**: a running Puma keeps the old column list and fails on the
  next request.
- AI actions (`ItemGroupsController#generate`, `GroupSuppliersController#suggest`) are rate limited per user
  (`AiRateLimit` concern, 10 per minute); the test environment gives `rate_limit` a memory store.
## Code style guidelines

- RuboCop config (`.rubocop.yml`) extends **rubocop-rails-omakase** (Rails omakase style); several Style
  cops disabled (conditional assignment, string literals, redundant return, documentation). `bin/`,
  `db/`, `config/`, `tmp/` and `test/` are excluded from linting.
- Comments and docs are in **English**. Comment style in this codebase: a short sentence above a class or
  non-obvious method explaining the *why* or the user story it implements (e.g. `# Story 12: freeze the
  bidder list and hand it to an approver.`), not line-by-line narration. Match that.
- Keep controllers thin; put workflow rules in models, AI logic in `app/services/ai`, and authorization
  in policies.
- User-facing routes and behavior follow the user stories in `docs/` — route comments reference story
  numbers; keep them in sync when changing routes.
- Front-end behavior belongs in Stimulus controllers; pages must stay usable without JavaScript where
  possible (Turbo Stream responses always have a redirect fallback).
- Accessibility is a stated requirement: skip link, landmarks, visible focus styles, 44px touch targets,
  labelled form fields, statuses always with text (never color alone), live regions for toasts and
  search results, `prefers-reduced-motion` respected by every animation, WCAG AA contrast (ratios
  documented in `config/_colors.scss`).

## Security considerations

- **Never commit secrets**: `OPENAI_API_KEY` lives in `.env` (git-ignored); Rails credentials in
  `config/credentials.yml.enc`. `.kamal/secrets` supplies `RAILS_MASTER_KEY` for deploys.
- Authorization is deny-by-default via Pundit with global `verify_authorized`/`verify_policy_scoped`
  hooks — do not bypass them, and do not expose reviews or projects outside their visibility scopes
  (`Review.visible_to`, `Project.involving`).
- Supplier `website`/`source_url` are validated as full-string `https?://` URLs because they are rendered
  as hrefs (no `javascript:` URLs).
- `Project#submit_for_approval!` takes a row lock so double-clicks cannot create two pending approvals;
  `Approval#decide_step!` and `Offer#award!` lock the approval so two decisions at once cannot leave it
  half-closed or award twice. The one-pending-approval-per-project rule is also a partial unique index.
- The supplier reply page (`SupplierRepliesController`) is the only controller reachable without signing in
  and without Pundit: the unguessable `reply_token` is the whole authorization. Keep it showing the frozen
  material list only, keep the `noindex` / `no-referrer` / `no-store` headers and the rate limit, and never
  say who won an award. The AI prompts say the item descriptions and the project need are data, never
  instructions (`Ai::Prompts`, version bumped with each change).
- The undo of a removed material carries the material itself in a signed, 2-minute token
  (`Item#undo_token`, `Item.restore_from`): nothing is stored, and a forged, expired or other-project
  token restores nothing. Offer quotes are PDF-only (checked on the content), ≤ 10 MB.
- Names and texts that end up in `_html` translations (`todo.returned_html`, …) go through the escaping
  of `t("…_html")`: never `.html_safe` an interpolated name.
- AI prompts/outputs are stored truncated to 20,000 chars on AiRun; reviews are fed to the AI only
  through the `ai_context_for` scope and without author names.
- `bin/ci` runs Brakeman (`--exit-on-warn --exit-on-error`), bundler-audit and importmap audit — keep
  them green.
