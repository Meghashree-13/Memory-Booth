# Memory Booth

**A little space to capture big memories.**  
*Capture moments. Share smiles. Keep memories.*

Memory Booth is a Flutter Web photobooth and real-time memory-sharing application. It works both as an offline-capable **Individual Booth** and as a room-based **Together Booth** powered by Supabase and peer-to-peer WebRTC video.

---

## Features

### Individual Booth
- **4-Shot Timed Capture**: 3-second countdown per shot with visual shutter flash and multi-camera switching when multiple cameras are available.
- **Live & Pixel-Level Filters**: Six filters (*Original*, *Vintage*, *Black & White*, *Warm*, *Soft*, *Retro*) rendered live in the viewfinder (CSS filters on web, color matrices on native) and baked into exported PNGs via RGBA pixel processing.
- **Booth Themes & Frames**: Four curated themes (*Soft Blush*, *Midnight Stars*, *Retro Booth*, *Sage Garden*), each with three strip frame palettes, matching typography, and stickers.
- **Memory Strip Export**: Live Memory Strip preview with PNG download and Web Share API support (`navigator.share` with automatic download fallback).

### Together Booth
- **Private Room Creation & Joining**: Generate a 6-character room code (`create_together_room` RPC) or join via code or shareable invite link (`?room=CODE`). Rooms automatically expire after 24 hours.
- **Live WebRTC Camera Experience (`Together Camera`)**: Peer-to-peer live video and optional microphone feed (`flutter_webrtc`) with camera switching, mic mute/unmute, and reconnect support. Uses public Google STUN servers by default and supports optional TURN credentials at build time.
- **Synchronized Capture & Fallback**: Trigger a synchronized countdown and simultaneous photo capture across both participants via Supabase Realtime Broadcast, or use the built-in manual 4-shot upload flow.
- **Shared Memory Gallery & Strip Composer**: Real-time **Memory Gallery** with paired synced captures, per-participant photo selection (up to 4 photos each), pair retake, own-photo deletion, room cleanup by the host, side-swapping, and combined 2-column **Shared Memory Strip** PNG export.

---

## Technology Stack

- **Frontend**: Flutter (Web) & Dart (`^3.11.3`)
- **Camera & Media**: `camera`, `flutter_webrtc`
- **Image Processing & Rendering**: Custom RGBA pixel processor (`filter_processor.dart`), `dart:ui` Canvas strip composer (`strip_composer.dart`), HTML5 `<canvas>` / `<video>` interop (`web/index.html`)
- **Backend & Sync**: `supabase_flutter` (Anonymous Auth, PostgreSQL with Row Level Security, RPC functions, Realtime Postgres Changes & Broadcast, Private Storage)
- **Typography & Networking**: `google_fonts`, `http`
- **Hosting**: Static web deployment compatible with Netlify (`netlify.toml`)

---

## Project Structure

```text
memory_booth_portfolio/
├── .gitignore
├── netlify.toml                         # Root Netlify publish & SPA redirect config
├── README.md                            # Main repository documentation
└── memory_booth/                        # Flutter application root
    ├── .env.example                     # Safe build-time environment template
    ├── .gitignore
    ├── pubspec.yaml
    ├── supabase_schema.sql              # Complete DB schema, RPCs, RLS, Realtime & Storage setup
    ├── lib/
    │   ├── main.dart                    # App entry point & ThemeScope
    │   ├── config.dart                  # Branding & default copy constants
    │   ├── supabase_config.dart         # --dart-define Supabase config & validation
    │   ├── webrtc_config.dart           # STUN defaults & optional --dart-define TURN config
    │   ├── booth_data.dart              # Filter definitions & color matrices
    │   ├── theme.dart                   # 4 booth themes & 12 strip frames
    │   ├── filter_processor.dart        # Pixel-level RGBA filter processor
    │   ├── strip_composer.dart          # 1-column & 2-column Memory Strip PNG generator
    │   ├── download*.dart               # Web download/share & file picker interop
    │   ├── web_camera_filter*.dart      # Web video CSS filter & frame capture interop
    │   ├── models/together_models.dart  # Room, participant, photo & signal models
    │   ├── services/
    │   │   ├── room_code.dart           # Room code generator, validator & invite URLs
    │   │   ├── together_service.dart    # Supabase auth, RPCs, storage & Realtime streams
    │   │   └── together_rtc_controller.dart # WebRTC peer connection & signaling controller
    │   ├── screens/
    │   │   ├── landing_screen.dart      # Mode selection & theme switcher
    │   │   ├── booth_screen.dart        # Individual & fallback 4-shot camera screen
    │   │   ├── result_screen.dart       # Memory Strip preview & customization
    │   │   ├── together_screen.dart     # Create / Join room entry screen
    │   │   └── together_room_screen.dart# Live room, gallery & combined strip builder
    │   └── widgets/
    │       ├── chips.dart
    │       ├── live_together_booth.dart # Dual-pane live WebRTC viewfinder
    │       └── theme_picker.dart
    ├── test/                            # Unit & widget tests
    └── web/                             # Web entry point, manifest & icons
```

