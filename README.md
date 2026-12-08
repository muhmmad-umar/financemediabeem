# Media Beem — Agency Manager (3 portals)

| Portal | URL | Who |
|---|---|---|
| Admin | `/admin` | the owner — everything (finance, clients, tasks, employees, personal finance) |
| Employee | `/employee` | my tasks, team channels they're added to, DMs, own salary history |
| Client | `/client` | own invoices & payment status, own project tasks (view + comment), own `#general-<client>` channel |

Everyone signs in at `/login` (email + password); the role in the JWT sends them to their portal.
Accounts are never self-service: the admin creates employee / client logins from the **Create Portal Access** button on each employee / client profile.

```
public/            frontend (Cloudflare Pages)   login, admin, employee, client + config.js
worker/src/        API (Cloudflare Worker)       auth, admin sync, employee, client, messaging
worker/migrations/ D1 schema
worker/seed-admin.mjs   creates the first admin
worker/wrangler.toml   Worker + D1 config (Workers only; kept out of the repo root so Pages ignores it)
finance-app.html   the old single-file localStorage app (kept for reference)
```

## First-time deploy

```bash
npm install
npx wrangler login

# 1. database
npm run db:create                    # copy the printed database_id into worker/wrangler.toml
npm run db:migrate                   # applies worker/migrations to the remote D1

# 2. secrets + API
npx wrangler secret put JWT_SECRET -c worker/wrangler.toml   # paste a long random string:  openssl rand -base64 48
npm run deploy:api                   # prints https://mediabeem-api.<you>.workers.dev

# 3. first admin
ADMIN_EMAIL=you@example.com ADMIN_PASSWORD='a-long-password' npm run db:seed

# 4. frontend
#    edit public/config.js → set the production API_BASE to the Worker URL from step 2
#    edit worker/wrangler.toml → ALLOWED_ORIGINS must contain your Pages origin (https://mediabeem-pages.pages.dev)
npm run deploy:api && npm run deploy:pages
```

In the Cloudflare Pages dashboard, set the project's **build output directory to `public`** (no build command) if you deploy via Git instead of `npm run deploy:pages`.

### Automatic redeploys
`.github/workflows/deploy.yml` migrates D1, deploys the Worker and the Pages site on every push to `main`.
Add the repo secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.

