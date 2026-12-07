# Safeer store submission preparation

Prepare separate Passenger and Driver records in each store.

| App | Package and proposed bundle ID | Play short description |
| --- | --- | --- |
| Safeer Passenger | sd.safeer.booking | Find bus trips, reserve seats and keep your tickets in one place. |
| Safeer Driver | sd.safeer.driver | Manage assigned trips, scan tickets and record passenger boarding. |

## Listing copy

**Safeer Passenger.** Find published bus trips from participating companies, compare schedules, and reserve available seats. Follow the payment options offered by your operator. When payment is confirmed, find your ticket and boarding details in My Trips.

**سفير للركاب.** ابحث عن رحلات الحافلات المنشورة لدى الشركات المشاركة، وقارن المواعيد واحجز المقاعد المتاحة. استخدم طرق الدفع التي توفرها الشركة. بعد تأكيد الدفع، تجد تذكرتك ومعلومات الصعود في «رحلاتي».

**Safeer Driver.** Sign in with the account your transport company provides. Open an assigned trip, verify Safeer tickets, record boarding, and update trip progress. Share the bus location with your company when you choose to enable it during an assigned trip.

**سفير للسائقين.** سجّل الدخول بالحساب الذي توفره شركة النقل. افتح رحلة مكلّفاً بها، وتحقق من تذاكر سفير، وسجّل صعود الركاب وحدّث سير الرحلة. يمكنك مشاركة موقع الحافلة مع شركتك أثناء رحلة مكلّف بها.

## Build and upload

- **Google Play.** Run `npm run mobile:build -- --store`. The two signed app bundles are generated under `build/app/outputs/bundle/release` inside the Flutter apps. This handoff uses `mobile/releases/play/` for the local bundles and checksum manifest. The directory is ignored by Git. Play builds omit the direct-install permission and do not use the GitHub app updater. Confirm the Play App Signing key choice before enrolling existing Android package IDs if direct-install users need compatible updates. Keep signing material private.
- **Apple App Store.** On a Mac with Xcode 26 or later, select the verified Apple Developer team for each Runner target, register the two bundle IDs, and run `flutter build ipa --release --dart-define=SAFEER_STORE=true` from each app. Verify on an iPhone and through TestFlight. Test Keychain storage and Face ID, Passenger document selection and upload, Driver QR scanning, and foreground-only location sharing. This Windows environment cannot validate a signed iOS archive.
- **Store graphics.** See `mobile/store-assets` for the Play icon and feature graphics. Local English screenshots from the Flutter fixtures are under `mobile/releases/play/draft-screens/`. Capture final screenshots from the actual release builds with fictional data. Use trip search, seat selection and My Trips for Passenger, and assigned trips, ticket checks and boarding for Driver. Keep Arabic and English screens available for the selected listings.

## Review setup

Prepare an isolated reviewer company with a fictional future trip, an assigned Driver test account, and a sample ticket QR. Give the stores private test credentials and steps to test booking, ticket verification and boarding without a real transfer or cash payment. Keep the HTTPS backend and review trip available through review. Keep credentials and real passenger or payment data out of Git and listing screenshots.

Use the public privacy policy and deletion pages at https://safeer.mohbaba.online/privacy and https://safeer.mohbaba.online/account-deletion. Verify both public URLs from a reviewer network before submission. Confirm the publisher’s support email and launch countries. The current Flutter Passenger app uses reservations without in-app account creation. Verify the existing web account deletion flow if the store listing links to it.

## Privacy form drafts

- Passenger uses traveller names and phone numbers, reservation and ticket history, and optional payment-proof uploads. The picker gives the app access to the chosen file. Confirm proof retention and what the actual release uploads.
- Driver uses company-issued credentials, camera scanning, ticket and boarding records, and company-only location sharing when enabled. Prepare the Play foreground-service declaration and a video showing location sharing start, the Android notification, and how the driver stops sharing.
- Confirm whether Crashlytics is enabled in the actual bundles before filing Data safety or App Privacy. Check the iOS archive’s privacy manifests and required-reason API report on the Mac.
- Bus fares pay for a physical service. Document cash at the station and external transfer in the review notes so reviewers can distinguish those fares from digital purchases.

## Publisher inputs

Confirm the legal publisher and registration country, personal or company accounts, D‑U‑N‑S status if applicable, displayed app names, public support email and launch countries. Arrange role-based access to Play Console and App Store Connect, a Mac with Xcode and an iPhone, and an isolated review company or environment. Keep passwords and private signing keys out of chat.
