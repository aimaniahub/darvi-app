# Darvi Billing — Employee Intelligence & Communication
## Full Architecture, Restructuring Story, Screen Specifications & Implementation Plan

**Document type:** Engineering README / implementation specification  
**Application:** Darvi Billing — Darvi Group Agri Tech  
**Target:** Internal business deployment (privately distributed; not intended for public Play Store release)  
**Client stack:** Flutter, Dart, BLoC/Cubit, Drift (SQLite)  
**Cloud stack:** Supabase PostgreSQL, Realtime, Storage, Auth/service-side authorization  
**Primary platforms:** Android employee app; Android/Desktop/Web admin surfaces where supported  
**Status:** Proposed engineering baseline — verify existing repository conventions before modifying production code.

---

# 1. Executive summary

This document restructures the proposed Employee GPS Location Tracking and Employee Call Centre features into an implementable product and engineering plan.

The objective is not to add two isolated screens. The objective is to build an **Employee Intelligence layer** inside Darvi Billing that connects:

1. Employee identity and work sessions.
2. Attendance and shift lifecycle.
3. GPS tracking and location history.
4. Assigned work zones and geofence events.
5. Admin caution alerts and operational visibility.
6. Customer/contact communication.
7. Call activity, outcomes and follow-up work.
8. Employee and business-level operational analytics.

The system must remain compatible with the existing Darvi Billing architecture. It must not replace the existing billing, inventory, payroll, employee or authentication systems without a verified reason.

## 1.1 Product principles

- **Internal deployment does not mean unrestricted device access.** Private distribution avoids public Play Store publication requirements, but Android permission rules, OS privacy controls, background execution limits and device restrictions still apply.
- **Business-configurable tracking:** tracking applies to designated roles and active work sessions, not automatically to every employee.
- **Visible and explainable tracking:** employees must know when tracking is active and why.
- **Offline-first:** local records are created first and synchronized safely when connectivity returns.
- **Server-authoritative security:** Flutter UI visibility is not authorization. PostgreSQL RLS and trusted backend operations enforce access.
- **Auditable operations:** important changes and admin access to sensitive records are logged.
- **No false precision:** GPS pings are samples, not a continuous exact route.
- **No fake call recording:** cellular call audio recording is not promised. VoIP recording is a separate engineered capability.
- **Incremental delivery:** each phase must have working screens, persistence, tests and acceptance criteria before the next phase begins.

## 1.2 Scope boundaries

### Included

- Employee work sessions (start shift, pause where configured, end shift).
- GPS permission and tracking state.
- Foreground/background location capture on supported Android devices.
- Offline location queue and synchronization.
- Geofence zones and employee assignments.
- Geofence caution events and admin resolution.
- Admin live map and day-wise route review.
- Employee contact book and CRM linkage.
- Dialer hand-off and permitted call metadata collection.
- Manual call outcome, notes and follow-up reminders.
- Optional voice memo.
- Future VoIP provider integration seam.
- Admin call analytics and protected recording playback when recordings exist.

### Not assumed

- Guaranteed background tracking after force-stop, device shutdown, revoked permissions or manufacturer battery-kill behavior.
- Guaranteed access to cellular CallLog on every Android build/device.
- Guaranteed cellular call audio recording.
- Exact location between recorded GPS samples.
- Public Play Store availability.
- Automatic access to every employee's personal contacts.
- A new backend service unless the existing Supabase architecture proves insufficient.

---

# 2. Restructured product story

## 2.1 The business problem

Darvi needs to understand field operations without depending entirely on manual updates. Admins need to know whether assigned employees have started work, whether they are operating in their assigned areas, which visits occurred, and whether customer communication is being followed up.

The current proposal has two feature groups—GPS tracking and call centre—but the business workflow connecting them is not fully defined. The improved product connects them through a common employee work session and operational activity timeline.

## 2.2 End-to-end employee story

1. Employee opens Darvi Billing and authenticates using the existing employee login/PIN mechanism.
2. The app checks whether the employee's role is configured for location tracking.
3. If tracking is required for that role, the app explains the purpose and requests the necessary Android permissions.
4. Employee starts a work session. The server/local system records the session start and initial location when available.
5. The app starts the supported Android foreground location service and displays a persistent tracking notification while tracking is active.
6. Location samples are written to Drift first. They are queued for synchronization.
7. The tracking engine evaluates the employee's assigned geofence zones using the location accuracy and zone rules.
8. A confirmed boundary transition creates a geofence event. It does not create a new caution alert for every GPS ping.
9. Admin sees the employee's latest reported location, tracking freshness and geofence state.
10. Employee performs business activities such as a site visit, delivery, POS checkout or customer call. These activities can be linked to the active work session.
11. Employee calls a customer using the available call method, returns to Darvi Billing and records the outcome or follow-up.
12. At the end of the shift, employee ends the work session. The app records the end event, stops tracking and queues remaining data for sync.
13. Admin reviews attendance, location history, visits, alerts and communication outcomes.

## 2.3 Admin story

Admin should be able to answer:

- Who is currently on an active work session?
- Which employees are assigned to field tracking?
- Which employees have a recent location update?
- Is the location inside an assigned zone, outside, uncertain or stale?
- Which caution alerts are open, acknowledged or resolved?
- What route samples were recorded for a selected date?
- Which site visits or business events occurred during the shift?
- Which customer calls were logged?
- Which calls require follow-up?
- Which employee follow-ups are overdue?
- Are any devices or employees failing to synchronize?

The dashboard must distinguish **actual data**, **derived estimates** and **missing/stale data**. It must never display a stale location as live.

---

# 3. Roles, permissions and operational rules

## 3.1 Suggested roles

Map these to the existing Darvi RBAC system; do not create a parallel role system if one already exists.

| Role | Employee tracking | Contacts/calls | Admin analytics | Zone management |
|---|---|---|---|---|
| Field employee | Own session and own tracking status | Own activity | No | No |
| Nursery employee | Own session and own tracking status | Own activity | No | No |
| Supervisor | Assigned team, subject to policy | Team activity if authorized | Team scope | View; optionally manage |
| Admin | Workspace scope | Workspace scope | Workspace scope | Manage |
| Owner/super-admin | Authorized workspace scope | Authorized workspace scope | Workspace scope | Manage |

## 3.2 Permission model

Implement permissions through existing RBAC claims/records and database RLS.

Suggested permission identifiers:

- `employee.session.start`
- `employee.session.end`
- `employee.location.read_own`
- `employee.location.read_team`
- `employee.location.read_workspace`
- `employee.geofence.read`
- `employee.geofence.manage`
- `employee.alert.acknowledge`
- `employee.alert.resolve`
- `employee.contacts.read`
- `employee.contacts.manage`
- `employee.calls.create`
- `employee.calls.read_own`
- `employee.calls.read_team`
- `employee.calls.read_workspace`
- `employee.recordings.play`
- `employee.recordings.manage`
- `employee.followups.manage`

Do not rely on hiding buttons. Every protected database query and storage operation must enforce the same permission boundary.

## 3.3 Work-session rules

- A user should not have more than one active work session unless the business explicitly supports concurrent sessions.
- A session must have a stable unique ID generated before synchronization.
- Login authentication and starting a shift are related but distinct operations. An employee may use the POS without starting a field-tracking shift if their role does not require one.
- If a shift is interrupted by app termination or device restart, restore the locally known session and reconcile it with the server.
- Never silently create a second shift because the app restarted.
- A session can end without a final GPS fix; record the location as unavailable rather than blocking logout indefinitely.
- Manual correction of a session by an authorized admin must create an audit record.

---

# 4. Technical architecture

## 4.1 High-level architecture

