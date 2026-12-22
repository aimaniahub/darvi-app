# PayU Payment Gateway & Checkout Redesign Plan (`Mini-POS-Inventory-Flutter`)

> **Status:** Analysis & Planning Phase (No code changes applied yet)  
> **Target App:** Mini POS + Inventory (Darvi Group Agri Tech)  
> **References:**
> - Local Guide: [payumoney-setup.md](payumoney-setup.md)
> - PayU Flutter SDK Docs: `https://docs.payu.in/docs/flutter-sdk-introduction`
> - PayU UPI Flutter Repo: `https://github.com/payu-intrepos/PayU-UPI-Flutter.git`
> - PayU Dashboard (Test Mode): Merchant Key `wJ8D7q`, Client ID `528e80fe8ddbc1299c3d52c6e52110dea970fc5bbce336a55e7ec1bee36c737a`

---

## 1. Current Codebase Analysis

### 1.1 Existing POS Checkout Flow
The POS module (`lib/features/pos/`) currently follows a 3-screen `PosViewMode` state machine managed by `PosCubit` (`lib/features/pos/presentation/cubit/pos_cubit.dart`):

1. **`PosViewMode.workspace`** (`pos_workspace_view.dart`)
   - Product grid/list, barcode scanning, cart management, held bills.
   - Triggers transition to `PosViewMode.checkoutReview` via *"Proceed to Checkout"* / *"Review Cart & Checkout"*.
2. **`PosViewMode.checkoutReview`** (`pos_checkout_review_view.dart`)
   - **Left column:** Itemized order table + financial/GST breakdown (`MoneyCalculator`).
   - **Right column:** Customer details form (required Name + Phone), **Payment & Settlement** card, and **58mm Thermal Print (Seznik)** card.
   - **Bottom Dock:** Shows `Print` button and `Complete Sale` button side-by-side.
3. **`PosViewMode.invoicePreview`** (`pos_invoice_preview_view.dart`)
   - Displays 58mm thermal receipt preview or A4 Tax Invoice PDF, Bluetooth/Clenter/System printer controls, and WhatsApp share.

### 1.2 Gaps & Issues Identified in Current Implementation
- **Dummy Payment Modes:** In `PosCheckoutReviewView._buildPaymentCard`, selecting `UPI`, `Bank Transfer`, or `Card` only shows a local bank account dropdown and an optional UTR text box. There is no real payment gateway, no dynamic QR generation, and no payment verification.
- **Premature Printing Allowed:** `PosCheckoutReviewView` currently renders `_buildPrintOptionsCard` (with *"Print 58mm Receipt"*) AND a *"Print"* button in `_buildBottomCheckoutDock` **before** payment is collected or verified.
- **Unconditional Sale Completion:** `PosCubit.checkout()` immediately inserts a `SaleStatus.completed` record into Drift (`LocalSalesRepository.checkout`) and syncs to Supabase (`SupabaseSyncService().pushSale`) without waiting for gateway confirmation.
- **Android Build Config (`android/app/build.gradle.kts`):** Currently uses `minSdk = flutter.minSdkVersion`. PayU's `payu_checkoutpro_flutter` requires `minSdk >= 24` and Kotlin `>= 1.6.10`.
- **Existing Reusable Packages in `pubspec.yaml`:**
  - `qr: ^3.0.2` (already installed — can render dynamic UPI QR codes!)
  - `crypto: ^3.0.3` (already installed)
  - `supabase_flutter: ^2.18.3` (already installed and configured in `lib/core/config/supabase_config.dart` for project `cetsckjwkcvrxkibecxj` — ideal for hosting secure PayU Edge Functions!).

---

## 2. Target Checkout Experience (Flipkart / Amazon Style + POS Counter QR)

### 2.1 High-Level Flow
Instead of showing "Print" on the checkout review screen, the checkout flow becomes **Payment-Gated**:

