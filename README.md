# GECW Bus Times — Project Documentation

This guide explains every piece of the **GECW Bus Times** app: what is hosted where, how the database and admin permissions work, what each file in this folder does, and how to manage or update the site.

---

## 1. The Big Picture

The app has **three parts** working together:

```
  Students (Phone / Browser)                 Admin (Phone / Laptop)
  https://gecwtimes.netlify.app              Separate private admin site
               │                                           │
               │ reads approved buses/times                │ logs in, approves, edits,
               │ submits pending buses/times/reports       │ applies reports, backups
               ▼                                           ▼
        ┌─────────────────────────────────────────────────────────┐
        │               Supabase (PostgreSQL + Auth)              │
        │   Project: gecw-bus-times (pvdmcxpxntxzowgrplge)        │
        │   - Enforces security via Row Level Security (RLS)      │
        │   - Public can only read approved data & submit pending │
        │   - Only your account in public.admins can edit/approve │
        └─────────────────────────────────────────────────────────┘
```

- **Two separate Netlify websites** are used on purpose:
  - The **public site** (`gecwtimes.netlify.app`) does **not** contain the admin HTML file or link to it.
  - The **admin site** is hosted at a separate private URL you can open from your phone or laptop.
- **Security lives in Supabase, not in hiding the URL:** Even if someone finds the admin URL, they cannot approve, edit, or delete anything unless they sign in with an account listed in `public.admins`.

---

## 2. Live URLs & Service Accounts

