# RunIt — Flutter rebuild

Campus on-demand delivery, starting at UCC and built to grow to other campuses.

```
runit/
├── apps/
│   ├── runit_user/      → "RunIt" customer app (Android + iOS)
│   └── runit_runner/    → "RunIt Runner" app (Android + iOS)
├── packages/
│   └── runit_core/      → shared: theme, motion system, Supabase, widgets, screens
├── supabase/
│   ├── migrations/      → database schema + security rules (SQL)
│   ├── tests/           → runs the migration in a local Postgres and checks the rules
│   └── SETUP.md         → how to apply it to your Supabase project
├── scripts/             → setup.ps1 (Windows), setup.sh (Mac/Linux)
├── env.example.json     → copy to env.json and add your Supabase keys
└── pubspec.yaml         → workspace root (one `flutter pub get` for everything)
```

The admin dashboard stays a separate React/Vite project. It will move to Supabase in a later milestone.

---

## 1. Set up your computer (one time)

These steps are for **Windows**. iOS builds need a Mac (see step 1.7).

### 1.1 Turn on Developer Mode
Settings → System → For developers → **Developer Mode: On**.
Flutter needs this on Windows for plugins. Without it, `pub get` fails with
*"Building with plugins requires symlink support"*.

### 1.2 Install Git
<https://git-scm.com/download/win>. Keep the defaults.

### 1.3 Install the Flutter SDK
1. Go to <https://docs.flutter.dev/get-started/install/windows/mobile> and download the latest **stable** zip (3.47.x or newer).
2. Extract it to **`C:\dev\flutter`**. Don't use `Program Files` or any path with spaces.
3. Add `C:\dev\flutter\bin` to your **PATH**: Start → "Edit environment variables for your account" → Path → Edit → New.
4. Open a **new** PowerShell window and check:
   ```powershell
   flutter --version     # should say Flutter 3.47.x • Dart 3.13.x or newer
   ```

### 1.4 Android Studio and the Android SDK
You already have Android Studio. Open **More Actions → SDK Manager**:
- **SDK Platforms**: the latest Android version.
- **SDK Tools**: tick *Android SDK Build-Tools*, *Android SDK Command-line Tools (latest)*, *Android SDK Platform-Tools* and *Android Emulator*.

Then accept the licences:
```powershell
flutter doctor --android-licenses     # press y for each
```
Also install the **Flutter** plugin in Android Studio (Settings → Plugins). It installs the Dart plugin too.

### 1.5 VS Code (recommended editor)
Install the **Flutter** extension by Dart Code. This repo includes launch configs, so you can pick *RunIt — User app* or *RunIt — Runner app* from the Run panel.

### 1.6 Check everything
```powershell
flutter doctor
```
Everything should be ✓ except **Xcode**, which is expected on Windows. Send me any other ✗.

### 1.7 iOS (later, not needed to start)
- Building and running on iPhone **needs a Mac with Xcode**. If you don't have one, use a cloud build service such as **Codemagic**. It builds iOS from your Git repository.
- Publishing needs an **Apple Developer account** (USD 99/year). Google Play is a one-time USD 25.

### 1.8 Phone for testing
Use a real Android phone: Settings → About phone → tap *Build number* 7 times → Developer options → **USB debugging: On**.
Test on a cheap phone too, not just a good one. That's how we'll check the animations.

---

## 2. Create the Supabase project

1. Sign in at <https://supabase.com> → **New project**, named `runit`.
2. **Region:** pick the one closest to Ghana (a European region such as London or Frankfurt usually has the lowest latency).
3. Save the database password in your password manager.
4. When it's ready: **Project Settings → API Keys**. Copy:
   - **Project URL** → `https://xxxx.supabase.co`
   - **Publishable key** → starts with `sb_publishable_`

   ⚠️ Never put the **secret** key (`sb_secret_…`) in the apps. It bypasses all security rules.
5. Free is fine while building. Switch to **Pro** before launch, because free projects pause after a week of inactivity.

### Supabase CLI (needed from the next milestone, for database migrations)
```powershell
npx supabase --version     # uses the Node.js you already have; no install needed
```
You don't need Docker. We'll push migrations straight to your hosted project.