```text
                    DARVI BILLING
                         |
        +----------------+----------------+
        |                                 |
  EMPLOYEE ANDROID                  ADMIN CLIENTS
        |                           Android / Web /
        |                           Desktop where
        |                           supported
        |
  Flutter UI + BLoC/Cubit
        |
  Domain / Use Cases
        |
  Repository Interfaces
        |
  +-----+-------------------------------+
  |                                     |
Drift / SQLite                     Platform Services
(local-first)                      Android native
  |                                location service,
  |                                permissions, dialer
  |                                and supported APIs
  |
Sync Engine
  |
Supabase client / trusted operations
  |
  +---------------- SUPABASE ----------------+
  | PostgreSQL + RLS                         |
  | Realtime                                 |
  | Private Storage                          |
  | Edge Functions / trusted backend         |
  +------------------------------------------+
```

## 4.2 Architectural layers

### Presentation

Screens, widgets, Cubits/BLoCs, UI state and navigation.

Presentation must not contain:
- Haversine calculations.
- SQL statements.
- Direct native platform implementation.
- Retry loops.
- Supabase service-role credentials.
- Recording implementation details.

### Domain

Pure business rules and use cases, for example:

- `StartWorkSession`
- `EndWorkSession`
- `RecordLocationSample`
- `EvaluateGeofence`
- `AcknowledgeGeofenceAlert`
- `ResolveGeofenceAlert`
- `GetEmployeeDailyRoute`
- `CreateCallLog`
- `ScheduleCallFollowUp`
- `CompleteCallFollowUp`

### Data

Repository implementations, Drift DAOs, Supabase data sources, serialization, synchronization and conflict handling.

### Platform services

Android-specific services behind interfaces:

- Location permission coordinator.
- Background/foreground location service.
- Device state monitor.
- Native dialer launcher.
- Optional call-log reader, only where allowed and available.
- Audio recorder for user-initiated voice memos.
- Optional VoIP SDK adapter.

## 4.3 Suggested folder structure

Adapt naming to the repository's established conventions.

```text
lib/
├── core/
│   ├── permissions/
│   ├── platform/
│   ├── sync/
│   ├── database/
│   ├── navigation/
│   ├── security/
│   └── widgets/
│
├── features/
│   ├── work_sessions/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   ├── employee_tracking/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   ├── geofencing/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   ├── location_analytics/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   ├── call_centre/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   ├── call_analytics/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   │
│   └── followups/
│       ├── data/
│       ├── domain/
│       └── presentation/
│
└── shared/
    ├── models/
    ├── repositories/
    └── utilities/
```

## 4.4 Repository contracts

Use interfaces so the UI and domain do not care whether data is local or remote.

Example contracts:

```dart
abstract interface class WorkSessionRepository {
  Future<WorkSession?> getActiveSession(int employeeId);
  Future<WorkSession> startSession(StartSessionInput input);
  Future<WorkSession> endSession(EndSessionInput input);
  Stream<WorkSession?> watchActiveSession(int employeeId);
}

abstract interface class LocationRepository {
  Future<void> saveLocationSample(LocationSample sample);
  Stream<List<LocationSample>> watchPendingSamples();
  Future<void> markSamplesSynced(List<String> clientIds);
  Future<List<LocationSample>> getDailyRoute(
    int employeeId,
    DateTime workDate,
  );
}

abstract interface class GeofenceRepository {
  Future<List<GeofenceZone>> getAssignedZones(int employeeId);
  Future<void> saveGeofenceEvent(GeofenceEvent event);
  Stream<List<GeofenceAlert>> watchOpenAlerts();
}

abstract interface class CallRepository {
  Future<void> saveCallLog(CallLogEntry entry);
  Future<List<CallLogEntry>> getEmployeeCalls(int employeeId);
  Future<void> scheduleFollowUp(CallFollowUp followUp);
}
```

The exact signatures should be reconciled with existing models and code style.

---

# 5. Feature A — Work sessions, GPS tracking and geofencing

# 5.1 Work-session lifecycle

The work session is the parent record for a field employee's shift.

### Start session flow

1. Employee opens the employee home screen.
2. App loads the authenticated employee and role configuration.
3. App checks whether location tracking is required.
4. If not required, show the normal work-start experience without GPS gating.
5. If required, explain tracking and check location services and permission status.
6. Request foreground location permission.
7. Request background location permission through the correct Android permission flow if background tracking is required.
8. Explain the persistent notification and tracking behavior.
9. Obtain an initial fix with timestamp and accuracy.
10. Create a locally persisted session with a client-generated UUID.
11. Queue the session-start record for synchronization.
12. Start the Android foreground location service.
13. Show active shift and tracking state.
14. Sync the session and initial location when online.

### If initial GPS cannot be obtained

- Show a clear status and retry option.
- Do not wait indefinitely.
- Business policy decides whether the employee may start a session with `location_status = unavailable`.
- If GPS is a strict operational requirement, prevent the shift from starting only after a reasonable timeout and clear explanation.
- Never invent coordinates or reuse an old fix as a new fix.

### End session flow

1. Employee taps **End Shift**.
2. Show confirmation and the last recorded location time.
3. Attempt a final location fix with a bounded timeout.
4. Persist the session end event locally.
5. Mark the session as ended locally.
6. Stop the location service.
7. Queue unsynchronized pings and session update.
8. Sync when connectivity is available.
9. Show a clear completed state.

### Session recovery

On app launch:
- Query local Drift for an active session.
- Query/reconcile server session state.
- If both agree, restore tracking state.
- If local session is active but server state is unknown/offline, retain it and retry.
- If the server says ended, stop tracking and reconcile local state.
- If conflicting active sessions exist, flag for reconciliation rather than silently selecting an arbitrary session.

## 5.2 GPS tracking behavior

### Capture strategy

The original proposal suggests every 2–5 minutes or every 50–100 meters. Treat these as configurable starting values, not hard guarantees.

Recommended configurable profile:

| Setting | Initial proposal | Notes |
|---|---:|---|
| Moving interval | 2–5 minutes | Tune after real device/battery tests |
| Distance filter | 50–100 metres | Platform may deliver updates differently |
| Stationary interval | 10–15 minutes | Reduce battery usage |
| Event capture | On defined business events | Login, visit, delivery, checkout, logout |
| Accuracy target | Configurable | Store actual accuracy; do not discard useful samples blindly |

Create a `LocationTrackingPolicy` by employee role or workspace. Store configuration centrally and cache it locally.

### Location sample fields

Each sample should include:

- `client_id` UUID.
- `workspace_id`.
- `employee_id`.
- `work_session_id`.
- `latitude`.
- `longitude`.
- `accuracy_m`.
- `altitude_m` if available.
- `speed_mps` if available.
- `heading_deg` if available.
- `battery_pct` if available and permitted.
- `provider` or source metadata where available.
- `event_type`.
- `recorded_at_device`.
- `received_at_server`.
- `work_date` based on the business timezone.
- `sync_status` locally.
- `zone_id` and geofence result when evaluated.

Do not treat device time as perfectly trustworthy. Store both device-recorded time and server-received time.

### Event types

Use a controlled enum or database constraint, not arbitrary strings:

- `session_start`
- `periodic_ping`
- `distance_ping`
- `site_visit`
- `delivery`
- `pos_checkout`
- `geofence_enter`
- `geofence_exit`
- `session_end`
- `manual_refresh`

### Battery and platform behavior

- Android foreground service must show a persistent notification while location tracking is active.
- Handle notification permission behavior on Android versions that require it.
- Handle permission downgrade, GPS disabled, app process death, reboot and battery optimization.
- Provide a diagnostics panel showing last sample, last sync, permission state and service state.
- Do not claim tracking is active merely because a session is active.
- Show `tracking_paused`, `permission_missing`, `gps_disabled`, `service_interrupted`, `offline` or `stale` states as appropriate.
- Test target OEM devices (including aggressive battery-management devices) in the actual field environment.