| Resource | Details |
| :--- | :--- |
| **Public timetable** | [https://gecwtimes.netlify.app](https://gecwtimes.netlify.app) |
| **Admin dashboard** | Hosted separately (private URL) |
| **QR code** | [gecwtimes-qr.png](./gecwtimes-qr.png) (scans to `https://gecwtimes.netlify.app`) |
| **Contact email (on site)** | `grootwithwifi@gmail.com` |
| **Supabase project** | PostgreSQL + Auth (free plan) |
| **Supabase URL** | `https://pvdmcxpxntxzowgrplge.supabase.co` |
| **Supabase Dashboard** | [Supabase Dashboard](https://supabase.com/dashboard) |
| **Admin Auth** | Email/password account listed in `public.admins` |
| **Hosting** | Two separate static Netlify sites (public + private admin) |

> **Important:** Double-check in Supabase **Authentication -> Providers** that **"Allow new users to sign up"** is **OFF** so random visitors cannot register accounts.

---

## 3. Files in This Folder

| File | Purpose | Deployed to |
| :--- | :--- | :--- |
| `bus-times-V1.3.html` | The entire public timetable web app (HTML + CSS + JS in one file). | `gecwtimes` (as `index.html`) |
| `bus-times-V1.3-admin.html` | The entire admin web app (login, approvals, reports, add/edit/remove, backup/restore). | Separate private admin site (as `index.html`) |
| `bus-times-V1.3-setup.sql` | Complete SQL schema, RLS policies, and RPC functions currently running in Supabase. | Supabase DB |
| `manifest.webmanifest` | PWA app metadata ("Add to Home Screen" name, theme color, icons). | `gecwtimes` |
| `sw.js` | Service Worker that caches the app shell and latest API responses for offline use. | `gecwtimes` |
| `icon-192.png` / `icon-512.png` | Home-screen and browser app icons. | `gecwtimes` |
| `_headers` | Netlify headers for `/manifest.webmanifest` (`application/manifest+json`), `/sitemap.xml` (`application/xml`), and `/sw.js` (`no-cache`). | `gecwtimes` |
| `robots.txt` / `sitemap.xml` | Search-engine crawling rules and XML sitemap (`https://gecwtimes.netlify.app/sitemap.xml`). | `gecwtimes` |
| `gecwtimes-qr.png` | Printable 512×512 QR code pointing to `https://gecwtimes.netlify.app`. | Local print/share |
| `bus-times-V1.3-instructions.txt` | Original V1.3 setup checklist (kept as reference). | Local only |
| `.gitignore` | Prevents the local `.netlify/` CLI folder from being committed to Git. | Local only |
| `.netlify/` | Local cache created by `netlify-cli` (ignored by Git). | Local only |

---

## 4. How the Public Site Works (`bus-times-V1.3.html`)

### Timetable View (`#/`)
- **Road filter:** Buttons at the top (`All roads`, `Kannur road`, `Manathavady road`) filter buses instantly.
- **Search box (`#q`):** Typing filters live across bus name, destination/route, and road (ignoring spaces/punctuation via `norm()`).
- **Traffic note:** Displays `"Times may vary depending on the traffic conditions."` above the list.
- **"Now" line & countdown:**
  - Past buses are dimmed (`.past`).
  - A red `Now, H:MM AM/PM` bar marks the current time of day.
  - The next upcoming bus is highlighted in green (`.next`) with a live countdown badge (`Now`, `in X min`, or `in Xh Ym`), updating every 15 seconds.
- **Report prompt:** Bottom card `"Notice any difference in time or want to add new buses? / Report here"` links directly to `#/add/time`.
- **Theme toggle (`☀ Light` / `☾ Dark`):** Top-right button switches between light and dark mode and saves your choice in `localStorage` (otherwise follows your device's system theme).
- **Contact footer:** Links `grootwithwifi@gmail.com` via `mailto:`.
- **Offline / PWA support:**
  - Every successful data load is saved to `localStorage` (`gecw_cache_v1`) and cached by `sw.js`.
  - If a student opens the page with no internet connection, it displays the last saved timetable with an `"Offline — showing saved timetable (...)"` banner and keeps the clock/countdown working locally.

### Add & Report View (`#/add`)
The **Add** tab defaults to **Suggest a bus** first, with **Add a time** second:

1. **Suggest a bus (`#/add`):**
   - **Bus type toggle:** `KSRTC` or `Private`.
     - **KSRTC:** Choose `ORDINARY`, `FAST PASSENGER`, `SUPER FAST`, `SUPERFAST PREMIUM`, or `OTHERS` (which opens an optional custom text field). Saved as `KSRTC <CATEGORY>` (e.g., `KSRTC FAST PASSENGER`).
     - **Private:** Enter the private bus name directly; saved as just that name.
   - **Same bus / route / road at a different time:** If a bus with the exact same name, route, and road already exists, `submit_bus` attaches the new time(s) to that existing bus as `pending` instead of throwing a duplicate error.
2. **Add a time (`#/add/time`):**
   Has two sub-modes:
   - **Add missing time:** Pick an approved bus from the dropdown and submit one or more new passing times (`submit_times`).
   - **Report wrong / stopped (`#/add/report`):** Pick a specific listed bus & time and report either **Time changed** (with the corrected time) or **No longer runs**, plus an optional 120-character note (`submit_report`).

---

## 5. How the Admin Site Works (`bus-times-V1.3-admin.html`)

After logging in with your admin email and password:

- **Suggested buses / Suggested times:** Submissions from visitors arrive as `pending` (invisible to the public). Tap **Approve** to publish or **Reject** to delete.
- **Time reports:** Wrong/stopped-time reports from visitors appear here.
  - **Apply:** Updates the listed time (for *Time changed*) or removes it (for *No longer runs*), then clears the report.
  - **Dismiss:** Deletes the report without changing the timetable.
- **Add a bus / Add times to a bus:** Admin additions publish immediately (`status = 'approved'`). Using **Add a bus** for an already-existing `(name, route, road)` automatically appends the new time(s) to that bus.
- **Live buses:**
  - Tap **Edit** on any bus to change its name, route, road, or add/edit/remove its times inline, then tap **Save**.
  - Tap any time chip (`12:18 PM ×`) to remove a single time, or **Remove** to delete the whole bus and its times.
- **Backup & Restore:**
  - **Download backup** saves a `bus-times-backup-YYYY-MM-DD.json` snapshot of all buses and times.
  - **Restore** replaces **all** buses and times in the database with the uploaded backup JSON (download a fresh backup before restoring if needed).

---

## 6. How the Database & Security Work (`bus-times-V1.3-setup.sql`)

### Tables
- `public.buses`: `id`, `name` (1–40 chars), `route` (1–60 chars), `dir` (`Kannur road` or `Manathavady road`), `status` (`pending` or `approved`). Unique index `buses_unique` on `(lower(name), lower(route), dir)`.
- `public.times`: `id`, `bus_id` (deletes cascade if bus is deleted), `time` (`HH:MM` 24-hour format), `status` (`pending` or `approved`). Unique on `(bus_id, time)`.
- `public.reports`: `id`, `bus_id`, `time_id` (deletes cascade if time/bus is deleted), `old_time`, `kind` (`changed` or `stopped`), `new_time`, `note`.
- `public.submissions`: stores IP + timestamp for hourly rate limiting (automatically prunes entries older than 1 day).
- `public.admins`: stores `user_id` values from `auth.users` that are allowed admin access.

### Security & Spam Protection
- **Row Level Security (RLS)** is enabled on all 5 tables:
  - Public visitors (`anon`) can only `SELECT` rows where `status = 'approved'` on `buses` and `times`, and cannot read or write `admins`, `submissions`, or `reports` directly.
  - Only authenticated users passing `public.is_admin()` (i.e., present in `public.admins`) can insert, update, or delete live rows or view/manage `reports`.
- **Rate limiting (`rate_limit`):**
  - Public RPC functions (`submit_bus`, `submit_times`, `submit_report`) run as `SECURITY DEFINER`, force public submissions into the pending/reports queue, and limit each IP/network to **20 submissions per hour** and **300 total pending items** (pending buses + pending times + reports).
- **Publishable API key:** Both HTML files use Supabase's public `sb_publishable_...` key, which is safe to ship in browser code because RLS protects all writes. (Never put a `service_role` or `sb_secret_` key in HTML files.)

---

## 7. Common Tasks & Troubleshooting

### How to redeploy after editing HTML files locally
The two Netlify sites serve clean separate folders so the public site never exposes the admin page:

- **Public site (`gecwtimes`):** Needs `bus-times-V1.3.html` renamed to `index.html`, plus `manifest.webmanifest`, `sw.js`, `icon-96.png`, `icon-192.png`, `icon-512.png`, `favicon.ico`, `robots.txt`, `sitemap.xml`, and `_headers` in one folder.
- **Admin site:** Needs only `bus-times-V1.3-admin.html` renamed to `index.html` (plus `_headers` with `X-Robots-Tag: noindex, nofollow`) in a separate folder.

Using PowerShell from this directory (or using a staging folder):

```powershell
# Example: deploy updated public and admin folders via Netlify CLI
npx.cmd netlify-cli deploy --dir=".\deploy-public" --site="<PUBLIC_SITE_ID>" --prod
npx.cmd netlify-cli deploy --dir=".\deploy-admin" --site="<ADMIN_SITE_ID>" --prod
```

*(Or drag-and-drop those separate folders onto each site's Deploys page in Netlify.)*

### Quick fixes & gotchas
- **"Too many submissions from your network. Try again later."**: Students on shared college Wi-Fi share one public IP (`x-forwarded-for`), so they count toward the 20/hour limit together. If needed, increase `20` in `public.rate_limit` in Supabase SQL Editor.
- **Supabase project paused?** Free-tier Supabase projects pause after 7 days of zero API activity. If the timetable ever stops loading after a quiet college break, open [Supabase Dashboard](https://supabase.com/dashboard) and click **Restore project**.
- **Want to rename early test buses** (like `KSRTC ( from koothuparampa)` or `KSRTC Fast passenger`)? Open your admin dashboard, scroll to **Live buses**, tap **Edit**, update the name, and tap **Save**.
- **Browser still shows old site after an update?** Because `sw.js` uses network-first for HTML and `Cache-Control: no-cache` on `sw.js`, one refresh fetches the new version (installed PWAs may need a second refresh after the service worker activates).