---

## 3. Set up this project

1. Extract the zip to a short path, e.g. **`C:\dev\runit`**.
2. In PowerShell:
   ```powershell
   cd C:\dev\runit
   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
   ```
   This generates the Android and iOS folders for both apps, sets their home-screen names, creates `env.json`, downloads packages, and runs the analyzer and tests.
3. Open **`env.json`** and paste in your Project URL and publishable key:
   ```json
   {
     "SUPABASE_URL": "https://xxxx.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_...",
     "APP_ENV": "dev"
   }
   ```
   `env.json` is git-ignored. Keep it out of Git.

---

## 4. Run the apps

**VS Code:** Run panel → choose *RunIt — User app* or *RunIt — Runner app* → ▶.

**Terminal:**
```powershell
cd apps\runit_user
flutter run --dart-define-from-file=..\..\env.json

cd ..\runit_runner
flutter run --dart-define-from-file=..\..\env.json
```

### What you should see
1. A Cyprus splash with the RunIt wordmark scaling in.
2. The welcome screen: a runner travelling across a campus map to a pulsing pin, and a Sand sheet with the pitch sliding up in sequence.
3. A small **DEV** pill at the bottom:
   - 🟢 *Supabase connected*: all set.
   - 🟠 *not configured*: `env.json` is empty, or you ran without `--dart-define-from-file`.
   - 🔴 *failed to start*: the URL or key is wrong.
4. Tap the **tune icon** (top right) → Animations. Switch between Full, Reduced and Off and watch the preview change.

To judge animation smoothness, use the **profile** launch config, not debug. Debug mode is always slower.

---

## Decisions this foundation is built on

| Area | Choice |
|---|---|
| Apps | Two apps, one shared core package (Dart pub workspace) |
| State | Riverpod 3 |
| Navigation | go_router |
| Backend | Supabase (Auth, Postgres + RLS, Realtime, Edge Functions, Storage) |
| Payments | Users: cash on delivery. Runners: commission via Paystack MoMo |
| Campuses | One database; everything tagged with `campus_id`; boundaries in PostGIS |
| Motion | Central setting: Match phone / Full / Reduced / Off. Every animation reads `Motion.of(context)` |
| Brand | Cyprus `#004741` + Sand `#F0EDE4`; mint for live states |
| Type | Bricolage Grotesque (headlines) + Plus Jakarta Sans (text) |
| Admin | Stays React/Vite, moves to Supabase JS |

### Rule for every animation we add
```dart
final motion = Motion.of(context);
duration: motion.essential(MotionTokens.standard)   // explains a change → shortened or skipped
if (motion.decorative) controller.repeat();         // pure delight → Full only
```

### Interaction kit (Milestone 1)
| Widget | What it does |
|---|---|
| `RunitButton` | Squash on press, springy release, particle burst from the touch point. If `onPressed` returns a Future: collapses into a spinner, then a self-drawing check mark with a bigger burst on success, or a coral flash and shake on error |
| `RunitButton(onMorph: …)` + `MorphPage` | The next screen grows out of the button and shrinks back into it when you go back |
| `BouncyIconButton` | Jelly squash-and-stretch; `spin: true` adds an elastic quarter turn |
| `RunitTextField` | Focus ring and icon pop; shakes and turns coral on a validation error; animated show/hide password toggle |
| `ParticleBurst.show(context, position)` | Confetti and a shockwave anywhere on screen |

Everything follows the animation setting: Full gets everything, Reduced keeps only the feedback that carries meaning, Off is instant.

### Ordering (Milestone 4)
* **Customer:** pick a category → describe it → pin pickup (optional) and drop-off on the map → set item budget → live price → place.
  Tracking screen: radar while runners are rung, counter-offers to accept, runner card with call/SMS, live timeline, delivered celebration.
* **Runner:** goes online → location shared for dispatch → full-screen ringing (sound, vibration, countdown) → accept / counter / decline.
  Open-orders feed with *Take it* / *Counter*. Delivery screen with one **swipe** per step and Google Maps directions.
* **Server:** fee = campus base + per-km; item budget capped per customer (grows with completed orders);
  rings the 3 nearest runners for 20 s, then the next 3; one delivery per runner; 20% commission recorded on delivery.

