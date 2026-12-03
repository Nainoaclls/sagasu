# Routes follow docs/Sagasu_Routes.pdf (# = user story number).
# Additions: item_groups#create, so a buyer can add a group by hand when the AI grouping misses one (story 6),
# and item_groups#edit, which renders the rename form inside a Turbo Frame (edit in place).
Rails.application.routes.draw do
  devise_for :users
  root to: "pages#home" # 1, 2

  # UI language switch (navbar); the choice is kept in a cookie
  get "locale/:locale" => "locales#update", as: :locale, constraints: { locale: /en|fr|ja|es/ }

  get "up" => "rails/health#show", as: :rails_health_check

  # The buyer's purchasing overview (spend against budgets, by supplier and category, how long each step takes)
  get "purchasing" => "purchasing#show", as: :purchasing

  # Quick search (Ctrl/⌘ + K): the list of pages and projects, loaded lazily into the dialog
  get "palette" => "palettes#show", as: :palette

  # PWA: installable app + offline fallback (see app/views/pwa)
  get "manifest.json" => "rails/pwa#manifest", as: :pwa_manifest, defaults: { format: :json }
  get "service-worker.js" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: { format: :js }

  resources :projects do # 3 (edit, destroy and duplicate: manage a project's details)
    member do
      post :duplicate
      patch :place_order  # the order is placed with the awarded supplier: the project is done
      patch :reopen_order
      get :order_export   # the placed order as a CSV for the ERP
      patch :archive     # put a finished project away (out of the lists, nothing lost)
      patch :unarchive
    end
    resources :documents, only: %i[create show destroy], controller: "project_documents" # plans, specifications
    resources :items, only: [:create] do                         # 4
      collection { post :restore }                               # undo of a removed material
    end
    resources :item_groups, only: [:create] do                   # 6 (manual group)
      collection do
        post :generate                                           # 5 (AI)
        post :suggest_suppliers                                  # 7 (AI), every group at once
        post :apply_proposal                                     # the buyer accepts a regrouping the AI proposed
        post :dismiss_proposal
      end
    end
    resources :approvals, only: [:create]                        # 12
    resource :activity, only: [:show], controller: "project_activities" do # traceability (AI runs, decisions)
      patch :read, on: :member # the page marks live messages as read while it is on screen
    end
  end

  resources :items, only: %i[edit update destroy] do # 4, 6 (edit in place: edit swaps the row, row swaps it back)
    member { get :row }
  end

  resources :item_groups, only: %i[edit update] do               # 6 (edit in place, Turbo Frame)
    resource :comparison, only: [:show], controller: "supplier_comparisons" # 7, 8 (compare candidates side by side)
    resource :offer_analysis, only: [:create]                    # the offers read side by side (AI, or plain figures)
    resources :group_suppliers, only: [:create] do               # 9
      collection { post :suggest }                               # 7 (AI)
    end
  end

  resources :group_suppliers, only: %i[update destroy]           # 8 (destroy: leave the comparison)

  # Import suppliers from a CSV: upload, preview line by line, confirm (before suppliers/:id, which it would shadow)
  resource :supplier_import, path: "suppliers/import", only: %i[new create] do
    get :template
    post :confirm
  end

  resources :suppliers, only: %i[index show new create edit update] do # 9, 10 (+ buyers keep the records)
    resources :reviews, only: [:create] # 11
    resources :homologations, only: %i[create destroy] # certificates with their dates
  end

  resources :notifications, only: %i[index show] do # the bell: submissions, decisions, withdrawals
    collection { patch :mark_all_read }
  end

  resources :reviews, only: [:update] # approvers verify or dispute an observation (status)

  # The project thread: the buyer and the approvers discuss a project, live over Turbo Stream.
  resources :projects, only: [] do
    resources :project_messages, only: [:create]
  end

  resources :approval_circuits, only: [:destroy] # forget a saved circuit

  resources :approvals, only: %i[index update] do # 13, 14
    member do
      get :document   # the frozen snapshot as a downloadable approval form (PDF)
      get :calendar   # the decision date and the supplier answer date as a calendar file (.ics)
      patch :withdraw # the buyer takes a pending submission back
      post :remind    # the buyer nudges the approvers whose decision is awaited (at most once a day)
      patch :delegate # the approver whose turn it is hands the decision to a colleague
    end
  end
  resource :absence, only: %i[update destroy] # an approver away names a stand-in for their decisions

  # RFQ invitations after approval: the buyer contacts each selected supplier from the frozen
  # snapshot (mailto / copy / link to the approval PDF, or "Send from Sagasu" where SMTP is set up) and marks it sent.
  resources :approvals, only: [] do
    resources :rfq_invitations, only: %i[index show] do
      collection { patch :due } # the date suppliers are asked to answer by
      member do
        patch :mark_sent
        post :deliver  # the buyer sends the invitation (or a reminder) from Sagasu, with the reply link
        patch :decline # the supplier said no; reopen takes it back
        patch :reopen
        patch :remind  # a reminder went out
      end
    end
    # Received offers: the buyer records each supplier's answer, then awards the contract.
    resources :offers, only: %i[create update] do
      collection do
        post :read     # a pasted reply is read to prefill the form (nothing saved)
        post :announce # tell the suppliers how it ended: award notice + purchase order, thank-you to the others
        get :export    # every supplier's answer as a CSV (opens in Excel), owner only
      end
      member do
        patch :award
        patch :unaward # the buyer takes an award back (the groups are open again)
        patch :delivered # when the awarded supplier delivered (its on-time record)
        get :document # the attached quote, behind the policy (no public link)
      end
    end
  end

  # The supplier's private reply page, opened from the link in the invitation: no account, the unguessable
  # token is the key. Not in docs/Sagasu_Routes.pdf (added with the supplier reply link).
  scope "reply/:token", constraints: { token: /[A-Za-z0-9]{20,}/ } do
    get "/", to: "supplier_replies#show", as: :supplier_reply
    patch "/", to: "supplier_replies#update"
    patch "decline", to: "supplier_replies#decline", as: :decline_supplier_reply
    get "documents/:blob_id", to: "supplier_replies#document", as: :supplier_reply_document, constraints: { blob_id: /\d+/ }
    post "questions", to: "supplier_replies#ask", as: :supplier_reply_questions
  end

  # The buyer answers what a supplier asked from their reply page
  resources :approvals, only: [] do
    resources :supplier_questions, only: [:update]
  end

  # Purchase order of the awarded offer (PDF), owner only (OfferPolicy#purchase_order?)
  resources :approvals, only: [] do
    member { get :purchase_order }
  end

  # The full project dossier (PDF), same audience as the Conversation (ProjectPolicy#activity?)
  resources :projects, only: [] do
    member { get :dossier }
  end
end