A force-stopped app, powered-off phone or revoked permission can prevent tracking. The app must report the gap; it cannot guarantee recovery of locations that were never captured.

## 5.3 Offline-first location synchronization

### Local-first write

1. Location provider emits a sample.
2. Validate latitude/longitude and accuracy.
3. Attach active session ID and employee/workspace identity from trusted app state.
4. Generate `client_id`.
5. Evaluate locally cached zone rules if available.
6. Insert into Drift in a short transaction.
7. Mark `sync_status = pending`.
8. Notify sync coordinator.

### Sync process

1. Check network and authenticated session.
2. Fetch a bounded batch of pending rows.
3. Upload using idempotent `client_id`.
4. Server validates user, employee, workspace and session association.
5. Server accepts or rejects each row with a reason.
6. Mark accepted rows synced.
7. Retry transient errors with exponential backoff and jitter.
8. Keep permanent failures visible for diagnostics.
9. Do not delete local history immediately after upload; retain according to local retention policy.

### Idempotency

Use a unique constraint on `client_id` (or `(workspace_id, client_id)`). Repeated uploads must not create duplicate location records.

### Sync ordering

- Preserve recorded event ordering where possible.
- Use `recorded_at_device` plus server receive time.
- Do not assume all devices have correct clocks.
- Do not overwrite newer server state with an older offline update without a defined conflict rule.

## 5.4 Geofence zone management

### Zone model

Each zone contains:

- ID and workspace.
- Name and description.
- Center latitude/longitude.
- Radius in metres.
- Active/inactive status.
- Optional active time window.
- Optional zone type (`nursery`, `office`, `customer_site`, `field_area`, `other`).
- Created/updated by.
- Created/updated timestamps.

### Employee assignment

Allow:
- One or more assigned zones.
- A primary zone for display/reporting.
- Effective-from/effective-to dates.
- Active assignment status.
- Assignment audit trail.

Do not assume every employee has only one valid zone.

### Zone editor screen

Admin flow:
1. Open **Settings → Employee Operations → Geofence Zones**.
2. View zones in a list and map.
3. Tap **Create Zone**.
4. Search/select a location or move the map pin.
5. Enter zone name, type and radius.
6. Set optional active hours.
7. Preview the circle.
8. Save.
9. Assign employees.
10. View assignment history.

Validation:
- Latitude between -90 and 90.
- Longitude between -180 and 180.
- Radius greater than zero and within configured business limits.
- Warn on overlapping zones.
- Do not silently merge overlapping zones.

## 5.5 Geofence calculation and anti-jitter logic

Use Haversine distance between sample and zone centre.

```text
distance_m = haversine(
  sample.latitude,
  sample.longitude,
  zone.center_latitude,
  zone.center_longitude
)
```

GPS accuracy is an uncertainty estimate. A conservative initial classification:

- **Definitely inside:** `distance_m + accuracy_m <= radius_m`
- **Definitely outside:** `distance_m - accuracy_m > radius_m`
- **Uncertain boundary:** neither condition is true

This is more informative than forcing every noisy sample into inside/outside.

### Transition state machine

Maintain a state per employee/session/zone:

- `unknown`
- `inside`
- `outside_pending`
- `outside`
- `inside_pending`
- `uncertain`

Suggested behavior:
1. A definite outside sample moves `inside` to `outside_pending`.
2. A second qualifying outside sample, separated by a configurable minimum interval, confirms `outside`.
3. A very large breach may trigger an immediate caution if policy permits.
4. A definite inside sample moves `outside` to `inside_pending`.
5. A second qualifying inside sample confirms return.
6. Uncertain samples do not automatically flip the state.
7. Missing/stale samples do not count as inside.

The original proposal's “two outside pings or one ping more than radius + 100m” can be a starting policy, but the threshold must account for GPS accuracy and business context.

### Multiple zones

An employee may be inside any assigned allowed zone. Evaluate each assigned zone and derive:
- `inside_allowed_zone`
- `outside_all_allowed_zones`
- `uncertain`
- `no_active_assignment`

Do not raise an outside alert merely because the employee left the primary zone if another assigned zone is valid.

### Alert lifecycle

- One open alert per employee/session/zone/breach episode.
- Do not create an alert on every ping.
- `open` → `acknowledged` → `resolved`.
- A return inside may set `returned_at`, but do not automatically erase the admin's review responsibility.
- Admin resolution requires optional/required note based on policy.
- Repeated breach after resolution creates a new episode.
- Record alert creation, acknowledgement and resolution actor/timestamps.

## 5.6 Location status definitions

Admin map must use explicit states:

| Status | Meaning |
|---|---|
| Inside zone | Recent accurate sample confirms inside an assigned allowed zone |
| Outside zone | Breach confirmed by transition policy |
| Uncertain | GPS accuracy overlaps zone boundary |
| Stale | No fresh sample within configured freshness window |
| Offline | Device has no confirmed recent connectivity/sync |
| Tracking paused | Active session exists but tracking is paused |
| Logged out | No active work session |
| Permission missing | Required permission is not granted |
| GPS disabled | Device location service is disabled |

A grey pin must not ambiguously mean both offline and logged out. Use separate labels/filters and clear legends.

---

# 6. Feature A screens — Detailed behavior

## 6.1 Employee home / shift card

**Purpose:** Make shift and tracking state obvious.

Components:
- Employee name and role.
- Current date and shift status.
- Start Shift / End Shift action.
- Tracking state chip.
- Last location time.
- Last sync time.
- GPS permission/service status.
- Assigned zone name(s), if applicable.
- Pending offline item count.
- Help/diagnostics link.

States:
- Not started.
- Permission required.
- GPS disabled.
- Starting.
- Active and tracking.
- Active but offline.
- Active but tracking interrupted.
- Ending.
- Ended.

Actions:
- Start shift.
- End shift.
- Retry permission/location.
- Open tracking diagnostics.

## 6.2 Location permission explanation screen

Before Android permission dialogs, explain:
- Why Darvi collects location.
- When collection starts and stops.
- Whether background collection is required during a shift.
- What admins can view.
- How the employee can stop/end tracking.
- What happens if permission is denied.

Provide links to the relevant business privacy notice. Do not use a deceptive permission prompt.

## 6.3 Tracking diagnostics screen

Show:
- Location services enabled/disabled.
- Foreground permission.
- Background permission, if required.
- Notification permission/state.
- Foreground service state.
- Last GPS fix and accuracy.
- Last local write.
- Last successful sync.
- Pending sync count.
- Last error and retry action.

This screen is essential for field support.

## 6.4 Admin live staff map

Route: `/locations/live` (adapt to current router).

Layout:
- Map as primary area.
- Employee list/side panel.
- Search by employee.
- Filters: role, zone, status, team.
- Legend.
- Last updated timestamp.
- Open caution count.
- Map refresh/fit-all action.

Employee marker tap:
- Employee name and photo/avatar.
- Role.
- Session start time.
- Current location status.
- Last reported timestamp.
- Accuracy.
- Assigned zone.
- Distance to relevant zone boundary.
- Last sync time.
- Actions: view route, call employee, view profile.

Do not label an old pin “Live”. Use “Last reported”.

## 6.5 Admin caution panel

Route: `/locations/alerts`.

Alert row:
- Employee.
- Zone.
- Trigger time.
- Distance outside boundary, if confidently computed.
- Accuracy.
- Last update.
- Alert status.
- Assigned supervisor.

Actions:
- View map.
- Acknowledge.
- Resolve with note.
- Contact employee.

The alert panel should subscribe to Realtime but also support refresh/reload. Realtime is a notification channel, not the only source of truth.

## 6.6 Employee day route screen

