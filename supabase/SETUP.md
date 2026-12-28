# Supabase setup: Milestone 2 (accounts)

## 1. Apply the database migration

**Option A: SQL Editor (simplest)**
1. Supabase dashboard → **SQL Editor** → **New query**.
2. Paste all of `migrations/20261015120000_identity.sql` → **Run**.
3. You should see "Success. No rows returned". **Table Editor** now shows
   `campuses` (with UCC), `profiles`, `runner_profiles`, `admin_roles` and `campus_waitlist`.

**Option B: Supabase CLI (keeps migration history; better long-term)**
```powershell
cd D:\AndroidProjects\runit
npx supabase login
npx supabase init                       # creates supabase/config.toml; answer N to the prompts
npx supabase link --project-ref YOUR_PROJECT_REF   # the ref is in your project URL
npx supabase db push
```
Use one option, not both. If you used A, you can still switch to B later.

## 2. Auth settings
Dashboard → **Authentication** → **Sign In / Providers** → **Email**:
- **While developing:** turn **Confirm email** OFF. New accounts sign straight in.
- **Before launch:** turn it back ON. The app already handles the
  "Check your inbox" case.

## 3. Make yourself super admin
Sign up once in either app, then run this in the SQL Editor:
```sql
insert into public.admin_roles (user_id)
select id from auth.users where email = 'YOUR_EMAIL_HERE';
```
(No `campus_id` = super admin over every campus.)

## 4. Approve a test runner (until the admin dashboard is moved over)
```sql
-- see pending applications
select p.full_name, r.* from public.runner_profiles r
join public.profiles p on p.id = r.id
where r.status = 'pending';

-- approve one
update public.runner_profiles set status = 'active', reviewed_at = now()
where id = 'RUNNER_USER_ID';
```
Keep the runner app open on the "Application received" screen while you run
the update. It switches to the runner home by itself, with confetti.

## 5. Run the database security tests (optional)
```powershell
cd supabase\tests
npm install
npm test        # 33 checks: who can read/write what
```

---

# Milestone 3: finishing sign-in (Android)

No database changes this time. Everything below is dashboard setup.

## A. Google sign-in

You need **one Web client** (used by Supabase and the app) and **one Android
client per app** (proves the app is really yours, via its SHA-1).

### A1. Get your SHA-1 (debug key)
Both apps share the same debug key on your PC:
```powershell
cd D:\AndroidProjects\runit\apps\runit_user\android
.\gradlew signingReport
```
Find **Variant: debug** → copy the **SHA1** line (looks like `AB:CD:12:…`).

Also check your package names in
`apps\runit_user\android\app\build.gradle.kts` → `applicationId`
(expected `com.runitgh.runit_user` and `com.runitgh.runit_runner`).