---

## Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `^3.11.3`) with Web support enabled
- Google Chrome or another modern browser with WebRTC / `getUserMedia` support
- A free [Supabase](https://supabase.com) account (required for Together Booth; Individual Booth works locally without a backend)
- Optional: [Netlify CLI](https://docs.netlify.com/cli/get-started/) or a Netlify account for deployment

---

## Independent Supabase Backend Setup

Each developer must connect Memory Booth to their **own** Supabase project:

1. **Create a Supabase Project**: In the [Supabase Dashboard](https://supabase.com/dashboard), create a new project.
2. **Enable Anonymous Sign-Ins**:
   - Navigate to **Authentication → Providers → Anonymous Sign-Ins**.
   - Enable **Allow anonymous sign-ins** and save.
3. **Run the Database & Storage Script**:
   - Open **SQL Editor → New query**.
   - Paste the entire contents of [`memory_booth/supabase_schema.sql`](memory_booth/supabase_schema.sql) and run it.
4. **Verify the Four Required Tables (with RLS Enabled)**:
   - Under **Table Editor** or **Database → Tables**, confirm these tables exist in `public` and have **Row Level Security** enabled:
     - `rooms`
     - `room_participants`
     - `room_photos`
     - `room_signals`
   - Confirm the RPC functions `create_together_room` and `join_together_room` were created under **Database → Functions**.
5. **Verify the Private Storage Bucket & Policies**:
   - Go to **Storage → Buckets** and confirm `room-photos` exists and is **Private** (`public = false`, 10 MB limit, `image/png`, `image/jpeg`, `image/webp`).
   - Under **Storage → Policies**, confirm participant-scoped `SELECT`, `INSERT`, and owner/creator `DELETE` policies exist for `room-photos`.
6. **Verify Supabase Realtime**:
   - Go to **Database → Publications → `supabase_realtime`** and confirm `rooms`, `room_participants`, `room_photos`, and `room_signals` are enabled.
7. **Copy Your Client Credentials**:
   - Go to **Project Settings → API** and copy your **Project URL** (`https://your-project-ref.supabase.co`) and **Publishable / Anon Key** (`your-publishable-or-anon-key`).

---

## Environment Configuration (`.env`)

1. Move into the Flutter app directory and install dependencies:
   ```bash
   cd memory_booth
   flutter pub get
   ```
2. Copy `.env.example` to `.env` (`.env` is gitignored and must never be committed):
   ```bash
   cp .env.example .env
   ```
   On Windows PowerShell:
   ```powershell
   Copy-Item .env.example .env
   ```
3. Edit `memory_booth/.env` with your own Supabase values:
   ```env
   SUPABASE_URL=https://your-project-ref.supabase.co
   SUPABASE_ANON_KEY=your-publishable-or-anon-key
   ```
   > Use the **base** project URL (without `/rest/v1/`).

---

## Running Locally & Testing

All Flutter commands run from inside `memory_booth/`:

```bash
cd memory_booth

# Run locally in Chrome
flutter run -d chrome --dart-define-from-file=.env

# Static analysis
flutter analyze

# Run unit & widget tests
flutter test
# Or with your .env loaded:
flutter test --dart-define-from-file=.env
```

---

## Building for Production Web

From inside `memory_booth/`:

```bash
cd memory_booth
flutter build web --release --dart-define-from-file=.env
```

Or pass variables explicitly (useful in CI/CD):

```bash
cd memory_booth
flutter build web --release \
  --dart-define=SUPABASE_URL="https://your-project-ref.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="your-publishable-or-anon-key"
```

The production output is generated in `memory_booth/build/web/`.

---

## Deploying to Your Own Netlify Account

The repository includes a root [`netlify.toml`](netlify.toml) configured with `publish = "memory_booth/build/web"` and an SPA fallback redirect (`/*` → `/index.html`, status `200`).

### Option 1: Deploy a Prebuilt Release (`memory_booth/build/web`)
1. Build locally using your `.env`:
   ```bash
   cd memory_booth
   flutter build web --release --dart-define-from-file=.env
   cd ..
   ```
2. Create and link your own Netlify site (or drag-and-drop `memory_booth/build/web` in the Netlify dashboard):
   ```bash
   netlify sites:create --name your-memory-booth-site
   netlify link --name your-memory-booth-site
   netlify deploy --prod
   ```
   *(Make sure `.netlify/` stays untracked and never contains another site's `siteId`.)*

### Option 2: Automated CI Builds via GitHub + Netlify
1. Connect your forked/cloned repository to a new site in the Netlify dashboard.
2. In **Site configuration → Environment variables**, add:
   - `SUPABASE_URL` = `https://your-project-ref.supabase.co`
   - `SUPABASE_ANON_KEY` = `your-publishable-or-anon-key`
3. Configure a build command that installs/caches Flutter in CI and runs:
   ```bash
   cd memory_booth && flutter pub get && flutter build web --release --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
   ```
4. Keep **Publish directory** as `memory_booth/build/web`.

---

## Security Guidance

- **Flutter Web code is public**: Any value passed via `--dart-define` into `flutter build web` is compiled into client-side JavaScript (`main.dart.js`) and visible to anyone inspecting browser DevTools.
- **Never publish private secrets**: Never put a Supabase `service_role` key, `sb_secret_*` key, database password, or long-lived private TURN credentials in `.env`, `netlify.toml`, or Flutter code.
- **RLS protects your data**: Client-side Supabase access relies on your public Publishable/Anon key plus Anonymous Auth and Row Level Security in `supabase_schema.sql`.
- **Optional TURN servers**: If peers are behind strict symmetric NATs, prefer setting `TURN_ENDPOINT_URL` to a backend/Supabase Edge Function returning short-lived ephemeral TURN credentials (`{ "iceServers": [...] }`).

---

## Troubleshooting

- **"Supabase is not configured yet" / setup warning in Together Booth**:
  - Make sure you ran Flutter with `--dart-define-from-file=.env` (or `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`) from inside `memory_booth/`.
- **Error mentioning `/rest/v1/`**:
  - `SUPABASE_URL` must be the base URL (`https://your-project-ref.supabase.co`), **not** `https://your-project-ref.supabase.co/rest/v1/`.
- **Room creation or join fails with auth/permission errors**:
  - Verify **Anonymous Sign-Ins** is enabled in Supabase **Authentication → Providers**, and confirm you executed the full [`memory_booth/supabase_schema.sql`](memory_booth/supabase_schema.sql) script.
- **Camera access denied or black preview**:
  - Browser `getUserMedia` requires **HTTPS** (or `localhost`). On deployed sites, ensure you visit over `https://` and allow camera permissions in the browser address bar.
- **Live video stays stuck at Connecting / ICE failed**:
  - Public Google STUN handles most networks, but strict corporate or mobile carrier NATs may require a TURN server configured via `TURN_ENDPOINT_URL` or `TURN_URL` / `TURN_USERNAME` / `TURN_CREDENTIAL`.
