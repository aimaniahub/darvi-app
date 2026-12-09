# Darvi Billing — New Features Architecture & Implementation Plan

**Document:** `NEW_FEATURES.md`  
**Target Stack:** Flutter (Android / Desktop / Web) · Drift (SQLite) · Supabase (PostgreSQL + Realtime + Storage) · BLoC / Cubit  
**Scope:**
1. **Employee GPS Location Tracking, Day-Wise Logs, Geofencing & Admin Caution Alerts**
2. **Inbuilt Employee Call Centre, Contact Sync, Call Timing/Duration, Recording & Admin Call Tracker**

---

## 1. Feature A: Employee Location Tracking, Geofencing & Admin Analytics

### 1.1 Core Business Flow
1. **Mandatory Location Gate at Login (`LoginPage` / `AppCubit`)**
   - Before a Nursery / Field Employee completes PIN login:
     - Check if device GPS / Location Services are enabled (`Geolocator.isLocationServiceEnabled()`).
     - Request `ACCESS_FINE_LOCATION` (and `ACCESS_COARSE_LOCATION`). If denied or GPS is OFF, block login with a clear prompt to enable GPS / grant permission.
     - Capture the initial GPS fix (`latitude`, `longitude`, `accuracy_m`, `recorded_at`) and attach it to the login session.
     - Immediately insert a `login` ping into `employee_locations` (local Drift + Supabase) and evaluate geofence compliance.
2. **Day-Wise Continuous & Event-Driven Location Capture**
   - While an employee is logged in (especially Field Officers, Agronomists, and Nursery Staff):
     - **Foreground + Background Service**: Use `geolocator` + `flutter_background_service` (with a persistent Android foreground notification: *"Darvi Shift Active — Location Tracking Enabled"*) to capture location pings every **2–5 minutes** or every **50–100 meters** of movement (`distanceFilter: 50`).
     - **Event-based pings**: Also capture location on `login`, `pos_checkout`, `site_visit`, `delivery`, and `logout`.
     - **Day-wise partitioning**: Every ping stores `work_date` (`YYYY-MM-DD`) so Admin can query any employee's exact daily route, login/logout coordinates, and movement timeline.
     - **Offline resilience**: Pings are written to local Drift `employee_locations` with `synced = false` and batch-pushed to Supabase whenever connectivity is available.
3. **Designated Coordinated Area (Geofencing) & Admin Caution Alerts**
   - **Zone Definition (`geofence_zones`)**: Admin defines one or more geofenced areas (e.g., *Hubli Main Nursery*, *Dharwad Field Zone*, or a customer/plot zone) with `center_lat`, `center_lng`, and `radius_meters` (e.g., `200m`, `500m`, `1000m`), plus optional shift hours (`active_start_time`, `active_end_time`).
   - **Assignment (`employee_geofence_assignments`)**: Each employee can be assigned a primary designated zone (or multiple allowed zones).
   - **Geofence Evaluation Logic (Haversine + Anti-Jitter Hysteresis)**:
     - On each GPS ping, compute Haversine distance $d$ from the employee's assigned zone center.
     - Account for GPS accuracy: an employee is flagged **Outside Zone** only when:
       $$d - \text{accuracy\_m} > \text{radius\_meters}$$
     - Require **2 consecutive outside pings** (or 1 ping > `radius + 100m`) before raising a caution alert to prevent false alarms from indoor GPS drift.
   - **Admin Caution Trigger (`employee_geofence_alerts`)**:
     - When a breach occurs:
       1. Insert a caution record into `employee_geofence_alerts` (`alert_type: 'outside_zone'`, `latitude`, `longitude`, `distance_outside_m`, `triggered_at`, `status: 'open'`).
       2. Push immediately to Supabase `employee_geofence_alerts`.
       3. Admin app subscribes to Supabase Realtime on `employee_geofence_alerts` & `employee_locations`, showing:
          - Live **Caution Banner / Notification** with employee name, exact timestamp, distance outside zone, and live coordinates.
          - Quick actions for Admin: **View Live Location**, **Call Employee**, **Acknowledge**, or **Resolve (with note)**.
       4. When the employee returns inside the radius, automatically log a `geofence_enter` event and update the open alert's `returned_at` timestamp.