Route: `/locations/employee/:employeeId?date=YYYY-MM-DD`.

Components:
- Employee/date selector.
- Map with route polyline.
- Start/end markers.
- Geofence circles.
- Event markers.
- Chronological event timeline.
- Sample list with timestamp and accuracy.
- Data quality indicator.

Timeline example:

```text
09:02  Shift started
09:04  First location sample
11:15  Site visit recorded
13:40  Outside-zone caution confirmed
14:05  Returned to assigned zone
18:05  Shift ended
```

Analytics:
- Total recorded samples.
- First/last recorded location.
- Approximate travelled distance.
- Time inside/outside/uncertain.
- Alert count.
- Tracking gaps.
- Site visit count.

Important calculations:
- Route distance is the sum of consecutive accepted sample-to-sample distances, with outlier filtering.
- It is an estimate, not odometer distance.
- Time inside/outside is estimated between samples. Show the methodology and uncertainty.
- Do not count a long tracking gap as continuously inside or outside.
- Exclude impossible jumps and low-quality samples from distance totals, but retain raw records for audit.

## 6.7 Geofence zone list/editor

Screens:
- Zone list.
- Zone detail.
- Create/edit zone map.
- Employee assignment screen.
- Assignment history.

Zone list filters:
- Active/inactive.
- Type.
- Workspace.
- Assigned employee count.

## 6.8 Employee visit check-in screen

Optional but recommended extension:
- Select customer/site or scan a QR code if available.
- Capture current location.
- Record check-in time.
- Add visit purpose and notes.
- Attach photo if required.
- Capture check-out.
- Link to active work session.

A GPS location near a customer site is not by itself proof that a meaningful visit occurred. A visit should be an explicit business event.

---

# 7. Feature B — Employee Call Centre and communication

# 7.1 Important technical distinction

Private business deployment changes distribution and operational control, but it does **not** remove Android's restrictions on protected telephony data or cellular audio capture.

There are two different calling modes:

### A. Cellular/SIM call hand-off

Darvi opens the device's native dialer or call action. The phone's cellular subsystem handles the call.

Possible app features:
- Store that the employee initiated a call from a Darvi contact.
- Store the intended number/contact.
- Ask employee to record the outcome after returning to Darvi.
- Record a manual note or voice memo.
- Optionally import call metadata on supported devices/builds if the required access is legitimately available.

Limitations:
- A `tel:` hand-off does not mean Darvi controls the call.
- The app may not reliably know when the call was answered or ended.
- CallLog access is sensitive and varies by Android version/device and deployment configuration.
- `READ_CALL_LOG`, `READ_PHONE_STATE` and related permissions must be tested on the actual devices and Android build.
- Do not assume a privately installed app can obtain privileged/system-only permissions.
- Do not promise automatic cellular call audio recording.

### B. VoIP call

Darvi owns or integrates the in-app call experience using a VoIP provider/SDK and appropriate backend.

Possible capabilities:
- App-controlled call lifecycle events.
- Incoming call routing.
- Reliable call status events from the provider.
- Server-side recording where supported and configured.
- Recording access controls and audit.

Requires:
- Provider account and credentials.
- Backend token issuance.
- Signaling/call routing.
- Network and audio permission handling.
- PSTN/SIP bridge if calling ordinary phone numbers.
- Pricing, number provisioning and regulatory/consent review.
- Provider webhook verification.
- Recording retention and access controls.

**Recommendation:** Build the unified call UI and business logging first. Start with cellular dialer hand-off plus manual outcome. Add VoIP only when the business is ready to operate and pay for the telephony infrastructure.

# 7.2 Call Centre data model

A call record should distinguish:
- `call_source`: `darvi_initiated`, `imported_call_log`, `voip_provider`, `manual`.
- `call_mode`: `cellular`, `voip`, `unknown`.
- `metadata_confidence`: `provider_confirmed`, `device_reported`, `employee_entered`.
- `started_at`, `answered_at`, `ended_at`.
- `ring_duration_seconds`, `talk_duration_seconds`.
- `status`: `initiated`, `ringing`, `answered`, `completed`, `missed`, `rejected`, `failed`, `unknown`.
- `direction`: `outgoing`, `incoming`, `missed`.
- Contact/customer/lead association.
- Employee and workspace.
- Outcome and notes.
- Optional recording asset ID.
- Sync metadata.

Do not store a fake duration of zero as if it were a verified call duration. Use nullable fields and data provenance.

# 7.3 Employee call workflow

1. Employee opens Call Centre.
2. App loads workspace CRM customers/leads and permitted custom contacts.
3. Employee searches by name, phone or category.
4. Employee opens a contact profile.
5. Employee taps Call.
6. App creates a `call_attempt` record before handing off to the dialer.
7. App launches native dialer/call action.
8. When employee returns, show a post-call logging prompt.
9. Employee selects outcome and adds notes.
10. If a follow-up is needed, employee schedules date/time and reminder.
11. Call record and follow-up are saved locally and synchronized.
12. Admin analytics update when server data arrives.

If the app cannot verify whether a call actually connected, label it as an initiated call attempt, not a completed call.

# 7.4 Contact synchronization

Contact sources:
- Existing Darvi customers.
- Existing leads, if that table exists.
- Suppliers, if present in the current schema.
- Staff directory, subject to permissions.
- Custom contacts created in Darvi.

Do not silently upload the employee's personal phone contacts. If device contact import is ever introduced, make it an explicit user-initiated import with a clear selection and privacy explanation.

Deduplication:
- Normalize phone numbers to E.164 where possible.
- Preserve original display number.
- Match by workspace plus normalized number.
- Do not merge two customer records automatically based only on a shared phone number; present a possible duplicate for review.

# 7.5 Post-call outcome values

Suggested configurable outcomes:
- `interested`
- `follow_up_required`
- `order_confirmed`
- `not_reachable`
- `callback_requested`
- `not_interested`
- `wrong_number`
- `other`

Use a lookup/config table if admins need to customize outcomes. Do not hardcode business-specific outcomes in many screens.

# 7.6 Follow-up workflow

Follow-up fields:
- ID.
- Workspace.
- Employee owner.
- Call ID.
- Contact/customer/lead.
- Due date/time.
- Timezone.
- Reminder status.
- Notes.
- Completion status.
- Completed by/time.
- Created/updated timestamps.

Rules:
- Follow-up can exist even if the call metadata is incomplete.
- Employee sees due and overdue follow-ups.
- Admin can filter by employee and status.
- Reassignment must be audited.
- Notifications should be local or server-triggered based on the existing notification architecture.

# 7.7 Voice memo vs call recording

These must be separate concepts in the UI and database.

**Voice memo**
- Employee manually records a note after a call.
- It is not the customer's call audio.
- UI must label it “Voice memo”.
- Upload to private storage if enabled.

**VoIP call recording**
- Recorded through the VoIP media provider/bridge where supported.
- Consent/notice and applicable legal requirements must be addressed.
- Recording metadata comes from the provider.
- Store the recording in private storage.
- Access must be authorized and audited.

Do not label a voice memo as a call recording.

---

# 8. Feature B screens — Detailed behavior

## 8.1 Call Centre home

Route: `/call-centre`.

Tabs:
- Contacts.
- Recent activity.
- Follow-ups.
- My performance (optional).

Header:
- Search field.
- Add contact action.
- Quick dial action.
- Today's calls count.
- Due follow-up count.

Contact row:
- Name.
- Category (farmer/customer/lead/supplier/staff).
- Phone.
- Last interaction.
- Pending follow-up indicator.
- Call action.
- Open profile action.

## 8.2 Contact details screen

