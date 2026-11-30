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
| `GET /approvals/:id/rfq_invitations`, `…/:id`, `PATCH …/:id/mark_sent` | `rfq_invitations` | Contact each supplier of an approved bidder list (text in the supplier's language) |
| `POST/PATCH /approvals/:id/offers`, `PATCH …/:id/award`, `GET …/:id/document` | `offers` | Record a supplier's offer (price, lead time, PDF quote), award the contract, open the quote |
| `GET/POST/PATCH /suppliers/new`, `create`, `edit`, `update` | `suppliers` | Buyers keep the supplier records |
| `PATCH /reviews/:id` | `reviews#update` | An approver verifies or disputes an observation |

## Tables and columns added

| Table | Columns / notes |
|---|---|
| `approval_steps` | `approval_id`, `approver_id`, `position`, `status` (`waiting`/`pending`/`approved`/`returned`/`skipped`), `comment`, `decided_at`. One per approver of a submission; unique per approval and approver |
| `approvals` | `circuit` (`parallel`/`sequential`); `status` gained `withdrawn`. `approver_id` stays as the first approver of the circuit |
| `notifications` | `user_id`, `project_id`, `actor_id` (nullable), `kind` (`submitted`/`approved`/`returned`/`withdrawn`/`message`), `read_at` |
| `project_messages` | `project_id`, `user_id` (null for Sagasu's answers), `body`, `bot`, `ai_run_id` |
| `rfq_invitations` | `approval_id`, `supplier_id`, `user_id`, `sent_at`. Only the "sent" flag is stored; the text is rebuilt from the frozen snapshot |
| `offers` | `approval_id`, `supplier_id`, `price`, `currency`, `lead_time_days`, `comment`, `awarded`, `awarded_at`. Unique per approval and supplier; at most one awarded per approval (partial index) |
| `suppliers` | `contact_name`, `email`, `phone` |
| `ai_runs` | `kind` gained `conversation` (Sagasu answering in the Conversation) |
| `active_storage_*` | The PDF quote attached to an offer (local disk: see the deployment note in `AGENTS.md`) |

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
- **Quick search** (Ctrl/⌘ + K), account menu with language and theme, undo for removing a material.