### 1.2 Admin Location Analytics & Dynamic Live Updates UI
Create a dedicated **Live Staff & Location Analytics** screen (`/locations`, accessible from Admin Menu & Dashboard):
- **Live Map View** (`flutter_map` + OpenStreetMap tiles — zero API key cost, works offline-cached):
  - Shows all employees' latest pins (Green = Inside Zone, Red = Outside Zone / Caution, Grey = Offline/Logged Out).
  - Draws translucent geofence circles around each designated coordinate area.
  - Clicking an employee pin opens a bottom sheet with live coordinates, last updated timestamp, battery/accuracy, distance from zone, and quick **Call** / **View Day Route** actions.
- **Dynamic Live Feed & Caution Panel**:
  - Real-time stream of open geofence cautions with timestamp (`HH:mm:ss`), distance outside boundary, and Acknowledge/Resolve buttons.
- **Day-Wise Route & Analytics Tab**:
  - Filter by **Date** and **Employee**.
  - Renders the employee's **route polyline** on the map + chronological timeline (`09:02 AM Login` → `11:15 AM Site Visit` → `01:40 PM Caution: 340m outside zone` → `06:05 PM Logout`).
  - **Daily KPIs**: Total Distance Traveled (km), Time Inside Zone vs. Outside Zone, Total Pings, Caution Count.

---

## 2. Feature B: Inbuilt Employee Call Centre, Timing, Recording & Admin Call Tracker

### 2.1 Critical Android Technical Architecture Decision
On **Android 10+ (API 29+)**, Google restricts third-party apps from capturing raw cellular/PSTN voice audio (`VOICE_CALL` audio source is restricted to system/privileged apps). Therefore, to make call timing **and** call recording **100% real and working** on standard Android devices, we use a **two-tier architecture**:

#### Tier 1 (Recommended Primary): In-App VoIP / WebRTC Call Centre
- **Engine**: **Twilio Voice SDK** or **LiveKit / Agora + SIP Trunk** (e.g., Exotel / Twilio Indian PSTN bridge).
  - **Outgoing Calls**: Employee dials any saved customer/lead or custom number directly from the Darvi app UI → app connects via VoIP/SIP to the customer's phone number.
  - **Incoming Calls**: Customer calls the Darvi business number → routed via SIP/Webhook to the assigned employee's app using `flutter_callkit_incoming` (native full-screen incoming call UI even when locked).
  - **Call Timings**: Exact `initiated_at`, `answered_at`, `ended_at`, `ring_duration_sec`, and `talk_duration_sec` are tracked deterministically in code.
  - **Call Recording**: Recorded cleanly on the VoIP media bridge (or in-app audio stream) as `.m4a` / `.mp3` / `.opus`, uploaded to **Supabase Storage** (`call-recordings/{workspace_id}/{employee_id}/{call_id}.m4a`), and linked to `call_logs.recording_url`.

#### Tier 2 (Immediate Offline/SIM Fallback): Native SIM Dialer + Android CallLog Sync
- If VoIP/SIP is not configured or the device has no internet:
  - Employee places calls via the inbuilt Contact/Dialer UI using `ACTION_CALL` / `url_launcher` (`tel:`).
  - A lightweight Android `MethodChannel` reads `CallLog.Calls` (`READ_CALL_LOG`, `READ_PHONE_STATE`) immediately after the call ends to capture **real exact call start time, end time, duration (seconds), direction (incoming/outgoing/missed), and phone number**.
  - After the call, prompt the employee to log a quick **Call Outcome & Optional Voice Memo** (`record` package), which uploads to Supabase Storage.

> **Recommendation**: Implement the **Unified Call Centre Repository & UI** first with **Tier 2 (SIM CallLog Sync + Contact Book + Voice Memo)** working out-of-the-box with zero external paid accounts, and plug in **Tier 1 (Twilio Voice / LiveKit SIP)** via a clean `CallProvider` interface so VoIP + full automatic call recording works seamlessly once SIP/VoIP credentials are added.

### 2.2 Employee Call Centre UI (`/call-centre`)
- **Contacts Tab**:
  - Auto-synced with `customers` and `leads` tables, plus custom `call_contacts` (Name, Phone, Tag: Farmer / Lead / Supplier / Staff, Notes).
  - 1-tap **Add Contact**, **Search**, and **Call** button.
- **Dialer & Active Call Screen**:
  - Inbuilt keypad + quick contact lookup.
  - Active call overlay showing contact name, live `MM:SS` talk timer, Mute, Speaker, Recording badge, and End Call.
  - Post-call disposition sheet: Outcome (`Interested`, `Follow-up Required`, `Order Confirmed`, `Not Reachable`, `Callback`), Notes, and auto-link to Customer/Lead.