Show:
- Name and phone.
- Customer/lead relationship.
- Tags/category.
- Address/notes where available.
- Previous Darvi orders or customer context if existing data supports it.
- Recent call timeline.
- Open follow-ups.
- Call button.
- Add note.
- Edit contact, subject to permission.

## 8.3 Dialer screen

Components:
- Number input.
- Keypad.
- Matched contact suggestion.
- Call mode indicator (cellular or VoIP if configured).
- Clear warning if call will be handed to native dialer.
- Call button.

Do not display an in-app active-call timer for cellular calls unless the app has a trustworthy event source. For dialer hand-off, show “Call opened in phone app” and prompt for post-call logging when the employee returns.

## 8.4 Post-call disposition sheet

Show:
- Contact/number.
- Call source and metadata confidence.
- Available duration only if verified.
- Outcome selector.
- Notes.
- Follow-up toggle.
- Follow-up date/time.
- Save action.
- Optional voice memo action.

If the user cancels the sheet, keep the call attempt as an incomplete draft rather than silently discarding it.

## 8.5 My call history

Filters:
- Date.
- Direction.
- Outcome.
- Contact.
- Call source.

Rows:
- Contact/number.
- Date/time.
- Direction.
- Duration with source label.
- Outcome.
- Follow-up status.
- Recording/voice memo indicator.

## 8.6 My follow-ups

Sections:
- Due today.
- Upcoming.
- Overdue.
- Completed.

Actions:
- Complete.
- Reschedule.
- Add note.
- Open contact.
- Call contact.

## 8.7 Admin call tracker

Route: `/call-tracker`.

KPI cards:
- Logged call attempts.
- Provider-confirmed completed calls.
- Incoming/outgoing/missed where reliable.
- Verified talk time.
- Follow-ups due.
- Overdue follow-ups.
- VoIP recordings available.

Do not combine unverified call attempts and verified connected calls into a misleading “total completed calls” metric.

Table columns:
- Date/time.
- Employee.
- Contact/number (masked based on role).
- Direction.
- Source.
- Status.
- Duration and confidence.
- Outcome.
- Follow-up status.
- Recording/voice memo.

Filters:
- Employee.
- Date range.
- Direction.
- Outcome.
- Call source.
- Status.
- Customer/lead.
- Follow-up status.

## 8.8 Recording playback screen

- Use authenticated access to a private object.
- Generate a short-lived signed URL only after authorization.
- Do not expose permanent public object URLs.
- Log playback/download access.
- Show recording type: VoIP call recording or employee voice memo.
- Show duration and recorded timestamp.
- Handle expired URL and unavailable object states.
- Apply retention policy and deletion workflow.

---

# 9. Database design — Proposed schema

The schema below is a design baseline, not a blind migration script. Before applying it, inspect the actual existing Darvi tables, primary key types, workspace model, employee relationships, naming conventions and migration history.

## 9.1 Schema corrections to the original proposal

Original issues to correct:
1. `BIGSERIAL` IDs alone are unsuitable as offline-created identifiers unless a separate client UUID is used.
2. Workspace foreign-key consistency is not enforced by simple independent foreign keys.
3. No work-session parent record exists.
4. Location samples are not tied to a session.
5. No reliable client idempotency key exists.
6. No server receive timestamp is separated from device-recorded timestamp.
7. `work_date DEFAULT CURRENT_DATE` can be wrong for delayed offline uploads and timezone boundaries.
8. Free-form status/event strings need constraints or enums.
9. Alert uniqueness/episode logic is not defined.
10. Call metadata provenance is not defined.
11. Call recording and voice memo are conflated.
12. Follow-up tasks are missing.
13. Audit trail is missing.
14. RLS and storage policies are not specified.
15. Retention and data deletion policy are missing.

## 9.2 Recommended tables

### A. `employee_work_sessions`

