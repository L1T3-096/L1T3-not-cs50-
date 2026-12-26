# Hyderabad Map

A mobile-first Next.js app styled with Tailwind CSS showing a full-screen Leaflet map centered on Hyderabad (`17.3850, 78.4867`) with OpenStreetMap tiles, an **Add Pin** modal with rear-camera capture, client-side `800px` WebP compression, live GPS tagging, AI bin verification, and **Supabase** persistence.

## Features

- Full-screen (`100dvh`) responsive Leaflet map using OpenStreetMap tiles
- Centered on Hyderabad (`17.3850, 78.4867`) with a tappable top pill to recenter and show the active spot count
- Horizontal scrollable category filter pills at the top (**All**, **Street Bin**, **Wet/Dry Segregated**, **E-Waste**, **Bulk/C&D**)
- Floating bottom-right **Locate Me** crosshair button that flies to your live GPS location and renders a pulsing blue dot with an accuracy ring
- **Add Pin** modal triggered by the floating bottom `+` button:
  - Opens the phone's rear camera directly via `getUserMedia` (`facingMode: "environment"`) with an automatic `<input type="file" accept="image/*" capture="environment">` fallback
  - Compresses captured photos on the client side to a max width of `800px` **WebP** (`quality: 0.8`)
  - Verifies photos via `POST /api/verify-bin`, rejecting loose garbage piles instead of actual bins or drop-off points
  - Watches live `navigator.geolocation` coordinates with accuracy (`±m`) and a fallback toggle to use the current map center
- **Supabase Storage + Database**:
  - Uploads verified WebP photos to the public `bin-photos` bucket via `POST /api/spots`
  - Saves `lat`, `lng`, `category`, `photo_url`, `created_at` (plus optional `title`, `accuracy`, `is_active`) to `public.spots`
  - Fetches all active spots (`is_active = true`) from `GET /api/spots` and renders them as clickable pins with photo popups, category badges, `Verified X ago` timestamps, and three one-tap status buttons (**Still Here**, **Overflowing**, **Bin Missing / Removed**)
  - Automatically hides pins (and sets `is_active = false` in Supabase) once they receive **3 or more** `'Bin Missing'` reports
  - Before saving a new pin, checks for any active spot within **20 meters** via `GET /api/spots/nearby` and prompts *"Is this the same bin already mapped here?"* to either confirm the existing spot (`last_verified_at`) or add a separate bin
  - Gracefully falls back to `localStorage` if Supabase environment variables are not configured yet

## Setup

### 1. Configure environment variables
Copy `.env.example` to `.env.local` in `project/`:

```bash
cd project
cp .env.example .env.local
```

Set:
- **Vision API** (one of): `GEMINI_API_KEY` or `OPENAI_API_KEY` (optional: `VISION_PROVIDER=gemini|openai`)
- **Supabase**: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` (server-only, recommended for `/api/spots` uploads and writes)

### 2. Run the Supabase SQL schema
Open your Supabase project's **SQL Editor** and run [supabase/schema.sql](supabase/schema.sql). This creates:
- `public.spots` (`id`, `lat`, `lng`, `category`, `photo_url`, `title`, `accuracy`, `is_active`, `created_at`)
- The public `bin-photos` storage bucket
- Row-Level Security (RLS) policies for public read access to active spots and photos

### 3. Install & run
Install [Node.js](https://nodejs.org/) (LTS recommended) if it is not installed yet, then:

```bash
npm install
npm run dev
```

Open [http://localhost:3000](http://localhost:3000).

> **Note for mobile testing:** Modern mobile browsers require **HTTPS** (or `localhost`) for live `getUserMedia` camera previews and `navigator.geolocation`. Over plain HTTP on a local LAN IP, the modal falls back gracefully to `capture="environment"` and map center coordinates.

## API Routes

| Method & Path | Purpose |
| --- | --- |
| `POST /api/verify-bin` | Sends compressed WebP photo to Gemini/OpenAI Vision (rate-limited to **10 checks/hour/user**) and returns `{ is_valid_bin, bin_type, reason }` |
| `GET /api/spots` | Returns all active spots (`is_active = true`) from Supabase |
| `GET /api/spots/nearby` | Checks for an active spot within 20 meters (`?lat=&lng=&radius=20`) using Haversine distance |
| `POST /api/spots` | Uploads photo to `bin-photos` bucket and inserts `{ lat, lng, category, photo_url, created_at, last_verified_at }` into `spots` |
| `POST /api/spots/[id]/verify` | Updates `last_verified_at` on an existing active spot |
| `POST /api/spots/[id]/report` | Submits `still_here`, `overflowing`, or `missing`; auto-hides (`is_active = false`) at 3+ missing reports |