## Moving your old browser data
Open `/admin` in the **same browser** that has the old app's data. On first login you'll be offered a one-time import into D1; after it succeeds the local copy is cleared. (Files attached to chats / resource folders were stored per-device in IndexedDB and can't be moved — chat file sharing is turned off for DMs/channels until file storage such as R2 is added.)

## Local development
```bash
npm install
cp worker/.dev.vars.example worker/.dev.vars     # JWT_SECRET for local dev
npm run db:migrate:local
ADMIN_EMAIL=admin@mediabeem.test ADMIN_PASSWORD='TestPassw0rd!x' npm run db:seed:local
npm run dev                               # API on :8787
npm run dev:web                           # frontend on :8080 (clean URLs: /admin, /employee, /client)
```

## Security notes
* Passwords: PBKDF2-SHA256 (100k iterations). JWT HS256, 7-day expiry; every request re-checks the account is still active, so **Deactivate** takes effect immediately.
* Login is rate-limited (8 failures / 15 min per email). CORS only allows the origins in `ALLOWED_ORIGINS`.
* Employee and client endpoints only query the caller's own rows (tasks assigned to them, their own salary rows, invoices of their client); clients only see task comments flagged *Visible to client*.
* The token lives in `localStorage` (as specified) — it is exposed to any XSS, so keep third-party scripts to a minimum.

## Attendance & time tracking
* **Employees** check in / out from *Attendance* in their portal (extra check-ins during the day = breaks), write a daily note and tick the tasks they worked on.
* **Admin** → *Attendance*: daily report, per-employee calendar + monthly summary (CSV export), and *Work hours* settings (start/end time, working days, alert delay, half-day hours, timezone, "count attendance from" date). The dashboard shows today's report card and red alerts (nobody checked in an hour after start, or still clocked in after the end time).
* Only employees with an active portal account are tracked. Days before the "count attendance from" date are never marked absent.
* Needs migration `0002_attendance.sql` (`npm run db:migrate`) and a Worker deploy.

## Employee workspace
* The employee top bar always shows a **Check In / Check Out** button (status, "since" time, today's hours, active task). Checking out asks for an optional note and the tasks worked on.
* **Tasks** is a full ClickUp-style workspace: Spaces sidebar, *My Tasks* / *All Tasks* tabs, List / Board (drag to change status) / Calendar views and a slide-in task panel. Employees can create and delete tasks, reassign, change status, comment, tick subtasks and log time on any task, and link a task to today's attendance ("Work on this task"). They cannot create/delete Spaces or Lists, and the workspace API never returns finance, client money or salaries.
* Needs migration `0003_workspace.sql` (`npm run db:migrate`) and a Worker deploy.

## Real-time chat (Durable Objects)
* Every channel, DM pair and task is a `ChatRoom` Durable Object (`worker/src/chat.js`): `channel:{id}`, `dm:{userA}:{userB}`, `task:{id}`. WebSocket routes: `GET /api/ws/channel/:id`, `/api/ws/dm/:user_id`, `/api/ws/task/:id?token=<JWT>` — the Worker verifies the JWT, the origin and the caller's access before upgrading.
* Messages are saved to D1 and broadcast instantly; presence, typing, edit (15 min), delete, 4 emoji reactions, DM ✓ / ✓✓, unread badges and 50-message paging are built in. If the socket drops the UI reconnects (1 → 8 s backoff) and polls every 5 s meanwhile.
* Needs migration `0004_realtime.sql` and the `[[durable_objects]]` / `[[migrations]]` blocks in `worker/wrangler.toml` (SQLite-backed class, works on Free and Paid). Deploy with `npm run db:migrate && npm run deploy:api`.

## Light / dark theme
* Every portal has a 🌙 / ☀️ button (top bar, far right; in the admin Tasks view, where the top bar is hidden, use the one next to *Log out*). The choice is saved per portal in `localStorage` (`mb_theme_admin`, `mb_theme_employee`, `mb_theme_client`) and applied before first paint. Defaults: admin + employee dark, client light. The login page is always dark.
* Tokens live in `public/theme.css` (dark: `#0d0d0d / #1a1a1a / #1e1e1e / #fff`, light: `#f8f9fa / #fff / #fff / #111827`). The admin app's hard-coded colours are mapped to the light palette by `scripts/gen-light-theme.py`, which writes `public/admin-light.css` — **re-run it after editing the admin CSS**.
* Chart.js axis/grid colours follow the theme and charts are rebuilt on switch.

## Allah's Share — overpayment credit
* A **Voluntary** payment first settles the remaining obligation (all-time); anything above that becomes **credit** (`credit_added`). The form previews "₨X applied to obligation, ₨Y added to credit balance".
* When later income raises the obligation, credit is used automatically (first, before anything shows as owed) and each use appears in the history as a golden **Credit Applied** row (`credit_applied`) with the income period it covered. Remaining = Owed − Paid − Credit applied; the credit rows hide when there is no credit.
* Stored in D1: `allah_share_payments` gains `kind`, `obligated_part`, `credit_added`, `credit_applied`; the running balance is `app_settings.allah_share_credit`. Needs migration `0005_allah_credit.sql` and a Worker deploy (`npm run db:migrate && npm run deploy:api`). Old voluntary payments keep their original meaning (pure extra giving).

### Credit balance — where it comes from and how to check it
* Credit = (a) the excess of a voluntary payment over the remaining obligation, plus (b) any obligated payments above what is owed, plus (c) a manual adjustment: if `app_settings.allah_share_credit` is edited directly in D1 the app notices that it no longer matches what it last wrote (`allah_share_credit_last`) and adds the difference as a manual credit.
* Dashboard and Allah's Share page show the credit row whenever the balance is above ₨0 (and the "You're ahead!" banner when it covers the whole obligation). `npm run test:allah` verifies this end to end, including the ₨5,000 database test.
* Needs migrations `0005` + `0006` and a Worker deploy so the extra settings keys sync.

## Employee onboarding

A new hire fills in their own details, bank information and signs the employment agreement on a public page — no login needed. The admin reviews, then approves to create the profile and portal account.

**Flow**

1. **Admin → Employees → profile → "Generate Onboarding Link".** Designation, Salary and Start Date must be filled in first. The link is `employee.mediabeem.com/employee-onboarding?token=…` (older `/onboarding?token=…` links redirect there), valid for **7 days**. The profile shows its status (Pending / Completed / Expired), a *Copy link* button and *Regenerate* (the old link stops working immediately).
2. **Employee** opens the link: 5 steps (Personal → Emergency → Bank → Agreement → Review). Each step validates before continuing (CNIC `12345-1234567-1`, required fields, etc.). The agreement must be scrolled to the end before the signature pad unlocks; the signature (mouse or touch) and the "I agree" tick are required to submit. A link can be submitted only once.
3. **Admin → Team → Onboarding Requests** lists submissions (Pending / Approved / Rejected). *Review* shows every field (editable), the photo, the signature and the agreement exactly as signed.
   - **Approve** updates the employee profile with the submitted details (it appears in Employees immediately), creates the employee-portal login with the submitted email and shows a **temporary password once**, and the joining-month pro-rata is calculated from the start date (same helper as the Salary tab).
   - **Reject** marks it rejected with an optional reason.
4. **Admin → System → Settings → Employment Agreement Template.** Rich-text editor with placeholders `{{employee_name}}`, `{{designation}}`, `{{salary}}`, `{{start_date}}`, `{{probation_period}}`, a probation length (default 3 months) and a Preview. Edits apply to **future links only**: each link snapshots the template when generated, and each submission stores the rendered text the employee signed (`agreement_version` = template version).

**Data** (`worker/migrations/0007_onboarding.sql`): `onboarding_tokens`, `onboarding_submissions`, `agreement_template`. Apply with `npm run db:migrate`, then redeploy the Worker (`npm run deploy:api`) and the Pages site.

**Security notes**: tokens are 256-bit random values; the two public endpoints (`GET /api/onboarding/:token`, `POST /api/onboarding/:token/submit`) are unauthenticated (alongside the client onboarding form below), are origin-restricted by `ALLOWED_ORIGINS` and rate-limited per IP on bad tokens; all input is re-validated server-side, the agreement HTML is sanitised on save and placeholder values are escaped. The page sends no referrer and is `noindex`.

## Client onboarding form

A public, Typeform-style form new clients fill in before kickoff: **`https://client.mediabeem.com/onboarding`** (no login, `noindex`).

* **Page:** `public/onboarding.html`. Welcome screen, 12 questions (one per screen, progress `3 / 12`, OK / Back, Enter for next, Shift+Enter for a new line in long answers), then a thank-you screen. Answers are kept in the browser as a draft until submitted.
* **API:** `POST /api/client-onboarding` (public). Re-validates required fields server-side (brand, name, phone; Instagram or website; revenue; 3-month goal; founder on camera Yes/No/Maybe), drops submissions that fill the hidden honeypot field, and rate-limits to 5 per IP per hour and 200 per day overall.
* **Admin:** *Work → 🚀 Client Onboarding* lists submissions newest first, with a red badge for **New** ones. Opening one shows all 12 answers and marks it **Reviewed**; status can be set to New / Reviewed / Onboarded. **Convert to client** creates a client (status *Onboarding*) with the brand, contact, phone and Instagram/website, saves the answers as a client note and marks the submission **Onboarded**. *Copy form link* is in the top bar.
* **Data** (`worker/migrations/0016_client_onboarding.sql`): table `client_onboarding`, one column per answer plus `submitted_at`, `status` (default `new`) and `client_id`. Admin routes: `GET /api/admin/client-onboarding`, `GET|PATCH /api/admin/client-onboarding/:id`.

## Backup hosting on the Worker

The Worker also serves everything in `public/` (`[assets]` in `worker/wrangler.toml`), so the whole app works at **https://mediabeem-api.muhammadumarr4.workers.dev** even when the Pages site is down: `/onboarding` (client form), `/login`, `/admin`, `/employee`, `/client`. On a `*.workers.dev` host `config.js` points the API and all portals at that same address. `npm run deploy:api` deploys both the API and these files.

## Mobile

All three portals (admin, employee, client), the login page and the onboarding form are phone-ready. Breakpoints: mobile < 768px, tablet 768–1024px, desktop > 1024px (below ~900px the sidebar becomes a slide-over drawer).

- **Shared layer:** `public/mobile.css` + `public/mobile.js` (loaded by each portal). Everything phone-specific sits inside a `max-width:767px` media query, so desktop is untouched. `viewport-fit=cover` and `interactive-widget=resizes-content` are set on every page so the keyboard doesn't push content off-screen; the chat uses `visualViewport` so the input stays above the keyboard.
- **Navigation:** hamburger → drawer with ✕ and a dimmed overlay; bottom tab bar — admin *Home · Tasks · Finance · Team · More* (Finance/Team open quick sheets), employee *Home · Tasks · Chat · Profile*, client *Dashboard · Invoices · Projects · Messages*. Swipe right from the left edge goes back (closes a modal / task panel / chat, or opens the drawer).
- **Tables → cards** (`.tablewrap`): each row becomes a card showing the key columns; tap the card (or ▾) for the rest. **Modals** are full-screen with a ✕ at the top right.
- **Tasks:** board shows one column at a time (swipe or tap the column tabs, each with its count); list shows Name + Status + Due; calendar is a week view with ‹ › week navigation; task detail is a full-screen slide-up.
- **Chat:** conversation list → full-screen chat with a back arrow (employee also has a Channels / Direct Messages switch).
- **Client portal** gained a Dashboard (totals, coming up, recent invoices); invoice cards open a full-screen detail sheet.
- 44px minimum tap targets and 16px inputs (no iOS zoom on focus) on phones.

## Ads Manager (unified Campaign Builder + Ad Library)

📢 **Ads Manager** (sidebar → Work; admin + employee only, clients get 403) is one flow — brief in, campaign + 3 ad copies out, launch to Meta. Tabs: **🚀 Campaign Builder · 📁 Saved Campaigns · ✍️ Ad Library**. (The separate Ad Copy Studio tab is gone; copies you starred there were moved into the Ad Library by migration `0011`.)

1. **Brief** — **CBO / ABO** budget optimization (default CBO: one campaign budget; ABO: no campaign budget, each ad set has its own), product link (auto-read by the Worker), short description, goal (Conversions / Traffic / Engagement / Leads / Awareness), language (English / Urdu / Hinglish), style (Market / Premium), **ad sets** (add as many as you like; each has a name, location — 🇵🇰 Pakistan or 🏙️ the 8 major cities — and Broad or Interest targeting with exactly **one** AI-suggested, editable interest), **placements** (Advantage+ by default, or manual checkboxes), the **Advantage+ creative enhancements** checkbox (always starts unticked) and an optional client.
**✨ Generate Brief Ideas** (button under the description; needs the product link): a small, separate Claude call (`POST /api/ai/campaign/brief-ideas`) reads the page and returns 3 problem-centric briefs — Primary Pain, Hidden Pain, Identity — as cards. Click one to select it (purple) and it fills the description; keep editing it, or ignore the cards and write your own.
2. **Build** — *one* Claude call (`POST /api/ai/campaign/generate`, prompt = `UNIFIED_PROMPT` in `worker/src/ai.js`) returns the campaign settings, 3 ad copy variations (Social Proof · Emotional · Urgency) and 3 insights. What you chose in the brief (goal, budget, language) always wins over the model's output.
3. **Review** — settings summary (ad-set breakdown such as `Ad Set 2: Interest (Lip care) | 🏙️ Major Cities | ₨300/day (ABO)`, total daily budget and N-day spend, placements, creative on/off) (✏️ edit any field; collapsible on phones) and the three variations. Click one to select it (purple); each has 📋 Copy and ✏️ Edit. **Launch is disabled until a variation is selected.** 🔄 Regenerate rewrites everything with fresh angles; 💾 Save Draft stores it.
4. **Launch in Meta** — opens https://adsmanager.facebook.com/, copies the complete brief (budget type, every ad set, placements, Advantage+ creative OFF — spelled out so Claude turns it off — and the selected copy, with "stop at Review, never Publish" instructions) to the clipboard and saves the campaign as *Launched*. A web page can't drive your browser, so paste the brief into Claude (Claude in Chrome on the Ads Manager tab) to auto-fill it; you press Publish yourself.

- **Saved Campaigns:** date, client, name, budget, status; filter by client / status / date; Open, Edit, Duplicate, Delete. Campaigns linked to a client also show on the client's profile in Clients.
- **Ad Library:** every variation from saved campaigns (✅ marks the one used) plus copies saved in the old studio. Filter by client / language / style / angle / date, keyword search, one-click copy, delete.
- **Preference learning:** selecting a variation saves its headline, primary text and description as approved (one selection = one pick). After 5+ picks the Worker extracts patterns (length, emoji, Urdu script, price, emotion vs feature, bullets) and appends them, with recent examples, to the prompt.
- **Data:** `campaigns` (+ `selected_copy_index`, `ad_copies_json`, `product_url`, `brief`, `ad_style`, `generation_id`), `ad_library`, `ad_generations`, `ad_preferences`, `ai_settings` (`0009`–`0012`; `0012_campaign_adsets.sql` adds `budget_type`, `ad_sets_json`, `placements_type`, `advantage_creative`).
- **Setup:** `npm install` · `npm run db:migrate` · `npm run deploy:api`, then paste the Claude API key in **Admin → Settings → AI Settings** (or `npx wrangler secret put CLAUDE_API_KEY`) and use *Test connection*. The model defaults to `claude-opus-5-5`; `claude-sonnet-5-5` / `claude-haiku-5-5` are cheaper.
- **Instagram Reel transcription (Apify):** paste the Apify API token in **Admin → Settings → Apify Settings** (stored in `ai_settings` as `apify_api_token`) **or** run `npx wrangler secret put APIFY_API_TOKEN -c worker/wrangler.toml` (the secret wins). In Campaign Builder each ad has an optional *Instagram Reel URL*; on **Build** the app calls `POST /api/ai/transcribe-reel` per reel (Actor `apify/instagram-reel-scraper`, polled every 3 s, 60 s timeout, 20 per user per hour) and Claude writes that ad from the transcript. A reel that fails falls back to the brief with a warning. Run `npm run db:migrate` for migration `0015`.
- **API:** `POST /api/ai/campaign/generate` (alias `/api/ai/generate-campaign`) · `POST /api/ai/campaign/select` · `POST /api/ai/campaign/save` · `GET /api/ai/campaigns/list` · `GET /api/ai/campaign/:id?full=1` · `POST /api/ai/campaign/:id/launch|duplicate` · `DELETE /api/ai/campaign/:id` · `GET /api/ai/library` · `DELETE /api/ai/library/:id` · `POST /api/ai/fetch-url` · `GET /api/ai/config` · `PUT /api/ai/settings` · `POST /api/ai/test`. The earlier endpoints (`generate-copy`, `campaign/build`, …) remain for compatibility.
- **Safety:** product links must be public `http(s)` pages (private/localhost addresses, credentials, odd ports refused; redirects re-checked; ~1.5 MB / 9 s cap). Fetched page text is passed to Claude as reference data only. 60 builds per user per hour.
- **Testing without a key:** point `CLAUDE_API_BASE` (e.g. in `worker/.dev.vars`) at a mock server.