Purpose: parent record for each employee shift.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id` (match actual workspace key type)
- `employee_id` (match actual employee key type)
- `client_id UUID UNIQUE NOT NULL`
- `status` (`active`, `ended`, `voided`, `needs_review`)
- `started_at_device TIMESTAMPTZ`
- `started_at_server TIMESTAMPTZ`
- `ended_at_device TIMESTAMPTZ`
- `ended_at_server TIMESTAMPTZ`
- `start_latitude`, `start_longitude`
- `end_latitude`, `end_longitude`
- `start_accuracy_m`, `end_accuracy_m`
- `tracking_required BOOLEAN`
- `tracking_state`
- `work_date DATE`
- `created_at`, `updated_at`

### B. `geofence_zones`

Purpose: workspace-defined zones.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `name`
- `description`
- `zone_type`
- `center_lat`
- `center_lng`
- `radius_meters`
- `active_start_time`
- `active_end_time`
- `timezone`
- `is_active`
- `created_by`
- `updated_by`
- `created_at`
- `updated_at`

### C. `employee_geofence_assignments`

Purpose: effective-dated employee-to-zone mapping.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `employee_id`
- `zone_id`
- `is_primary`
- `effective_from`
- `effective_to`
- `is_active`
- `assigned_by`
- `created_at`
- `updated_at`

### D. `employee_locations`

Purpose: raw location samples.

Suggested columns:
- `id UUID PRIMARY KEY`
- `client_id UUID NOT NULL`
- `workspace_id`
- `employee_id`
- `work_session_id`
- `work_date`
- `latitude`
- `longitude`
- `accuracy_m`
- `altitude_m`
- `speed_mps`
- `heading_deg`
- `battery_pct`
- `event_type`
- `recorded_at_device`
- `received_at_server DEFAULT NOW()`
- `zone_evaluation_state`
- `zone_id`
- `distance_from_zone_m`
- `created_at`

Constraints/indexes:
- Unique `(workspace_id, client_id)`.
- Index `(workspace_id, employee_id, work_date, recorded_at_device)`.
- Index `(workspace_id, work_session_id, recorded_at_device)`.
- Validate coordinate ranges and non-negative accuracy.
- Consider PostGIS only if spatial query volume/complexity justifies it; Haversine is sufficient for an initial modest deployment.

### E. `employee_geofence_events`

Purpose: record confirmed state transitions separately from raw samples.

Suggested columns:
- `id UUID PRIMARY KEY`
- `client_id UUID`
- `workspace_id`
- `employee_id`
- `work_session_id`
- `zone_id`
- `event_type` (`enter`, `exit`, `uncertain`, `assignment_changed`)
- `latitude`
- `longitude`
- `accuracy_m`
- `distance_m`
- `occurred_at_device`
- `received_at_server`
- `created_at`

### F. `employee_geofence_alerts`

Purpose: admin caution episode.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `employee_id`
- `work_session_id`
- `zone_id`
- `event_id`
- `alert_type`
- `status` (`open`, `acknowledged`, `resolved`)
- `triggered_at`
- `acknowledged_at`
- `acknowledged_by`
- `returned_at`
- `resolved_at`
- `resolved_by`
- `admin_note`
- `created_at`
- `updated_at`

### G. `call_contacts`

Purpose: Darvi-managed call contacts.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `name`
- `phone_original`
- `phone_normalized`
- `contact_type`
- `customer_id`
- `lead_id`
- `supplier_id` if such a table exists
- `notes`
- `created_by_employee_id`
- `created_at`
- `updated_at`
- `archived_at`

### H. `call_logs`

Purpose: business communication record.

Suggested columns:
- `id UUID PRIMARY KEY`
- `client_id UUID`
- `workspace_id`
- `employee_id`
- `work_session_id`
- `contact_id`
- `customer_id`
- `lead_id`
- `phone_number`
- `contact_name_snapshot`
- `direction`
- `call_mode`
- `call_source`
- `metadata_confidence`
- `status`
- `started_at`
- `answered_at`
- `ended_at`
- `ring_duration_seconds`
- `talk_duration_seconds`
- `outcome`
- `notes`
- `provider_call_id`
- `created_at`
- `updated_at`

### I. `call_media_assets`

Purpose: separate media metadata from the call record.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `call_id`
- `media_type` (`voip_recording`, `employee_voice_memo`)
- `storage_bucket`
- `storage_path`
- `duration_seconds`
- `mime_type`
- `file_size_bytes`
- `recorded_at`
- `uploaded_at`
- `uploaded_by`
- `retention_until`
- `created_at`

### J. `employee_call_followups`

Purpose: follow-up task.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `call_id`
- `contact_id`
- `customer_id`
- `lead_id`
- `assigned_employee_id`
- `created_by_employee_id`
- `due_at`
- `timezone`
- `status` (`open`, `completed`, `cancelled`)
- `notes`
- `completed_at`
- `completed_by`
- `created_at`
- `updated_at`

### K. `employee_operation_audit`

Purpose: audit sensitive administrative actions.

Suggested columns:
- `id UUID PRIMARY KEY`
- `workspace_id`
- `actor_user_id`
- `actor_employee_id`
- `action`
- `entity_type`
- `entity_id`
- `reason`
- `metadata JSONB`
- `created_at`

Use the existing audit table if Darvi already has one.

## 9.3 Workspace consistency

Every row must be scoped to a workspace. Prefer composite foreign keys where practical, for example:
- Parent tables have unique `(workspace_id, id)`.
- Child tables reference `(workspace_id, parent_id)`.
- RLS checks the authenticated user's workspace membership.

This prevents a record in one workspace from referencing a parent in another workspace.

## 9.4 Data types and key compatibility

The original SQL assumes `employees.id`, `customers.id` and `leads.id` are BIGINT. Verify this. Do not mix UUID and BIGINT relationships accidentally.

If the existing app uses BIGINT primary keys:
- Keep existing IDs for existing entities.
- Use UUID `client_id` for offline idempotency.
- Use UUID for new entities only if repository conventions and relationships support it.
- Migrate carefully; do not change established primary key types casually.

## 9.5 Retention and privacy

Define business retention before production:
- Location sample retention period.
- Geofence alert retention.
- Call metadata retention.
- Recording/voice memo retention.
- Employee access after employment ends.
- Export and deletion process.
- Legal hold process where applicable.

Location and call data are sensitive employee/customer data. Restrict collection to a stated business purpose and active policy window.

---

# 10. Supabase security and synchronization

## 10.1 RLS baseline

Enable RLS on every employee, location, geofence, call, media and follow-up table.

Policy intent:
- Employee reads own sessions, location records, calls and follow-ups.
- Supervisor reads assigned team scope only.
- Admin reads workspace scope only.
- Only authorized roles create/update zones and assignments.
- Employees cannot change their own workspace or employee identity fields.
- Client cannot set `acknowledged_by`, `resolved_by` or other admin actor fields arbitrarily.
- Sensitive transitions should be performed through a trusted database function or backend operation that verifies authorization.

Do not copy example policies blindly. Derive the policy from the actual Supabase Auth ↔ employee ↔ workspace relationship.

## 10.2 Realtime

Enable Realtime for appropriate tables:
- `employee_locations` only if live map volume is manageable.
- `employee_geofence_alerts`.
- `employee_work_sessions`.
- `call_logs` or a summarized view where useful.
- `employee_call_followups`.

Best practice:
- Realtime notifies the UI of changes.
- The UI fetches authorized current records.
- Reconnect triggers a refresh.
- Periodic refresh handles missed events.
- Do not depend on Realtime as a durable message queue.

For high-frequency location pings, consider a latest-location table/view or server-side aggregation rather than broadcasting every raw ping to every admin client.

## 10.3 Storage

Use private buckets:
- `call-media`
- Optional `employee-visit-media`

Object path example:

```text
{workspace_id}/{employee_id}/{call_id}/{asset_id}.m4a
```

Storage policies must check workspace membership and `employee.recordings.play` or equivalent permission.

Use signed URLs with short expiry. Never store a permanent public URL as the authorization mechanism.

## 10.4 Sync engine

Reuse Darvi's existing Supabase sync engine if one exists.

Add:
- Idempotent client IDs.
- Bounded batches.
- Retry/backoff.
- Error classification.
- Dead-letter/permanent-failure state.
- Last successful sync time.
- Per-feature sync status.
- Network reconnect trigger.
- App-resume trigger.
- Manual retry diagnostics.

Do not create a second unrelated sync framework just for these features.

---

# 11. Android implementation details

## 11.1 Internal distribution

Since the application is for Darvi's own business use:
- Distribute through a controlled private channel (managed devices, private MDM, secured APK distribution or another approved internal method).
- Sign production builds consistently.
- Control version rollout and rollback.
- Maintain a device inventory.
- Keep a documented permission/setup process for employees.
- Protect APK download and update endpoints.
- Do not assume private distribution grants privileged Android permissions.

## 11.2 Location permissions and services

Implement permission handling by Android version and device state.

Potential permissions, subject to target SDK and actual implementation:
- `ACCESS_COARSE_LOCATION`
- `ACCESS_FINE_LOCATION`
- `ACCESS_BACKGROUND_LOCATION` where truly required
- `FOREGROUND_SERVICE`
- `FOREGROUND_SERVICE_LOCATION` on relevant Android versions
- `POST_NOTIFICATIONS` where applicable

Do not add microphone foreground-service permission unless a feature genuinely uses a microphone foreground service and the target Android version requires it.

Request permissions in context:
1. Explain.
2. Request foreground permission.
3. Explain why background permission is required.
4. Request background permission through the supported OS flow.
5. Handle denial and “don't ask again” paths.
6. Provide a button to open app settings.

## 11.3 Battery optimization

- Provide clear instructions for supported device brands.
- Do not force users through unexplained settings.
- Test with battery optimization enabled and disabled.
- Record service interruption diagnostics.
- Do not claim the app can override all manufacturer restrictions.

## 11.4 Call permissions and native integration

Only add permissions needed for a tested, legitimate use case.

Possible Android permissions/APIs may include:
- `CALL_PHONE` if directly placing calls rather than opening the dialer.
- `READ_CALL_LOG` only if the app's distribution/use and Android policy/device configuration permit it.
- `READ_PHONE_STATE` only for a defined feature and if needed.
- `RECORD_AUDIO` for user-initiated voice memos or VoIP audio, not as a promise of cellular call recording.

Use `url_launcher`/native dialer hand-off for the first cellular calling release. Add a MethodChannel only after proving a specific supported device/API use case.

---

# 12. Analytics definitions

Define metrics before implementing KPI cards.

## 12.1 Attendance metrics

- Shift start time.
- Shift end time.
- Total elapsed shift duration.
- Time with tracking active.
- Tracking gap duration.
- Late arrival only if an official shift schedule exists.
- Early departure only if an official shift schedule exists.

Do not infer attendance solely from the first GPS ping.

## 12.2 Location metrics

- Recorded route distance: sum of accepted consecutive sample distances.
- Time inside zone: estimated only between qualifying samples.
- Time outside zone: estimated only between qualifying samples.
- Tracking coverage: duration with valid recent samples divided by expected tracking window.
- Caution count: number of distinct breach episodes, not number of outside pings.
- Last known location age.

Show `estimated` where the metric is inferred.

## 12.3 Call metrics

Separate:
- Call attempts.
- Provider-confirmed connected calls.
- Device-reported calls.
- Manually logged interactions.
- Verified talk duration.
- Unverified duration.
- Follow-ups due/overdue.
- Outcomes.
- Conversion only when linked to an actual order/lead state transition.

Do not rank employees solely by call count or raw talk time. Use metrics as operational context, not a complete performance judgment.

---

# 13. Navigation and screen map

Suggested navigation placement, subject to the existing Darvi navigation system:

```text
Employee App
├── Home
│   ├── Shift Card
│   └── Tracking Diagnostics
├── Call Centre
│   ├── Contacts
│   ├── Contact Details
│   ├── Dialer
│   ├── Post-call Outcome
│   ├── My Call History
│   └── My Follow-ups
└── Profile
    └── Permissions / Privacy Information