### Places, tabs and live tracking (Milestone 5)
* **Category forms:** every category asks its own questions (`order_details.dart`): Food (order, extras, cutlery),
  Groceries (list, brand/price preferences, swaps OK), Gas refill (cylinder size, fill, handover),
  **Pickup & drop** (what, size, fragile, sender/recipient).
  Answers are stored in `orders.details`; runners get them as a tap-to-tick checklist.
* **Route card:** A (pickup) → B (drop-off), each with its map pin. Pickup & drop requires A and buys nothing.
* **Map picker:** blue "you are here" dot, search (campus places first, then OpenStreetMap via Photon),
  live "Near …" label under the pin, saved places (☆) and recent spots.
* **Navigation:** floating pill bar (Home · Orders · Account / Jobs · Earnings · Account). The highlight
  stretches like liquid between tabs, icons pop, the bar hides while you scroll down. Tabs keep their state.
* **Transitions** (`page_transitions.dart`): shared-axis slide for every push, slide-up for the map picker,
  fade-through between tabs, pop-in for the incoming-order ring, order cards **grow** into the tracking page,
  category icons **fly** into the order form (Hero). All follow the animation setting.
* **Live tracking:** runners report every ~8 m during a delivery; the customer's map shows the runner gliding
  between updates with an ETA. Only the customer on that delivery can see it, and only while it's in progress.

### Ringing, notifications and commission (Milestone 6)
* **Categories** match the original app: Food · Groceries · Gas refill · Pickup & drop.
* **Push** (`services/push.dart`, `supabase/functions/push`): the database queues a push through pg_net
  whenever a runner is rung, a ring ends, a counter-offer arrives or an order moves on. Rings are
  data-only messages the runner app turns into a **full-screen, insistent, call-style notification**
  with the RunIt ringtone, over the lock screen; customers get normal notifications on an "Order updates" channel.
* **Wallet**: every delivery's commission goes on the runner's ledger; owing more than the campus
  `debt_limit` takes them offline and locks Go online. **Pay with MoMo** opens Paystack checkout;
  the webhook (or the app's own check) confirms it once and the lock lifts live.
* Firebase and Paystack are optional at runtime: without them the apps work, just without push / payments.

### Admin dashboard, statuses and announcements (Milestone 7)
* **`apps/runit_admin`**: the React admin on Supabase. Overview with live numbers and charts, **live runner
  map** (positions glide in real time, deliveries drawn to their next stop), orders with timeline and admin
  cancel, runner approvals / suspension / wallet adjustments, customers, commission, campus prices and hours,
  delivery-area drawing, campus places, and admin management.
* **Statuses**: admins post photo, video or text slides grouped into rings. Customers (or runners) see
  gradient rings on Home; the viewer has progress bars, tap/hold/swipe, double-tap hearts, a 3D cube between
  rings, rolling view and like counts. Admins can boost views and likes.
* **Announcements**: banner carousel on Home, one-time popup on open, optional push to the whole campus
  through FCM topics (`user_UCC`, `runner_UCC`, `user_all`, …).
* Customers already see their runner live while an order is accepted / on the way / arrived (M5); the map
  now opens full screen and closes itself when the delivery ends.

### Marketplace (Milestone 8)
* **Admin**: shops (cover, logo, pickup pin, hours, open/hidden/featured) and items (up to 8 photos,
  drag to reorder, old price, unit, stock). Views and likes can be boosted; real numbers stay visible.
* **Customer app** ("Campus Street"): shops are storefronts with an awning in their own colour; closed
  ones have the shutter down. **+** on an item stretches into − 1 + while its photo flies to the cart, and
  storefronts and photos grow into their pages. Cart is one shop at a time; checkout reuses the map picker
  and fee quote. Drawing lives in `storefront.dart`, the flight in `cart_fly.dart`.
* **Orders**: `create_shop_order` prices the cart from the database and places a normal order
  (category `shop`), so dispatch, tracking, counter-offers and commission all work unchanged.
* **Smoothness**: Android asks for the panel's highest refresh rate (`flutter_displaymode`), and
  animated map markers and dots repaint on their own layers.