- **My Call History**:
  - Employee's own incoming, outgoing, and missed calls with exact duration and recording playback.

### 2.3 Admin Call Tracker UI (`/call-tracker`)
- **KPI Summary Cards**:
  - Total Calls Today / Range, Outgoing vs. Incoming vs. Missed, Total Talk Time (`Xh Ym`), Average Call Duration, Recorded Calls Count.
- **Employee Leaderboard / Breakdown**:
  - Per-employee call count, total talk time, missed rate, and conversion notes.
- **Call Logs & Audio Playback Table**:
  - Columns: `Date/Time`, `Employee`, `Contact / Number`, `Direction` (Incoming/Outgoing/Missed), `Duration`, `Outcome`, `Recording`.
  - Built-in **Audio Player** (`just_audio`) with Play/Pause, seek bar, and playback speed (`1x`, `1.5x`) streaming directly from Supabase Storage (or local cached file).
  - Filters: Employee, Date Range, Direction, Outcome, Search by Phone/Name.

---

## 3. Database Schema (Supabase PostgreSQL + Drift SQLite)

### 3.1 New Tables

```sql
-- 1. Designated Geofence Zones
CREATE TABLE IF NOT EXISTS public.geofence_zones (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  name TEXT NOT NULL,
  description TEXT,
  center_lat DOUBLE PRECISION NOT NULL,
  center_lng DOUBLE PRECISION NOT NULL,
  radius_meters DOUBLE PRECISION NOT NULL DEFAULT 300,
  active_start_time TEXT DEFAULT '08:00',
  active_end_time TEXT DEFAULT '20:00',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Employee-to-Geofence Assignments
CREATE TABLE IF NOT EXISTS public.employee_geofence_assignments (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  employee_id BIGINT NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  zone_id BIGINT NOT NULL REFERENCES public.geofence_zones(id) ON DELETE CASCADE,
  is_primary BOOLEAN NOT NULL DEFAULT TRUE,
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(employee_id, zone_id)
);

-- 3. Day-wise Employee Location Pings
CREATE TABLE IF NOT EXISTS public.employee_locations (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  employee_id BIGINT NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  work_date DATE NOT NULL DEFAULT CURRENT_DATE,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  accuracy_m DOUBLE PRECISION,
  speed_mps DOUBLE PRECISION,
  battery_pct INTEGER,
  event_type TEXT NOT NULL DEFAULT 'ping', -- login | ping | geofence_exit | geofence_enter | logout | visit
  is_inside_geofence BOOLEAN NOT NULL DEFAULT TRUE,
  distance_from_zone_m DOUBLE PRECISION DEFAULT 0,
  zone_id BIGINT REFERENCES public.geofence_zones(id),
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_emp_loc_emp_date ON public.employee_locations(employee_id, work_date, recorded_at);

-- 4. Geofence Breach Caution Alerts for Admin
CREATE TABLE IF NOT EXISTS public.employee_geofence_alerts (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  employee_id BIGINT NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  zone_id BIGINT REFERENCES public.geofence_zones(id),
  alert_type TEXT NOT NULL DEFAULT 'outside_zone', -- outside_zone | gps_disabled
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  distance_outside_m DOUBLE PRECISION NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'open', -- open | acknowledged | resolved
  admin_note TEXT,
  triggered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  returned_at TIMESTAMPTZ,
  acknowledged_at TIMESTAMPTZ
);

-- 5. Call Centre Contacts
CREATE TABLE IF NOT EXISTS public.call_contacts (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  contact_type TEXT NOT NULL DEFAULT 'customer', -- customer | lead | supplier | staff | other
  customer_id BIGINT REFERENCES public.customers(id),
  lead_id BIGINT REFERENCES public.leads(id),
  notes TEXT,
  created_by_employee_id BIGINT REFERENCES public.employees(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Call Logs & Recordings
CREATE TABLE IF NOT EXISTS public.call_logs (
  id BIGSERIAL PRIMARY KEY,
  workspace_id BIGINT NOT NULL DEFAULT 1,
  employee_id BIGINT NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  contact_id BIGINT REFERENCES public.call_contacts(id),
  customer_id BIGINT REFERENCES public.customers(id),
  lead_id BIGINT REFERENCES public.leads(id),
  phone_number TEXT NOT NULL,
  contact_name TEXT,
  direction TEXT NOT NULL, -- outgoing | incoming | missed
  call_mode TEXT NOT NULL DEFAULT 'voip', -- voip | cellular
  status TEXT NOT NULL DEFAULT 'completed', -- completed | missed | rejected | failed
  started_at TIMESTAMPTZ NOT NULL,
  answered_at TIMESTAMPTZ,
  ended_at TIMESTAMPTZ,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  recording_url TEXT,
  recording_local_path TEXT,
  recording_duration_seconds INTEGER DEFAULT 0,
  outcome TEXT,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_call_logs_emp_date ON public.call_logs(employee_id, started_at DESC);
```