```text
[Cart Workspace]
       │
       ▼
[Checkout Review] ──► Customer Details + Order Summary + "Proceed to Pay ₹X"
       │
       ▼
[Payment Selection Screen / Sheet] (Flipkart / Amazon style)
   ├── 1. UPI Dynamic QR (Default / Primary for POS Counter)
   │      └─► Generates exact-amount QR on screen
   │      └─► Customer scans with GPay / PhonePe / Paytm / BHIM
   │      └─► Auto-polls / listens for payment confirmation
   │      └─► On SUCCESS ─► Finalizes Sale ─► Enables & opens Receipt Print Screen
   │
   ├── 2. PayU Online Checkout (Cards / UPI Intent / NetBanking / Wallets)
   │      └─► Launches PayU CheckoutPro SDK (or Payment Link QR/URL)
   │      └─► On SUCCESS ─► Finalizes Sale ─► Enables & opens Receipt Print Screen
   │
   ├── 3. UPI Collect / In-App Intent (Optional via PayU UPI SDK)
   │      └─► Enter customer VPA (e.g. name@okaxis) or launch local UPI app
   │
   ├── 4. Cash (Instant Counter Settlement)
   │      └─► Quick tender buttons (Exact, ₹100, ₹200, ₹500, ₹1000, ₹2000) + Change Due
   │      └─► Biller clicks "Confirm Cash & Print" ─► Finalizes Sale ─► Opens Receipt Print Screen
   │
   └── 5. Credit (Pay Later) / Split Payment
          └─► Credit: posts to customer ledger & opens Receipt Print Screen
          └─► Split: allocates Cash + UPI/Card rows (any UPI portion verified via QR/PayU)
```

### 2.2 Strict Print Gating Rule
- **Before Payment:** No "Print Receipt" button is active for unpaid digital orders.
- **Cash:** Biller selects **Cash** -> clicks **Collect Cash & Complete Sale** -> transitions directly to `PosInvoicePreviewView` (and auto-prints if `autoPrintOnCheckout` is enabled).
- **Digital (UPI QR / PayU CheckoutPro / Card):** Biller selects payment mode -> customer completes payment -> PayU confirms `success` (via `verify_payment` / webhook) -> `PosCubit` records `txnid` + `mihpayid` + `bank_ref_num` -> transitions to `PosInvoicePreviewView` where **Print 58mm Receipt / A4 PDF** is enabled.

---

## 3. PayU Integration Architecture (3 Complementary Flows)

Because a **billing POS** typically faces the *biller* while the *customer* pays on their own phone, we should support PayU's server-driven **Dynamic QR** as the primary flow, backed by **Payment Links** and **CheckoutPro / UPI Flutter SDKs**.

### 3.1 Security Architecture (CRITICAL)
> Never embed PayU **Salt** or **Client Secret** in the Flutter app!

We already have **Supabase** configured (`cetsckjwkcvrxkibecxj.supabase.co`). We will deploy **Supabase Edge Functions** as our secure backend proxy:

| Edge Function | Purpose | PayU Credentials Used (Stored in Supabase Secrets) |
|---|---|---|
| `payu-create-qr` | Calls PayU S2S Dynamic QR (`pg=DBQR`, `bankcode=UPIDBQR`, `txn_s2s_flow=4`) and returns `qrString` + `txnid` | `PAYU_KEY`, `PAYU_SALT` (SHA-512 hash) |
| `payu-create-link` | OAuth2 token + PayU Payment Links API (fallback if DBQR isn't enabled yet, or for Card/NB links) | `PAYU_CLIENT_ID`, `PAYU_CLIENT_SECRET`, `PAYU_MERCHANT_ID` |
| `payu-generate-hash` | Generates dynamic `payment`, `vas_for_mobile_sdk`, `payment_related_details_for_mobile_sdk` hashes for `payu_checkoutpro_flutter` | `PAYU_KEY`, `PAYU_SALT` |
| `payu-verify-payment` | Polls PayU `verify_payment` API (or Payment Link `verifyPayment`) to confirm transaction status | `PAYU_KEY`, `PAYU_SALT` / OAuth Bearer |
| `payu-webhook` | Receives PayU S2S server callback (`surl`/`furl` or webhook), verifies reverse hash, and updates a `payment_transactions` table in Supabase (enabling instant Supabase Realtime push to the POS!) | `PAYU_KEY`, `PAYU_SALT` |

---

### 3.2 Flow A: Dynamic UPI QR (Primary POS Billing Flow)
1. **Initiate:** Biller taps **UPI / Dynamic QR** -> `PosCubit` generates a unique `txnid` (`<= 25` alphanumeric chars, e.g., `POS<timestamp>`).
2. **Backend Call:** App calls Supabase Edge Function `payu-create-qr` with `{ txnid, amount, productinfo, firstname, phone, email }`.
3. **PayU S2S Request:** Edge Function computes SHA-512 hash:
   ```text
   sha512(key|txnid|amount|productinfo|firstname|email|udf1|udf2|udf3|udf4|udf5||||||SALT)
   ```
   and POSTs to `https://test.payu.in/_payment` (UAT) or `https://secure.payu.in/_payment` (Prod) with:
   - `pg=DBQR`
   - `bankcode=UPIDBQR`
   - `txn_s2s_flow=4`
   - `s2s_client_ip` & `s2s_device_info`
4. **QR Display:** PayU returns `result.qrString` (e.g., `upi://pay?pa=merchant.QR2.payu@indus&...&am=1499.00&cu=INR`).
   - Flutter renders a crisp, scannable QR code using the already-installed `qr` package (`QrCode` + `CustomPainter` or widget), showing:
     - Store Name & Amount (`₹1,499.00`)
     - Live countdown timer (e.g., 5 minutes)
     - "Waiting for customer payment..." pulse indicator
     - Manual **"Check Status"** button + automatic polling every 3 seconds (plus Supabase Realtime listener from `payu-webhook`).
5. **Fallback if `DBQR` is not yet activated on PayU Merchant Account:**
   - Note: PayU requires `DBQR` flag activation from your PayU Key Account Manager (KAM).
   - While waiting for `DBQR` activation (or in Test mode), `payu-create-link` using your **Client ID & Client Secret** (`https://uatoneapi.payu.in/payment-links`) can immediately generate a hosted PayU payment URL (`u.payu.in/...`), which can also be rendered as a QR code for the customer to scan and pay via UPI/Card/NetBanking!

---

### 3.3 Flow B: PayU CheckoutPro Flutter SDK (`payu_checkoutpro_flutter`)
For scenarios where the customer is paying directly on the tablet/phone (Cards, NetBanking, Wallets, EMI, or UPI):
- **Package:** `payu_checkoutpro_flutter` (from `payumoney-setup.md` / `docs.payu.in/docs/flutter-sdk-introduction`).
- **Protocol Implementation:** A dedicated `PayuCheckoutService` implements `PayUCheckoutProProtocol`:
  - `generateHash(Map response)` -> forwards `hashString`, `hashName`, `hashType`, `postSalt` to Supabase Edge Function `payu-generate-hash` and calls `_checkoutPro.hashGenerated(hash: ...)`.
  - `onPaymentSuccess(dynamic response)` -> verifies via `payu-verify-payment` -> completes sale -> opens Receipt Print Screen.
  - `onPaymentFailure(dynamic response)` -> if response is null on Android, calls `verify_payment` API; otherwise displays failure reason and lets biller retry or switch to Cash/QR.
  - `onPaymentCancel(Map? response)` -> returns to payment method selector without completing sale.
  - `onError(Map? response)` -> logs error and shows retry prompt.
- **Android Requirements:**
  - Update `android/app/build.gradle.kts`: `minSdk = 24` (required by latest `payu_checkoutpro_flutter`).

---

### 3.4 Flow C: PayU UPI Flutter SDK (`payu_upi_flutter`)
From `https://github.com/payu-intrepos/PayU-UPI-Flutter.git`:
- **Package:** `payu_upi_flutter`
- **Use Cases:**
  - **UPI Collect:** Biller types customer's UPI ID (`customer@okicici`), PayU sends a collect notification to the customer's phone.
  - **UPI Intent:** Launches GPay / PhonePe / Paytm installed on the same Android/iOS device.
- **Prerequisites:**
  - Android `minSdk >= 21` (24 satisfies both CheckoutPro & UPI), `compileSdk >= 31`, Kotlin `>= 1.6.10`.
  - Google Pay Intent requires PayU merchant VPA to be whitelisted with Google Pay.

---

## 4. Database, Models & State Changes

### 4.1 Local Database (`app_database.dart`) & Models (`app_models.dart`)
Add optional gateway metadata to `Sales` (and `SaleCheckoutInput` / `SaleSummary`):
- `paymentStatus`: `'paid' | 'pending' | 'failed' | 'credit'`
- `gatewayProvider`: `'payu' | 'manual' | null`
- `gatewayTxnId`: PayU `txnid` (unique <= 25 chars)
- `gatewayPaymentId`: PayU `mihpayid` / `paymentId`
- `gatewayUtr`: Bank reference / UTR number returned by PayU

### 4.2 Settings (`SettingsPage` / `BusinessProfileModel`)
Add a **Payment Gateway (PayU)** configuration section in Settings:
- Toggle: **Enable PayU Gateway**
- Environment selector: **Test (Sandbox)** vs **Production (Live)**
- Merchant Key (`wJ8D7q` in Test Mode) — stored in app settings; **Salt & Client Secret stay strictly in Supabase Edge Function Secrets**.
- QR Mode preference: **Dynamic UPI QR (`DBQR`)** vs **PayU Payment Link QR**.

### 4.3 `PosCubit` & UI Refactoring Plan
1. **Remove dummy payment placeholders & premature print buttons** from `PosCheckoutReviewView`:
   - Remove `_buildPrintOptionsCard` from `checkoutReview` (printing belongs in `invoicePreview` after payment!).
   - Remove the `Print` button from `_buildBottomCheckoutDock`; replace dock CTA with:
     - **Proceed to Payment** (or **Collect Cash & Print** when Cash is selected).
2. **Create `PosPaymentView` (or `PosViewMode.paymentGateway`):**
   - Clean Flipkart/Amazon-style payment selection screen:
     - **Recommended:** **UPI Dynamic QR** (shows amount, generates QR, live payment listener).
     - **Cards / NetBanking / Wallets:** **Pay via PayU CheckoutPro**.
     - **UPI ID (Collect):** Enter VPA & send request.
     - **Cash:** Quick tender + Change Due + **Confirm Cash & Print Receipt**.
     - **Split Payment:** Cash + UPI QR / PayU allocation.
     - **Credit (Pay Later):** Customer ledger credit (if customer has credit enabled).
3. **Post-Payment Success:**
   - Once PayU confirms `success` (or Cash/Credit is confirmed), `PosCubit` executes `checkout()`, saves `gatewayTxnId` + `gatewayPaymentId`, clears cart, and navigates to `PosViewMode.invoicePreview` where **Print 58mm Receipt**, **A4 PDF**, and **WhatsApp Share** are enabled.

---

## 5. Step-by-Step Implementation Roadmap

### Phase 1: Backend (Supabase Edge Functions & Secrets)
1. Create `payment_transactions` table in Supabase (tracks `txnid`, `invoice_no`, `amount`, `status`, `mihpayid`, `mode`, `raw_response`).
2. Store PayU Test credentials in Supabase Secrets (`PAYU_KEY=wJ8D7q`, `PAYU_SALT`, `PAYU_CLIENT_ID`, `PAYU_CLIENT_SECRET`, `PAYU_ENV=test`).
3. Deploy Edge Functions:
   - `payu-create-qr` (Dynamic QR S2S + fallback to Payment Link QR)
   - `payu-generate-hash` (CheckoutPro dynamic hashes)
   - `payu-verify-payment` (`verify_payment` / Payment Link status check)
   - `payu-webhook` (Server-to-server callback + reverse-hash verification)

### Phase 2: Flutter Dependencies & Android/iOS Setup
1. Update `android/app/build.gradle.kts` (`minSdk = 24`).
2. Add `payu_checkoutpro_flutter` (and optionally `payu_upi_flutter`) to `pubspec.yaml`.
3. Add `PayuPaymentService` in `lib/core/services/payu_payment_service.dart` to communicate with the Supabase Edge Functions and manage `PayUCheckoutProFlutter`.

### Phase 3: POS Checkout UI & `PosCubit` Integration
1. Add `PosViewMode.payment` (or integrate into a dedicated `PosPaymentSelectionView`).
2. Remove dummy UPI/Card/Bank inputs and premature Print buttons from `PosCheckoutReviewView`.
3. Build **Dynamic QR Display Widget** using `qr` package with live status polling + Realtime subscription + Cancel/Retry handling.
4. Wire **Cash** instant completion -> `PosInvoicePreviewView` (Print enabled).
5. Wire **PayU Success** -> `PosCubit.checkout()` -> `PosInvoicePreviewView` (Print enabled).

### Phase 4: Testing & Go-Live Checklist
1. Test **Cash** sale -> direct print flow.
2. Test **Dynamic QR / Payment Link** in PayU Test Mode (`test.payu.in` / `uatoneapi.payu.in`).
3. Test **PayU CheckoutPro** in Test Mode with PayU test cards / test UPI (`anything@payu`).
4. Test failure, cancellation, network timeout, and `verify_payment` reconciliation.
5. Verify with PayU KAM that `DBQR` flag is enabled on Live Merchant Key before switching `PAYU_ENV=prod`.