### A2. Google Cloud console (https://console.cloud.google.com)
1. Create a project named **RunIt**.
2. **Google Auth Platform → Branding**: app name *RunIt*, support email, your logo (optional).
   **Audience**: *External*. While testing, add your Gmail under **Test users**
   (or press **Publish app**; email/profile scopes don't need Google review).
3. **Clients → Create client → Web application**, named *RunIt Supabase*.
   - Authorized redirect URI: copy it from Supabase → Authentication →
     Sign In / Providers → Google (it looks like `https://YOUR-REF.supabase.co/auth/v1/callback`).
   - Save. Copy the **Client ID** and **Client secret**.
4. **Clients → Create client → Android**, named *RunIt User (debug)*:
   package `com.runitgh.runit_user`, SHA-1 from A1.
5. Again for the runner app: *RunIt Runner (debug)*, `com.runitgh.runit_runner`, same SHA-1.

> Later, for Play Store builds, add Android clients with your **upload key** and
> **Play App Signing** SHA-1s (Play Console → App integrity). Otherwise Google
> sign-in fails only in the store version.

### A3. Supabase
Authentication → **Sign In / Providers → Google** → enable:
- **Client IDs**: the *Web* client ID from A2.3
- **Client Secret**: the Web client secret
- Leave **Skip nonce check** OFF.
- Save.

### A4. App config
Add the Web client ID to `env.json` (the Android client IDs are never used in code):
```json
"GOOGLE_WEB_CLIENT_ID": "1234567890-xxxx.apps.googleusercontent.com"
```

If you see *"Google sign-in isn't configured for this app yet"*, the SHA-1 or
package name in A2.4/A2.5 doesn't match the build you're running.

## B. Email codes (confirm sign-up + reset password)

The apps use **6-digit codes** typed into the app, so no links have to open the app.

1. Authentication → **Emails → Templates**:
   - **Confirm signup**: subject `Your RunIt code`, body: paste `email-templates/confirm_signup.html`
   - **Reset password**: subject `Reset your RunIt password`, body: paste `email-templates/reset_password.html`
2. Authentication → **Sign In / Providers → Email**: make sure **Email OTP length** is **6**.
3. **Strongly recommended: custom SMTP.** Supabase's built-in email sender only
   allows a handful of emails per hour, which you'll hit while testing.
   Authentication → **Emails → SMTP Settings** → enable custom SMTP. You can reuse
   the Gmail account and app password RunIt's PHP backend already used for PHPMailer:
   host `smtp.gmail.com`, port `465`, username = the Gmail address, password = the app password.
4. When you're ready, turn **Confirm email** back ON. New sign-ups then land on
   the code screen automatically.

---

# Milestone 4: ordering, dispatch and delivery

## 1. Enable pg_cron (the dispatch timer)
Supabase dashboard → **Database → Extensions** → search **pg_cron** → enable.
This runs the dispatcher every 15 seconds: it marks unanswered rings as missed,
rings the next nearest runners, and expires orders nobody took.
(If you skip this, dispatch still works while the customer's tracking screen
is open, because the app nudges it every 8 seconds. pg_cron makes it reliable.)

## 2. Apply the migration
```powershell
cd D:\AndroidProjects\runit
npx supabase db push        # applies 20261016090000_orders.sql
```
Check it worked (SQL Editor):
```sql
select jobname, schedule from cron.job;   -- runit-dispatch-tick | 15 seconds
```

## 3. Android permissions + packages
```powershell
powershell -ExecutionPolicy Bypass -File scripts\android-permissions.ps1
flutter pub get
```
That adds location permission (customers' "use my location"; runners'
position for dispatch) and lets the apps open the dialer, SMS and Google Maps.

## 4. Try a full order with two phones (or a phone + emulator)
1. **Runner app**: sign in as your approved runner → **Go online** → allow location.
2. **User app**: sign in as a *different* account → tap a category → describe it,
   pin the drop-off, set an item budget → **Place order**.
3. The runner phone **rings** (sound + vibration + countdown). Try:
   - **Accept**: the customer sees "On it" with your name and a call button.
   - or **+1 / +2 / +5**: a counter-offer appears on the customer's screen to accept.
4. Runner: swipe **Picked up** (enter what you paid) → **I've arrived** → **Delivered**.
   Both screens update live; the customer gets the delivered celebration.

Opening hours default to 07:00–22:00 (Ghana time). To test late at night:
```sql
update campuses set opens_at = '00:00', closes_at = '23:59' where code = 'UCC';
```

## 5. Run the database tests (optional)
```powershell
cd supabase\tests
npm install
npm test        # 33 identity + 59 ordering checks
```

---

# Milestone 5: category forms, places, tabs and live tracking

## 1. Apply the migration
```powershell
cd D:\AndroidProjects\runit
npx supabase db push        # applies 20261017090000_details_places_tracking.sql
```
It adds: per-category order details, the **Pickup & drop** category, campus
places + search, saved places, and lets a customer see their runner's live
position (only while that delivery is in progress).

## 2. Get packages
```powershell
flutter pub get
```
(New: `flutter_map` in the runner app, `http` in the shared package.)

## 3. Add campus places (makes search much better)
Search looks in **your campus list first**, then OpenStreetMap. OSM is thin
around UCC, so add the halls, hostels, joints and gates students actually say.
Get coordinates in Google Maps: long-press the spot → tap the numbers at the top
to copy (`5.1101, -1.2955` = lat, lng).

SQL Editor, signed in as yourself (super admin):
```sql
insert into campus_places (campus_id, name, kind, lat, lng, aliases)
select id, p.name, p.kind::place_kind, p.lat, p.lng, p.aliases
from campuses, (values
  -- name                      kind       lat        lng        nicknames
  ('Casely-Hayford Hall',      'hall',    5.0000,   -1.0000,   array['Casford']),
  ('Valco Hall',               'hall',    5.0000,   -1.0000,   array[]::text[]),
  ('Science Market',           'food',    5.0000,   -1.0000,   array['Sci market'])
) as p(name, kind, lat, lng, aliases)
where campuses.code = 'UCC';
```
Replace the `5.0000, -1.0000` placeholders with real coordinates first.
Kinds: `hall, hostel, faculty, food, shop, print, pharmacy, gas, landmark, gate, other`.
(The admin dashboard gets a "drop a pin to add a place" screen when it moves to Supabase.)

## 4. What to try
**Customer app** (now has Home · Orders · Account tabs):
1. Tap **Prints** on Home: the icon flies into the form. Pages/copies steppers
   (hold to go fast), colour / sides / finish pills, how you'll send the file.
2. Switch categories in the form: each one swaps in its own questions.
   **Pickup & drop** asks what's moving, size, fragile, and who hands over / receives.
3. **Route** card: A (pickup) → B (drop-off). Tap either to open the map:
   - blue dot = you; **search** halls/joints (campus list first, then OSM);
   - drag the map, the pin lifts and drops, and the name of the spot appears;
   - **☆** saves the spot (Home, Hall…). Saved places show first next time
     and are listed under **Account → Saved places** (swipe left to delete).
4. Place the order, then tap the order card: it **grows** into the tracking page.
5. Once a runner accepts, the tracking page shows a **live map**: A, B, and the
   runner gliding between updates, with "~4 min away".

**Runner app** (Jobs · Earnings · Account):
- During a delivery the app reports position every ~8 m (20 s when standing
  still) so the customer's map stays live.
- The delivery page shows a map with A and B, the customer's answers as a
  **tap-to-tick checklist**, and call buttons for parcel senders/recipients.
- **Earnings**: last 7 days with an animated bar chart, commission so far, every delivery.

## 5. Run the database tests (optional)
```powershell
cd supabase\tests
npm test        # 33 identity + 59 ordering + 28 details/places/tracking checks
```

## Notes
* Map search uses **Photon** (photon.komoot.io), a free OpenStreetMap search.
  It's fine for testing and a small launch; before scaling, switch to a paid
  geocoder or self-host Photon (one line in `places.dart`).
* The map tiles are still OpenStreetMap's public server. Same rule: swap to a
  paid tile provider before launch (one line in `runit_map.dart`).

---

# Milestone 6: categories, ringing on a locked phone, MoMo commission

## 0. Get the update
```powershell
cd D:\AndroidProjects\runit
flutter pub get
powershell -ExecutionPolicy Bypass -File scripts\android-permissions.ps1
npx supabase db push        # applies 20261018090000_wallet_push.sql
```
The script now also adds notification permissions, lets the runner app ring
over the lock screen, copies the ringtone into Android, and turns on the
"desugaring" option the notifications package needs.

Categories are now **Food · Groceries · Gas refill · Pickup & drop**. Old test
orders in other categories stay in the history (shown as Groceries).

## 1. Firebase (push notifications)
1. https://console.firebase.google.com → **Add project** → name it `RunIt` (Analytics optional).
2. Install the tools once:
   ```powershell
   npm install -g firebase-tools
   firebase login
   dart pub global activate flutterfire_cli
   ```
3. Connect each app (this adds `google-services.json` and the Gradle plugin):
   ```powershell
   cd apps\runit_user
   flutterfire configure --project=<your-firebase-project-id> --platforms=android --android-package-name=com.runitgh.runit_user
   cd ..\runit_runner
   flutterfire configure --project=<your-firebase-project-id> --platforms=android --android-package-name=com.runitgh.runit_runner
   cd ..\..
   ```
   (It also writes `lib/firebase_options.dart`. RunIt doesn't need it, but leave it there.)
4. Firebase console → ⚙ **Project settings → Service accounts → Generate new private key**.
   Save the JSON somewhere outside the project, e.g. `Downloads\runit-firebase-adminsdk.json`.
   Treat it like a password.

## 2. Paystack (runners pay commission with MoMo)
1. Sign up at https://dashboard.paystack.com and stay in **Test mode** for now.
2. **Settings → API Keys & Webhooks**: copy the **Test Secret Key** (`sk_test_…`).
3. Same page, **Test Webhook URL**:
   `https://mmmltgkzvkvprhoknmdt.supabase.co/functions/v1/paystack-webhook`

## 3. Secrets + Edge Functions
In PowerShell from the project folder (edit the two values marked ✏️ first):
```powershell
$saPath  = "$HOME\Downloads\runit-firebase-adminsdk.json"   # ✏️ where you saved it
$paystack = "sk_test_xxxxxxxxxxxxxxxxxxxx"                     # ✏️ your test secret key
$sa   = Get-Content $saPath -Raw | ConvertFrom-Json | ConvertTo-Json -Compress -Depth 5
$push = [guid]::NewGuid().ToString('N')
[IO.File]::WriteAllText("$PWD\supabase\functions\.env",
  "FCM_SERVICE_ACCOUNT='$sa'`nPUSH_SECRET=$push`nPAYSTACK_SECRET_KEY=$paystack`n")
npx supabase secrets set --env-file supabase\functions\.env
"Push secret: $push"     # copy this for step 4

npx supabase functions deploy push --no-verify-jwt
npx supabase functions deploy paystack --no-verify-jwt
npx supabase functions deploy paystack-webhook --no-verify-jwt
```
(`--no-verify-jwt` is right for all three: `push` checks the push secret,
`paystack-webhook` checks Paystack's signature, `paystack` checks the
runner's sign-in itself.) `supabase/functions/.env` is git-ignored.

## 4. Tell the database where to send pushes
SQL Editor (paste the push secret from step 3):
```sql
insert into private.settings (key, value) values
  ('functions_url', 'https://mmmltgkzvkvprhoknmdt.supabase.co/functions/v1'),
  ('push_secret',   'PASTE-THE-PUSH-SECRET')
on conflict (key) do update set value = excluded.value;

select extname from pg_extension where extname = 'pg_net';   -- should return pg_net
```
If `pg_net` is missing: **Database → Extensions → pg_net → enable**.

## 5. Try it
**Ringing on a locked phone**
1. Runner app → **Go online**. The first time, Android asks to allow notifications,
   then opens a settings page for "full-screen notifications" → allow it.
2. Lock the runner phone (or swipe the app away).
3. Place an order from the customer app. The runner phone wakes up and **rings
   like a call** with the RunIt ringtone; tap it to open the ringing screen.
   If another runner takes it first, the ring stops by itself.

**Customer updates**: with the customer app in the background you get
"Kofi is on it", "Picked up", "Kofi is here", "Delivered" notifications. Tap one
to open the order. (While that order is open on screen, no banners.)

**Commission**
1. Make a few deliveries. **Earnings** shows commission owed and the limit
   (GH₵50 by default per campus).
2. To test the lock quickly:
   ```sql
   update campuses set debt_limit = 1 where code = 'UCC';
   ```
   After the next delivery the runner goes offline and **Go online is locked**.
3. Tap **Pay with MoMo** → choose the amount → Paystack checkout opens (test mode)
   → complete it with the test MoMo details Paystack shows. The sheet confirms by
   itself, confetti, and Go online unlocks. Set the limit back:
   ```sql
   update campuses set debt_limit = 50 where code = 'UCC';
   ```
   Admins can record cash a runner handed over:
   ```sql
   select admin_adjust_ledger('<runner-user-id>', -10, 'Cash paid to admin');
   ```

## 6. Database tests (optional)
```powershell
cd supabase\tests
npm test        # 33 + 59 + 28 + 37 checks
```

## Before going live
* Paystack: switch to **Live** keys (`sk_live_…`), update the secret and the live
  webhook URL, then `npx supabase secrets set PAYSTACK_SECRET_KEY=sk_live_…`.
* Google Play treats "full-screen notifications" as a special permission: in the
  Play Console declaration, describe it as *incoming delivery requests that must be
  answered within 20 seconds, like a call*.

---

# Milestone 7: admin dashboard, statuses, announcements

## 1. Database + packages
```powershell
cd D:\AndroidProjects\runit
npx supabase db push        # applies 20261126090000_admin_stories_announcements.sql
flutter pub get             # adds video_player (video statuses)
```
The migration also creates a public **media** storage bucket (status photos and
videos, announcement images). If `db push` prints a warning about storage
policies, add them in **Dashboard → Storage → Policies → media**:
* SELECT for everyone: `bucket_id = 'media'`
* INSERT / UPDATE / DELETE for authenticated: `bucket_id = 'media' and public.is_any_admin()`

## 2. Make yourself super admin
Use the email of an account you already created in one of the apps:
```sql
insert into admin_roles (user_id, campus_id)
select id, null from auth.users where email = 'YOUR-EMAIL@gmail.com'
on conflict do nothing;
```
(`campus_id = null` means every campus. Add campus-only admins later from the
dashboard's **Admins** page.)

If that account only uses Google sign-in, either sign in with **Continue with
Google** on the dashboard (step 4) or set a password for it under
**Authentication → Users → … → Send password recovery**.

## 3. Run the dashboard
```powershell
cd apps\runit_admin
copy .env.example .env.local
notepad .env.local          # paste your SUPABASE_URL and publishable key (same as env.json)
npm install
npm run dev                 # open http://localhost:5173
```

## 4. Google sign-in on the web (optional)
Supabase → **Authentication → URL Configuration → Redirect URLs**, add:
`http://localhost:5173` and later `https://admin.runitgh.com`.
Google Cloud → your **Web** OAuth client → Authorized JavaScript origins: same two.

## 5. Push for announcements
```powershell
npx supabase functions deploy announce --no-verify-jwt
npx supabase functions deploy push --no-verify-jwt      # redeploy: it now shares code with announce
```
Phones subscribe to their campus automatically the next time the app opens.

## 6. Try it
* **Overview**: today's numbers count up, 14-day chart, live orders, approve runners inline.
* **Live map**: open the runner app on a phone, go online and walk: the dot glides on
  the dashboard. On a delivery it turns amber with a line to the next stop (A or B).
* **Statuses**: post a text status → open the customer app → a ring with a spinning
  gradient appears on Home. Tap it: progress bars, tap left/right, hold to pause,
  double-tap for a heart, swipe down to close, swipe sideways for the next ring (3D cube).
  Back on the dashboard the view and like counts climb. Raise **Boost** to add to them.
* **Announcements**: a *Popup* shows once when the app opens; a *Banner* sits on Home
  until swiped away. "Also send a push" notifies every phone on the campus.
* **Campus settings**: change prices and hours; **Redraw** the delivery area by
  clicking corners on the map.
* **Campus places**: click the map to add halls and joints; the app's map search finds them.

## 7. Deploy the dashboard (Hostinger)
```powershell
cd apps\runit_admin
npm run build
```
Create a subdomain (e.g. `admin.runitgh.com`) and upload **everything inside `dist`**
(including the hidden `.htaccess`, which makes page refreshes work) to its folder.
Add the subdomain to the redirect URLs in step 4.

---

# Milestone 8: Marketplace, smoother statuses, 120 Hz

## 1. Database + packages
```powershell
cd D:\AndroidProjects\runit
npx supabase db push            # applies 20261127090000_marketplace.sql
cd packages\runit_core; flutter pub get; cd ..\..
cd apps\runit_user;     flutter pub get; cd ..\..
cd apps\runit_runner;   flutter pub get; cd ..\..
```
`flutter_displaymode` is new (it asks Android for the screen's highest refresh rate).

If `db push` says something already exists, the earlier migrations were run by hand:
mark them applied with `npx supabase migration repair --status applied <version>` and push again.

## 2. Add shops (admin dashboard → Marketplace)
1. **New shop**: name, kind (Food, Printing, Gadgets…), phone for the runner, where on
   campus, opening hours, cover photo and logo. Click the small map (or drag the pin)
   to set where runners pick up.
2. Open the shop → **Add item**: up to 8 photos (drag to reorder; the first is the
   cover), price, optional old price (shown struck through with "−14%"), unit
   ("per pack", "per page"), description.
3. **Boost** on a shop or item adds views and likes on top of the real ones. The
   hint under each box shows real vs. shown numbers.
4. Switches on each card: **Open** (closed shops can be browsed, not ordered from),
   **In app** (hide without deleting), **In stock** per item.

## 3. Try it in the customer app
* New **Shop** tab (Home · Shop · Orders · Account). Search, kind chips, auto-sliding
  **Top picks**, shop cards, and an item grid.
* Item cards: swipe the photos, double-tap to like (heart burst), views count up,
  likes roll. **View more** grows into the item page and shrinks back on close.
* Item page: gallery with thumbnails, tap a photo for full screen (pinch to zoom,
  drag down to close), quantity, note for the shop, **Add to cart**.
* Shop page: cover with parallax, like the shop, menu grid.
* Cart (one shop at a time; adding from another shop asks first) → delivery spot →
  **Place order**. The price comes from the database, not the phone. The runner gets
  the order like any other, with a tick-list of the items and the shop's phone.
* Home also shows a "From the Marketplace" strip once shops have items.

## 4. Statuses and refresh rate
* The progress bars at the top of a status now fill as each slide plays.
* Closing a status shrinks it back into its ring (no more shake), and the ring then
  fades to grey with a little pop.
* On Android phones with 90/120 Hz screens the apps now ask for the highest rate at
  start. Some phones (LTPO panels, battery saver) still decide for themselves.

## 5. Database tests (optional)
```powershell
cd supabase\tests
npm install
npm test        # 6 suites, including marketplace
```

---

# Milestone 9: parcel privacy, buying lock, runner ratings

```powershell
npx supabase db push        # applies 20261228210000_parcel_privacy_buying_ratings.sql
```
* **Pickup & drop** phone numbers are no longer on the order. The assigned runner
  sees them during the delivery (`order_parcel_phones`); admins always can.
* **I'm buying now** (runner) calls `start_buying`. After that the customer can't
  cancel. Giving the order back clears it, and admins can still cancel.
* **Ratings**: customers rate once per delivered order. Runners see their average
  only; comments are for admins.