### 3.2 Supabase Storage & Realtime
- **Storage Bucket**: `call-recordings` (private bucket with signed URLs or authenticated read for Admin).
- **Realtime Publication**: Enable `supabase_realtime` on `employee_locations`, `employee_geofence_alerts`, and `call_logs` so the Admin UI updates dynamically without manual refresh.

---

## 4. App Architecture & Folder Structure

```text
lib/
├── core/services/
│   ├── location_tracking_service.dart      # GPS gate, foreground/background tracking, Haversine geofence check
│   ├── call_centre_service.dart            # VoIP/WebRTC + native CallLog sync abstraction
│   └── audio_recording_service.dart        # Recording upload to Supabase Storage & playback helper
├── data/
│   ├── local/db/app_database.dart          # Drift tables for GeofenceZones, EmployeeLocations, Alerts, CallContacts, CallLogs
│   └── repositories/
│       ├── local_location_repository.dart
│       └── local_call_repository.dart
└── features/
    ├── locations/                          # Admin Live Map, Geofence Zone Editor, Caution Alerts, Day-wise Route Analytics
    │   ├── presentation/cubit/location_analytics_cubit.dart
    │   └── presentation/pages/location_analytics_page.dart
    └── calls/                              # Employee Call Centre + Admin Call Tracker
        ├── presentation/cubit/call_centre_cubit.dart
        ├── presentation/pages/call_centre_page.dart
        └── presentation/pages/admin_call_tracker_page.dart
```

---

## 5. Required Packages & Android Permissions

### 5.1 `pubspec.yaml` Additions
- **Location & Maps**: `geolocator`, `flutter_background_service`, `flutter_map`, `latlong2`, `permission_handler`
- **Calls, Audio & Playback**: `record`, `just_audio`, `flutter_callkit_incoming`, `url_launcher` (plus `twilio_voice` or `livekit_client` for Tier 1 VoIP/SIP)

### 5.2 `AndroidManifest.xml` Additions
- `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`
- `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `FOREGROUND_SERVICE_MICROPHONE`
- `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`
- `READ_CALL_LOG`, `READ_PHONE_STATE`, `CALL_PHONE` (if using Tier 2 native cellular CallLog sync)
- `POST_NOTIFICATIONS` (Android 13+ for foreground service & admin caution alerts)

---

## 6. Phased Implementation Plan

| Phase | Deliverable | Key Tasks |
|---|---|---|
| **Phase 1: Database & Sync** | Supabase migration + Drift schema | Create the 6 tables + `call-recordings` bucket in Supabase via MCP; add Drift tables & `SupabaseSyncService` realtime listeners. |
| **Phase 2: Login GPS Gate & Tracking** | Mandatory GPS on login + background pings | Update `LoginPage` & `AppCubit` to enforce GPS ON + initial fix; build `LocationTrackingService` with Haversine geofence hysteresis. |
| **Phase 3: Admin Location & Caution UI** | Live Map, Geofence Zones & Day-wise Analytics | Build Geofence Zone setup in Admin, live caution alert banner/notifications, live employee map, and day-wise route/timeline view. |
| **Phase 4: Employee Call Centre** | Contacts, Dialer, Call Timing & Recording | Build `CallCentrePage` with CRM/Customer contacts, active call timer, call recording/upload, and native CallLog fallback. |
| **Phase 5: Admin Call Tracker** | Call Analytics & Audio Playback | Build `AdminCallTrackerPage` with employee talk-time KPIs, filterable call logs, and `just_audio` recording player. |
| **Phase 6: Testing & Field Verification** | Unit + Widget + Device tests | Test Haversine geofence alert triggers, offline ping queuing, call duration calculation, and Supabase Realtime updates on physical Android devices. |