Admin
├── Employee Operations
│   ├── Live Staff Map
│   ├── Location Alerts
│   ├── Day-wise Route
│   ├── Work Sessions
│   ├── Geofence Zones
│   └── Zone Assignments
├── Communication
│   ├── Call Tracker
│   ├── Follow-up Dashboard
│   ├── Contacts
│   └── Media Review (authorized users only)
└── Settings
    ├── Tracking Policies
    ├── Call Outcomes
    ├── Retention Settings
    └── Permissions / Roles
```

---

# 14. Phased implementation plan

Each phase is a deliverable with code, tests and acceptance criteria. Do not mark a phase complete merely because the screen renders.

## Phase 0 — Repository and architecture audit

### Tasks
- Inspect current app structure and navigation.
- Inspect employee authentication/PIN login.
- Inspect employee, role and workspace tables.
- Inspect Drift database version and migration patterns.
- Inspect Supabase repositories and sync engine.
- Inspect current RBAC implementation and RLS.
- Inspect Android `minSdk`, `targetSdk`, manifest and Gradle setup.
- Inspect existing design system components.
- Inspect existing test conventions.
- Identify whether admin is one app or multiple platform targets.

### Deliverables
- Architecture map.
- Table/key relationship map.
- Permission matrix.
- List of existing services to reuse.
- Migration impact report.
- No production behavior changed.

### Acceptance
- All relevant existing files and schema are identified.
- No duplicate auth, database or sync architecture is proposed without reason.
- A rollback plan exists for schema changes.

## Phase 1 — Database and security foundation

### Tasks
1. Finalize schema against actual existing key types.
2. Create migrations for work sessions, zones, assignments, location samples, events and alerts.
3. Create call contacts, call logs, media assets and follow-ups.
4. Add indexes, constraints and idempotency keys.
5. Add RLS policies and role checks.
6. Configure private storage bucket and policies.
7. Configure Realtime publications.
8. Add audit events.
9. Add Drift tables and migration tests.
10. Add local repositories and serialization.

### Acceptance
- Migrations apply to a clean database.
- Migrations upgrade a copy of the existing schema.
- RLS tests prove cross-workspace isolation.
- Employee cannot read another employee's private data unless role policy permits.
- Duplicate client IDs do not duplicate records.
- Drift migration preserves existing billing/inventory data.

## Phase 2 — Work sessions

### Tasks
- Build start/end session use cases.
- Add local session persistence.
- Add server sync.
- Add active-session recovery.
- Add session state to employee home.
- Add admin session list.
- Add correction/audit workflow for admins.

### Acceptance
- Employee can start and end a session.
- App restart does not create duplicate active sessions.
- Offline start/end events synchronize later.
- Role not requiring tracking can use the app without GPS gate.
- Session timestamps and timezone handling are correct.

## Phase 3 — GPS permission and tracking service

### Tasks
- Implement permission explanation and permission coordinator.
- Implement Android foreground location service.
- Implement tracking policy configuration.
- Implement Drift-first sample writer.
- Implement offline queue and batch sync.
- Implement service recovery and diagnostics.
- Add shift lifecycle integration.
- Add event-based location capture.

### Acceptance
- Active tracking displays a persistent notification.
- Samples persist offline.
- Samples sync once network returns.
- Duplicate uploads are idempotent.
- End shift stops tracking.
- Permission/GPS/service interruptions are visible.
- Physical device tests cover supported Android versions and target OEMs.

## Phase 4 — Geofencing and caution alerts

### Tasks
- Implement Haversine utility and unit tests.
- Implement accuracy-aware inside/outside/uncertain classification.
- Implement transition state machine.
- Implement multi-zone evaluation.
- Implement alert episode deduplication.
- Implement zone management and employee assignment screens.
- Implement acknowledgement/resolution workflow.
- Implement audit events.

### Acceptance
- Boundary jitter does not generate repeated alerts.
- Multiple allowed zones work.
- Uncertain samples do not cause false certainty.
- One breach episode creates one open alert.
- Return and admin resolution are distinct states.
- Zone changes are auditable.

## Phase 5 — Admin location experience

### Tasks
- Live staff map.
- Employee list and filters.
- Marker detail panel.
- Open caution panel.
- Day route map and timeline.
- Session list and detail.
- Location freshness/coverage indicators.
- Route distance and time estimates.
- Realtime subscription plus refresh fallback.

### Acceptance
- Stale data is never presented as live.
- Map updates when new authorized data arrives.
- Reconnect reloads current state.
- Employee/date filters work.
- Route ordering and event markers are correct.
- Estimated metrics are labelled.
- Large route histories are paginated or bounded.

## Phase 6 — Contacts and cellular call hand-off

### Tasks
- Integrate existing customer/lead data.
- Add custom Darvi contacts.
- Add phone normalization and duplicate review.
- Add contact list/detail screens.
- Add dialer hand-off.
- Create call-attempt record before hand-off.
- Add post-call disposition.
- Add manual call notes.
- Add optional employee voice memo.
- Add call history.

### Acceptance
- Employee can call a selected contact using the native dialer.
- App does not claim to control a cellular call.
- Returning to app prompts for outcome.
- Incomplete call attempts remain identifiable.
- Contact changes sync safely.
- Personal contacts are not silently uploaded.

## Phase 7 — Follow-ups and admin call tracker

### Tasks
- Add follow-up CRUD and state transitions.
- Add due/overdue views.
- Add employee reminders.
- Add admin filters and assignment.
- Add call analytics with data provenance.
- Add access-controlled media playback if media exists.
- Add audit logging for sensitive media access.

### Acceptance
- Follow-up due dates and timezone are correct.
- Completed/rescheduled tasks update reliably.
- KPI cards distinguish verified and unverified call data.
- Admin cannot access another workspace's call records.
- Media cannot be accessed through public URLs.

## Phase 8 — VoIP integration (optional separate project)

### Tasks
- Select provider after commercial and technical evaluation.
- Provision business numbers/SIP/PSTN connectivity as required.
- Create trusted backend token endpoint.
- Integrate Flutter SDK.
- Implement incoming call routing and push handling.
- Implement provider webhooks with signature verification.
- Implement call state reconciliation.
- Implement recording configuration and storage.
- Implement consent/notice and retention.
- Implement provider failure and network recovery.

### Acceptance
- Call lifecycle comes from provider events, not a guessed UI timer.
- Provider webhook is authenticated.
- Recording metadata matches provider records.
- Recording access is restricted and audited.
- Billing/cost controls and provider outage behavior are documented.

## Phase 9 — Production hardening and field pilot

### Tasks
- Battery and location accuracy testing.
- Network loss and offline sync testing.
- Android process-kill/reboot/permission-revocation testing.
- Multi-device account testing.
- RLS and storage security testing.
- Data retention and deletion test.
- Large data performance test.
- Admin usability review.
- Employee onboarding guide.
- Internal release/rollback process.

### Acceptance
- No critical cross-workspace access issue.
- No data loss during tested offline/restart scenarios.
- No duplicate sessions/alerts/call logs in tested flows.
- Field tracking limitations are documented.
- Support team can diagnose common permission/sync failures.

---

# 15. Testing strategy

## 15.1 Unit tests

### Location
- Haversine known distances.
- Invalid coordinates.
- Accuracy-aware classification.
- Zone boundary conditions.
- Multiple zone selection.
- State transition and hysteresis.
- Route outlier filtering.
- Distance estimation.

### Work sessions
- Start session.
- Duplicate start prevention.
- End session.
- Offline session transitions.
- Recovery and reconciliation.
- Role without tracking.

### Calls
- Phone normalization.
- Call status transition.
- Duration calculation from trusted timestamps.
- Outcome validation.
- Follow-up due logic.
- Metadata confidence display.

## 15.2 Repository and integration tests

- Drift insert/query.
- Drift migrations.
- Sync idempotency.
- Retry behavior.
- Partial batch failure.
- RLS access matrix.
- Storage authorization.
- Realtime reconnect refresh.
- Workspace isolation.

## 15.3 Physical device tests

Test on the actual employee devices:
- Screen on/off.
- App backgrounded.
- App swiped away.
- OS process killed.
- Device reboot.
- GPS disabled/re-enabled.
- Permission revoked.
- Notification permission denied.
- Battery saver enabled.
- OEM battery management enabled.
- Airplane mode/network loss.
- SIM call hand-off.
- Supported CallLog behavior if used.
- Voice memo permission and upload.

A test on an emulator is not sufficient for background GPS or telephony acceptance.

---

# 16. Operational configuration

Provide an admin configuration surface or controlled configuration records.

Suggested settings:
- Which employee roles require tracking.
- Tracking interval while moving.
- Tracking interval while stationary.
- Distance filter.
- Maximum accepted GPS accuracy for particular analytics.
- Location freshness thresholds.
- Geofence hysteresis count and interval.
- Large-breach threshold.
- Shift hours/timezone.
- Whether shift may start without a GPS fix.
- Whether employees can pause tracking and under what policy.
- Location retention.
- Call outcome values.
- Follow-up reminder behavior.
- Media retention.
- VoIP enabled/disabled.

All settings need validation, audit history and safe defaults.

---

# 17. Performance and scaling considerations

- Do not download all historical GPS pings to the admin map.
- Fetch latest location per employee for live map.
- Paginate day route samples.
- Use date/workspace/employee indexes.
- Consider time-based partitioning only when actual data volume justifies it.
- Avoid broadcasting every high-frequency ping to all clients.
- Aggregate analytics server-side for large date ranges.
- Use bounded sync batches.
- Compress/limit media uploads.
- Set maximum recording/voice memo size and duration.
- Clean up expired media according to retention policy.
- Monitor Supabase database, Realtime and Storage usage.

For an initial internal deployment, a well-indexed PostgreSQL design may be enough. Do not introduce PostGIS, queues or a separate microservice before measuring the need.

---

# 18. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Android kills background service | Missing location samples | Foreground service, device testing, diagnostics, honest stale state |
| Employee denies permission | Tracking unavailable | Explain policy, role-based behavior, support workflow |
| GPS drift | False geofence alerts | Accuracy-aware state machine and hysteresis |
| Offline device | Delayed admin visibility | Drift queue, last-sync timestamp, retry/backoff |
| Duplicate uploads | Incorrect routes/metrics | Client UUID and unique constraints |
| Wrong device clock | Incorrect ordering | Device time + server receive time |
| Cross-workspace data access | Severe privacy breach | RLS, composite relationships, security tests |
| CallLog unavailable | Missing cellular metadata | Manual post-call logging; optional verified device support |
| Cellular audio unavailable | No call recording | Do not promise it; optional VoIP recording |
| Realtime disconnect | Stale admin screen | Reconnect refresh and periodic fetch |
| Large location history | Slow maps/queries | Indexing, pagination, aggregation |
| Misleading KPIs | Poor employee decisions | Data provenance and metric definitions |

---

# 19. Definition of done

A feature is not complete until all applicable items pass:

- [ ] Database migration added and tested.
- [ ] Drift schema and migration added.
- [ ] Repository and domain use cases implemented.
- [ ] BLoC/Cubit state and error states implemented.
- [ ] Screen loading, empty, offline, error and success states implemented.
- [ ] RBAC and RLS verified.
- [ ] Sync and retry behavior verified.
- [ ] Unit tests added.
- [ ] Integration tests added.
- [ ] Physical device tests completed where platform-specific.
- [ ] Logs and diagnostics are useful without exposing sensitive data.
- [ ] No secrets embedded in Flutter client.
- [ ] Existing billing, inventory and payroll flows regression-tested.
- [ ] User-facing permission and privacy explanation completed.
- [ ] Documentation and support instructions updated.

---

# 20. Recommended first engineering tasks

Do not start by building the live map or dialer UI.

Start in this exact order:

1. **Audit existing codebase and schema.** Confirm employee IDs, workspace IDs, authentication mapping, Drift version and sync framework.
2. **Create the data model and security matrix.** Finalize work sessions, location samples, zones, alerts, calls and follow-ups.
3. **Implement work sessions.** This becomes the parent lifecycle for tracking.
4. **Implement local GPS persistence and Android service.** Prove the service on a physical device.
5. **Implement sync and geofence engine.** Prove no duplicate samples/alerts and correct offline behavior.
6. **Build admin map and route history.** Use real synchronized records.
7. **Build contacts and call outcome workflow.** Start with native dialer hand-off.
8. **Add call analytics and follow-ups.**
9. **Evaluate VoIP separately.**

## First milestone acceptance

The first milestone should be considered complete only when:

- A designated employee can start a work session.
- The Android app displays active tracking state and the required persistent notification.
- GPS samples are written to Drift while offline.
- Samples synchronize without duplicates after connectivity returns.
- The employee can end the session and tracking stops.
- Admin can view the session and last reported location.
- The app clearly reports permission/service/sync failures.
- Existing POS billing and inventory flows continue to work.

---

# 21. Final engineering recommendation

Build this as a **Darvi Employee Operations module**, not as two disconnected features.

The correct foundation is:

1. Employee work session.
2. Role-aware tracking policy.
3. Local-first GPS sample capture.
4. Reliable synchronization.
5. Accuracy-aware multi-zone geofencing.
6. Admin operational map and alerts.
7. Darvi-managed contacts.
8. Call attempts and employee-entered outcomes.
9. Follow-up tasks.
10. Optional VoIP and recording infrastructure.

The internal-business deployment model gives Darvi control over employee onboarding, device configuration, private release distribution and operational support. It does not remove Android's security model or make restricted cellular data/audio available automatically.

**Do not compromise the existing Darvi Billing core.** Reuse its authentication, employee records, RBAC, design system, Drift database and Supabase synchronization patterns. Introduce the new module behind clear repository/domain boundaries, deliver it in phases and verify each phase on real employee devices before expanding.

---

# Appendix A — Suggested implementation log format

Maintain this log as development progresses.

```text
Feature:
Phase:
Date:
Developer:
Branch / Commit:

1. Existing files inspected
2. New files created
3. Existing files modified
4. Database migrations
5. Drift changes
6. Permissions / native changes
7. UI screens completed
8. Business logic completed
9. Tests added and results
10. Physical device tested
11. Known limitations
12. Rollback notes
13. Next task
```

# Appendix B — Suggested status vocabulary

Use consistent statuses across UI and APIs.

### Work session
`not_started`, `starting`, `active`, `ending`, `ended`, `needs_review`

### Tracking
`not_required`, `permission_required`, `starting`, `active`, `offline`, `paused`, `gps_disabled`, `service_interrupted`, `stale`, `stopped`

### Geofence
`unknown`, `inside`, `outside_pending`, `outside`, `inside_pending`, `uncertain`, `no_active_assignment`

### Alert
`open`, `acknowledged`, `resolved`

### Call
`initiated`, `ringing`, `answered`, `completed`, `missed`, `rejected`, `failed`, `unknown`

### Follow-up
`open`, `completed`, `cancelled`

---

**End of specification.**
