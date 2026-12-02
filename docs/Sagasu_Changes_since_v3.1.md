# What changed after the routes PDF and schema v3.1

`Sagasu_Routes.pdf` and `Sagasu_Schema_v3.1.xml` describe the app as first specified. They are kept as the
reference of the original design; this page lists what was added afterwards, so the two stay readable.
The code (`config/routes.rb`, `db/schema.rb`) is always the final word.

## Routes added

| Route | Controller#action | What it is for |
|---|---|---|
| `GET /palette` | `palettes#show` | List of pages and projects inside the quick-search dialog (Ctrl/⌘ + K), loaded lazily |
| `POST /projects/:id/duplicate` | `projects#duplicate` | New draft from a project (details, materials, groups) |
| `GET/PATCH/DELETE` on `projects/:id` (`edit`, `update`, `destroy`) | `projects` | Manage a project's details |
| `POST /projects/:id/items/restore` | `items#restore` | Undo of a removed material (signed token, 2 minutes) |
| `GET /items/:id/row`, `edit`, `update`, `destroy` | `items` | Edit a material in place (Turbo Stream), remove it |
| `GET /item_groups/:id/comparison` | `supplier_comparisons#show` | Candidates of a group side by side, with the received offers and a map |
| `GET /projects/:id/activity` | `project_activities#show` | The **Conversation**: project history and messages in one feed |
| `PATCH /projects/:id/activity/read` | `project_activities#read` | The open page marks live messages as read |
| `POST /projects/:id/project_messages` | `project_messages#create` | A message in the Conversation (`@sagasu` asks the assistant) |
| `GET /notifications`, `GET /notifications/:id`, `PATCH /notifications/mark_all_read` | `notifications` | The bell: list, open (marks read), mark all read |
| `GET /approvals/:id/document` | `approvals#document` | The approval form as a PDF, one hanko per decided step |
| `PATCH /approvals/:id/withdraw` | `approvals#withdraw` | The buyer takes a pending submission back |
| `POST /approvals/:id/remind`, `PATCH /approvals/:id/delegate` | `approvals` | The buyer reminds the approvers whose decision is awaited (once a day); an approver hands their step to a colleague |
| `GET /purchasing` (`?period=all|12m|90d`) | `purchasing#show` | The buyer's purchasing overview: spend against budgets, by supplier and category, how long each step takes |
| `GET /approvals/:id/calendar` (`.ics`) | `approvals#calendar` | The decision date and the supplier answer date as a calendar file |
| `PATCH /projects/:id/archive`, `PATCH …/unarchive` | `projects` | Put a finished project away (out of the lists, nothing lost) or bring it back |
| `POST /item_groups/:id/offer_analysis` | `offer_analyses#create` | Have the offers received for a group read side by side (AI, or plain figures) |
| `GET /approvals/:id/purchase_order` (`?offer_id=`) | `approvals#purchase_order` | The purchase order of an awarded offer as a PDF, one per supplier, owner only |
| `GET /projects/:id/dossier` | `projects#dossier` | The whole project as one PDF (same audience as the Conversation; prices left out for approvers) |
| `PATCH /projects/:id/place_order`, `PATCH …/reopen_order` | `projects` | The buyer marks the order as placed (the project is done), or reopens it |
| `POST /projects/:id/item_groups/apply_proposal`, `…/dismiss_proposal` | `item_groups` | Apply the AI's regrouping proposal, or keep the current groups |
| `POST /approvals/:id/rfq_invitations/:id/deliver` (`?kind=reminder`) | `rfq_invitations#deliver` | The buyer sends the invitation, or a reminder, by e-mail from Sagasu (reply link included, replies to the buyer); only where SMTP is set up |
| `PATCH /approvals/:id/offers/:id/unaward` | `offers#unaward` | Withdraw an award (until the order is placed) |
| `GET /approvals/:id/offers/export` (`.csv`) | `offers#export` | Every supplier's answer as a CSV for Excel, owner only |
| `POST /approvals/:id/offers/announce` | `offers#announce` | Tell the suppliers how it ended: award notice with the purchase order, thanks to the others (on the buyer's click, where SMTP is set up) |
| `GET /suppliers/import/new`, `POST /suppliers/import`, `POST …/confirm`, `GET …/template` | `supplier_imports` | Import suppliers from a CSV: upload, preview line by line, confirm; a template to download |
| `GET /reply/:token`, `PATCH /reply/:token`, `PATCH /reply/:token/decline` | `supplier_replies` | The supplier's private page, no sign-in: send an offer or decline. The token is the only key |
| `GET /approvals/:id/rfq_invitations`, `…/:id`, `PATCH …/:id/mark_sent` | `rfq_invitations` | Contact each supplier of an approved bidder list (text in the supplier's language) |
| `PATCH /approvals/:id/rfq_invitations/due`, `PATCH …/:id/decline`, `…/:id/reopen`, `…/:id/remind` | `rfq_invitations` | Follow the answers up: the answer date, decline / reopen a supplier, note a reminder sent |
| `POST/PATCH /approvals/:id/offers`, `PATCH …/:id/award`, `GET …/:id/document` | `offers` | Record a supplier's offer (price, lead time, PDF quote), award the contract, open the quote |
| `POST /approvals/:id/offers/read` | `offers#read` | Read a pasted supplier reply and prefill the offer form (nothing saved) |
| `DELETE /group_suppliers/:id` | `group_suppliers#destroy` | Leave a comparison (off the list and out of the candidates) |
| `GET/POST/PATCH /suppliers/new`, `create`, `edit`, `update` | `suppliers` | Buyers keep the supplier records |
| `PATCH /reviews/:id` | `reviews#update` | An approver verifies or disputes an observation |
| `GET /locale/:locale` (`en`, `fr`, `ja`, `es`) | `locales#update` | Spanish joined the language switch |
| `DELETE /approval_circuits/:id` | `approval_circuits#destroy` | Forget a saved approval circuit |
| `POST /reply/:token/questions` | `supplier_replies#ask` | The supplier asks the buyer a question from their reply page |
| `PATCH /approvals/:id/supplier_questions/:id` | `supplier_questions#update` | The buyer answers once, and may share the answer with every supplier invited |
| `POST /projects/:id/documents`, `GET …/:id`, `DELETE …/:id` | `project_documents` | Plans and specifications attached to a project |
| `GET /reply/:token/documents/:blob_id` | `supplier_replies#document` | The supplier downloads a document that went out with the request (only those frozen in the snapshot) |
| `GET /suppliers` (`?region=`) | `suppliers#index` | The search can be narrowed to a region of the world |
| `GET /suppliers/:id` (`?project_id=`) | `suppliers#show` | Coming from "Rate your suppliers": the review form is set to that project |

## Tables and columns added

| Table | Columns / notes |
|---|---|
| `approval_steps` | `approval_id`, `approver_id`, `position`, `status` (`waiting`/`pending`/`approved`/`returned`/`skipped`), `comment`, `decided_at`. One per approver of a submission; unique per approval and approver |
| `approvals` | `circuit` (`parallel`/`sequential`); `status` gained `withdrawn`; `rfq_due_on` (the date suppliers are asked to answer by). `approver_id` stays as the first approver of the circuit |
| `notifications` | `user_id`, `project_id`, `actor_id` (nullable), `kind` (`submitted`/`approved`/`returned`/`withdrawn`/`message`/`reminder`/`delegated`/`supplier_replied`/`supplier_followup`/`decision_reminder`/`approver_overdue`/`approver_overdue_owner`), `read_at` |
| `project_messages` | `project_id`, `user_id` (null for Sagasu's answers), `body`, `bot`, `ai_run_id` |
| `rfq_invitations` | `approval_id`, `supplier_id`, `user_id`, `sent_at`, `reminded_at`, `declined_at`, `opened_at` (first visit to the reply page), `reply_token` (unique; the key of the supplier's private page). Only what the buyer did is stored; the text is rebuilt from the frozen snapshot, and where a supplier stands (waiting, late, answered…) is computed (`RfqTracking`) |
| `offers` | `approval_id`, `supplier_id`, `price`, `currency`, `lead_time_days`, `comment`, `awarded`, `awarded_at`, `source` (`buyer`/`supplier`), `submitted_at`, `group_prices` (a price per group, all or none), `awarded_indexes` (the groups an award covers; empty = all), `award_notified_at` / `regret_notified_at` (the supplier was told the outcome). Unique per approval and supplier. Several can be awarded together when they cover different groups of the snapshot (checked in code under the approval's lock; the old one-per-approval index is gone) |
| `suppliers` | `contact_name`, `email`, `phone`, `active` (false = no longer a partner: kept on record, not suggested) |
| `approvals` (more) | `decision_due_on` (decision wanted by), `reminded_at` (last reminder to the approvers) |
| `approval_steps` (more) | `delegated_from_id`, `delegated_at` (a step handed to a colleague) |
| `projects` | `budget_amount`, `budget_currency`, `closed_at` (the order is placed: the project stays approved, only a date says it is done) |
| `ai_runs` (more) | `proposal_state` (`pending`/`applied`/`dismissed`) for a regrouping the AI proposed |
| `approvals` index | One pending approval per project (partial unique index) |
| `ai_runs` | `kind` gained `conversation` (Sagasu answering in the Conversation), `offer_reading` (a pasted supplier reply read to prefill an offer) and `offer_analysis` (the offers of a group read side by side) |
| `projects` (more) | `archived_at` (put away: out of the lists, nothing lost) |
| `users` | `role` gained `auditor` and `viewer` (read-only, no prices; given with `bin/rails sagasu:role`, never chosen at sign-up); `locale` (the saved language, also for e-mails); `email_notifications` (the e-mail copy of the notifications, on by default) |
| `active_storage_*` | The PDF quote attached to an offer, and the documents of a project (local disk: see the deployment note in `AGENTS.md`) |
| `projects` (more) | `exchange_rates` (jsonb, `{ "USD" => "150" }`: typed in by the buyer, never guessed); `has_many_attached :documents` (PDF/PNG/JPEG, 10 at most, 10 MB each) |
| `approvals` (more) | The snapshot gained `documents` (`blob_id`, `filename`, `byte_size`, `content_type`): the documents that went out with the request |
| `approval_circuits` | `user_id`, `name` (unique per user, case-insensitive), `circuit`, `approver_ids` (in the order picked) |
| `supplier_questions` | `approval_id`, `supplier_id`, `body`, `answer`, `shared`, `answered_at`, `answered_by_id`; 10 questions per supplier at most |
| `notifications` (more) | `kind` gained `supplier_question`, `review_request` (the order is placed: rate the suppliers) and `review_reminder` (a week later, once) |
| `suppliers` (more) | `country` is now checked against `Country` (44 countries in 4 regions); `prefecture` is a free state/region outside Japan; `delivery_areas` hold prefectures or countries; `demo` (a made-up supplier of the demo set) |
| `reviews` | `criteria` (jsonb: `quality`, `delivery`, `communication`, `price`, each 1-5, all optional); `demo` (a made-up review: badge on screen, never read by the AI) |

## Behaviour added

- **Next-step bar** on the project page (`ProjectNextAction`) and a **To do** block on the home page
  (`TodoList`): what to do next, before any number.
- **Approval circuit**: one or several approvers, in parallel or in sequence; a return by anyone ends the
  approval; the buyer can withdraw while pending. `Approval#decide_step!` locks the approval.
- **Notifications**: the bell with a live count; submissions, decisions, withdrawals and conversation
  messages (one unread notification per person and project for messages). Opt-in e-mail copy.
- **Conversation** and **Sagasu-bot**: `@sagasu` in a message gets an answer from `Ai::ProjectAssistant`
  (AI with a plain-summary fallback), traced as an `AiRun` of kind `conversation`. The model only sees the
  project as the participants see it: no reviews, no offers or prices, no other project.
- **After approval**: RFQ invitations in the supplier's language (`RfqInvitationBuilder`), received offers
  with a PDF quote, award of the contract, comparison with the real offers and a map.
- **Following the suppliers' answers up**: where each supplier stands (not contacted, waiting, late, answered,
  declined), an answer date, reminders in the supplier's language, a To do row for late suppliers.
- **Reading a reply**: paste a supplier's e-mail and `Ai::OfferReader` proposes price, currency, lead time and
  conditions in the offer form (AI, or a plain reader offline); nothing is saved until the buyer saves.
- **Editing a comparison**: bring a supplier in (as a candidate) or take one out from the comparison page.
- **Quick search** (Ctrl/⌘ + K), account menu with language and theme, undo for removing a material.
- **Decision date and delegation**: the buyer asks for a decision by a date, reminds the approvers (once a
  day), and an approver can hand their step to a colleague.
- **Order and budget**: a budget on the project, the awarded contracts added up against it (no currency is
  converted), the order marked as placed. **Purchase order** PDF per awarded supplier and a **project
  dossier** PDF.
- **Regrouping is a proposal** once groups exist (apply or keep); **inactive suppliers** stay on record but
  are left out of suggestions and default searches; the AI prompts treat item descriptions as data; an
  **Open in Gmail** link next to the e-mail button; one pending approval per project, also in the database.
- **Supplier reply link**: each invitation carries a private link; the supplier sends price, lead time and a
  PDF quote (or declines) without an account, in their language. The buyer is notified, and the offer is
  marked as sent by the supplier.
- **Split award**: a contract is awarded per group, to several suppliers when they cover different groups;
  the total is compared with the budget and the groups without a supplier are called out; one purchase order
  per supplier.
- **Price per group**: an offer can price each group, and the buyer can award only some of them.
- **Link opened**: the buyer sees which suppliers opened their link without answering.
- **CSV of the answers** for Excel, and **telling the suppliers the outcome** (award notice with the purchase
  order attached, thanks to the others), each on the buyer's click.
- **Supplier import from a CSV** with a preview line by line.
- **Send from Sagasu**: the invitation or its reminder by e-mail, on the buyer's click (where SMTP is set up).
- **Before real users**: content security policy, SSL, allowed hosts, SMTP and S3 from the environment,
  sign-in rate limit (see "Before going live" in `AGENTS.md`).
- **Offers read side by side** (AI, or plain figures): what deserves a look, never a winner.
- **Purchasing overview** for the buyer, **calendar** file for the dates, **archive** for finished projects.
- **Read-only roles**: auditor (history, decisions, conversation) and viewer, both without prices and without
  actions, given by `bin/rails sagasu:role`.
- **Account preferences**: a saved language (screens and e-mails) and the e-mail copies on or off.
- **E-mail check**: `bin/rails sagasu:mail_test TO=you@example.com`; SMTP without a login; nothing is tried
  without `SMTP_ADDRESS`.
- **Recurring reminders** (production): supplier follow-ups after 3 days, the decision date two days and one
  day before, approvers late after 3 days, suppliers not rated a week after the order (once). They only notify;
  nothing is sent to a supplier.
- **Price history**: what was awarded before for similar materials, in each award's own currency.
- **Exchange rates**: the buyer types the rate of each currency against the budget; offers in another currency
  are then compared with it. Without a rate nothing is converted.
- **Saved approval circuits**: approvers and order kept under a name, reused in one click.
- **Supplier questions**: asked from the reply page, answered once by the buyer, shared with every supplier
  invited (without saying who asked) when the buyer wants the offers to stay comparable.
- **Project documents**: plans and specifications go out with the request; the supplier downloads the ones
  frozen in the snapshot from their reply page. A document that went out stays.
- **Spanish** is a fourth language, everywhere: screens, e-mails, invitations, PDFs, the AI's language.
- **Suppliers around the world** (`Country`): a country for each supplier, a free state or region outside Japan,
  delivery by prefecture or by country ("Nationwide" = the supplier's own country), a region filter, 36
  currencies (a code where no sign is known), the invitation in the supplier's language (Spanish in Spain and
  Latin America, French in France, Belgium and Morocco), a `country` column in the CSV import.
- **Demo set** (`DemoWorld`): 120 made-up suppliers, 30 per region, with 3 to 5 made-up reviews each, all marked
  "Demo". `bin/rails sagasu:demo_world` adds them (also part of `db:seed`), `bin/rails sagasu:demo_world_remove`
  takes them away (keeping any used on a project or really reviewed). The AI never reads a demo review.
- **Reviews by criterion** (quality, delivery, communication, price), averaged on the supplier page over verified
  reviews; **"Rate your suppliers"** in the order panel once the order is placed, with a notification and one
  reminder a week later.
- **Fixes**: the supplier map card no longer waits for a reveal animation (it stayed invisible without one); the
  PDFs print a circuit with a step still to decide.
