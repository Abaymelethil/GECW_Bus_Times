# GECW Bus Times

A lightweight, offline-capable bus timetable web app for **Government Engineering College, Wayanad (GECW)**, covering **Kannur road** and **Manathavady road** departures along with crowdsourced bus/time suggestions and moderation tools.

- **Live Timetable:** [https://gecwtimes.netlify.app](https://gecwtimes.netlify.app)
- **QR Code:** [gecwtimes-qr.png](./gecwtimes-qr.png)
- **Contact:** `grootwithwifi@gmail.com`

---

## Architecture

The project uses two separate static single-file frontends backed by **Supabase** (PostgreSQL, Auth, and Row Level Security):

```text
  Public Visitors (Mobile / Desktop)          Moderators / Admins
  Static PWA (bus-times-V1.3.html)            Separate Admin UI (bus-times-V1.3-admin.html)
               │                                           │
               │ reads approved buses & times              │ authenticates via Supabase Auth
               │ submits pending buses/times/reports       │ approves, edits, applies reports, backups
               ▼                                           ▼
        ┌─────────────────────────────────────────────────────────┐
        │               Supabase (PostgreSQL + Auth)              │
        │   - Row Level Security (RLS) enforces permissions       │
        │   - Anonymous users can read approved data & submit     │
        │     rate-limited pending suggestions/reports            │
        │   - Only accounts in public.admins can modify live data │
        └─────────────────────────────────────────────────────────┘
```

- **Separated Public & Admin Frontends:** Keeping the public timetable and the admin dashboard in separate deployments avoids exposing admin controls to regular visitors.
- **Database-Enforced Security:** Access control lives in Supabase Row Level Security (`public.is_admin()`) rather than URL secrecy; unauthenticated or non-admin users cannot approve, edit, or delete live records.

---

## Repository Contents

| File | Description |
| :--- | :--- |
| `bus-times-V1.3.html` | Public timetable PWA (HTML + CSS + JS in a single file; deployed as `index.html`). |
| `bus-times-V1.3-admin.html` | Admin moderation & management dashboard (single file; deployed separately as `index.html`). |
| `bus-times-V1.3-setup.sql` | PostgreSQL schema, RLS policies, rate-limit rules, and RPC functions for Supabase. |
| `manifest.webmanifest` | PWA manifest (app name, display mode, theme colors, icon metadata). |
| `sw.js` | Service Worker caching app shell files and API responses for offline timetable access. |
| `icon-96.png`, `icon-192.png`, `icon-512.png`, `favicon.ico` | App and browser icons. |
| `_headers` | Static hosting headers (`manifest.webmanifest`, `sitemap.xml`, `Cache-Control: no-cache` on `sw.js`). |
| `robots.txt`, `sitemap.xml` | Search-engine crawling rules and XML sitemap for the public timetable site. |
| `gecwtimes-qr.png` | Printable 512×512 QR code pointing to `https://gecwtimes.netlify.app`. |
| `bus-times-V1.3-instructions.txt` | Original V1.3 setup notes and deployment checklist. |
| `bus-times.html`, `bus-times (1).html`, `bus-times (2).html`, `bus-times-V1.1.html`, `bus-times-V1.2.html` | Earlier prototype/draft HTML iterations kept for reference. |
| `.gitignore` | Excludes local `.netlify/` CLI state from Git. |

---

## Features

### Public Timetable (`bus-times-V1.3.html`)
- **Road Filter & Instant Search:** Filter between `All roads`, `Kannur road`, and `Manathavady road`, and search across bus name, route/destination, and road.
- **Live "Now" Marker & Countdown:** Dims past departures (`.past`), renders a `Now, H:MM AM/PM` divider, and highlights the next upcoming bus (`.next`) with a live countdown badge (`Now`, `in X min`, `in Xh Ym`), refreshing every 15 seconds.
- **Traffic Notice:** Displays `"Times may vary depending on the traffic conditions."` above the list.
- **Light / Dark Theme:** Toggle (`☀ Light` / `☾ Dark`) persists preference in `localStorage` and falls back to system color scheme.
- **Offline / PWA Support:** Caches the latest timetable in `localStorage` (`gecw_cache_v1`) and via `sw.js` so previously loaded schedules stay readable offline.
- **Community Contributions (`#/add`):**
  - **Suggest a bus (`#/add`):** Supports `KSRTC` categories (`ORDINARY`, `FAST PASSENGER`, `SUPER FAST`, `SUPERFAST PREMIUM`, `OTHERS`) or custom `Private` bus names. If a bus with the same `(name, route, road)` already exists, `submit_bus` attaches the new time(s) to that bus as `pending` rather than rejecting duplicates.
  - **Add a time (`#/add/time`):** Submit additional passing times for an already-listed bus (`submit_times`).
  - **Report wrong / stopped (`#/add/report`):** Report a listed bus time as **Time changed** or **No longer runs** with an optional note (`submit_report`).

### Admin Dashboard (`bus-times-V1.3-admin.html`)
- **Moderation Queues:** Review pending bus suggestions and pending times (**Approve** / **Reject**), and review visitor time reports (**Apply** / **Dismiss**).
- **Direct Publishing & Inline Editing:** Add approved buses/times immediately, update bus details or edit/remove individual times inline under **Live buses**, or delete entire buses.
- **Backup & Restore:** Export a full `bus-times-backup-YYYY-MM-DD.json` snapshot or restore buses and times from a backup file.

---

## Database Schema & Security (`bus-times-V1.3-setup.sql`)

### Tables
- `public.buses`: `id`, `name` (1–40 chars), `route` (1–60 chars), `dir` (`Kannur road` or `Manathavady road`), `status` (`pending` or `approved`), with a case-insensitive unique index on `(lower(name), lower(route), dir)`.
- `public.times`: `id`, `bus_id` (cascade delete), `time` (`HH:MM` 24-hour format), `status` (`pending` or `approved`), unique on `(bus_id, time)`.
- `public.reports`: `id`, `bus_id`, `time_id` (cascade delete), `old_time`, `kind` (`changed` or `stopped`), `new_time`, `note`.
- `public.submissions`: Stores request IP and timestamp for rate limiting (entries older than 1 day are pruned automatically).
- `public.admins`: Stores Supabase `auth.users` IDs granted admin permissions.

### Security & Anti-Spam Controls
- **Row Level Security (RLS):** Enabled on all 5 tables. Anonymous visitors (`anon`) can only `SELECT` rows with `status = 'approved'` on `buses` and `times`, and cannot directly read or modify `admins`, `submissions`, or `reports`. Only authenticated users matching `public.is_admin()` can mutate live records or manage moderation queues.
- **Rate-Limited Public RPCs:** `submit_bus`, `submit_times`, and `submit_report` execute as `SECURITY DEFINER`, insert submissions strictly as `pending` / reports, and enforce `rate_limit` caps of **20 submissions per hour** per IP/network and **300 total pending items** (pending buses + pending times + reports).
- **Client Key Safety:** Only Supabase's public publishable/anon key is placed in client HTML files. Never place a `service_role` or `sb_secret_` key in client code.

---

## Self-Hosting Setup

To run an independent instance of this project:

1. **Create a Supabase project** and execute `bus-times-V1.3-setup.sql` in the SQL Editor.
2. **Create an admin user** in Supabase **Authentication -> Users**, then insert its UUID into `public.admins`:
   ```sql
   insert into public.admins (user_id) values ('<AUTH_USER_UUID>');
   ```
   Ensure **Allow new users to sign up** is disabled under **Authentication -> Providers** so visitors cannot register accounts.
3. **Configure both HTML files** by setting `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `bus-times-V1.3.html` and `bus-times-V1.3-admin.html` to point to your Supabase project URL and publishable/anon key. (Update canonical/meta URLs in `bus-times-V1.3.html`, `robots.txt`, `sitemap.xml`, and the contact email if hosting under a different domain.)
4. **Deploy separately:**
   - **Public site:** Host `bus-times-V1.3.html` as `index.html` alongside `manifest.webmanifest`, `sw.js`, `icon-96.png`, `icon-192.png`, `icon-512.png`, `favicon.ico`, `robots.txt`, `sitemap.xml`, and `_headers`.
   - **Admin site:** Host `bus-times-V1.3-admin.html` separately as `index.html` (with an `X-Robots-Tag: noindex, nofollow` header), or open it locally.

---

## Notes & Troubleshooting

- **Shared campus Wi-Fi rate limits:** Visitors sharing the same outbound IP (`x-forwarded-for`) share the 20 submissions/hour `rate_limit` quota. That threshold can be adjusted in `public.rate_limit` in `bus-times-V1.3-setup.sql`.
- **Supabase free-tier inactivity:** Free-tier Supabase projects pause after 7 days with no API traffic and can be restored from the Supabase Dashboard if needed.
- **Cached Service Worker updates:** `sw.js` uses network-first navigation handling with `Cache-Control: no-cache` on `/sw.js`, so reloading updates cached assets cleanly.
