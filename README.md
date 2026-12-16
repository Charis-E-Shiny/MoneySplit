# Paisa Vasool

**Pool. Optimize. Pay. Together.**

Paisa Vasool is an Android app prototype for organizing shared group expenses. Members can track a shared ledger, compare sample payment offers, and vote on proposed purchases. The project is built with Flutter and Firebase.

> **Project status:** This repository is a prototype, not a production wallet or payment service. Payments are simulated, offers are sample data, and the Firestore rules need a security review before use with real users or financial data. See [Security](SECURITY.md) and [Going live](#before-a-public-release).

## Screenshots

No genuine app screenshots are checked in yet. There was no Android device or emulator available when this README was updated, so screenshots have not been fabricated. See [`docs/screenshots/README.md`](docs/screenshots/README.md) for the agreed capture filenames and privacy checklist.

## What it does

- **Contacts & groups (WhatsApp-style):** Pick friends from your phone contacts to create a group or add members. Contacts already on Paisa Vasool are matched by a SHA-256 hash of their number (`/phones/{hash}`); everyone else gets a one-tap WhatsApp/SMS invite. Users add their own mobile number from the home banner or profile.
- **Group chat:** Each group has a real-time chat. Contributions, payment requests, votes and payments are posted into the chat as cards. The home screen lists groups like chats, with last message and unread markers.
- **Group ledger:** Create or join a group, set a spending limit, and track member contributions and group balances.
- **Payment requests:** Submit a purchase for group voting; approved requests can be recorded in the demo ledger.
- **Payment optimizer:** Looks up current card, UPI and wallet offers for a purchase using Gemini with Google Search, links each offer's source, and compares them with Direct UPI. With no offers found (or no Gemini key), Direct UPI at full price is shown.
- **Discover:** Real deals from an affiliate network's deal/coupon feed when `DEALS_FEED_URL` is set (JSON or CSV; common field names such as title, store, link, image, coupon code, discount and expiry are matched automatically), with coupon codes you can copy and expiry dates. Gemini only writes a short tip, without web search, and the tip is hidden if the quota runs out. Without a feed, Discover falls back to live deals found by Gemini with Google Search for the group's category and balance, with an AI suggestion, the page's preview photo and a link to the source. Results are cached for 30 minutes; pull down to refresh. Prices come from web pages and can change.
- **Savings:** View recorded savings and group spending summaries.
- **Ask PV:** Ask questions about a group's balance or payment options. With a Gemini key it answers using live Google Search and lists its sources; without one, a small offline assistant answers balance and savings questions.
- **Authentication:** Sign in with email/password or Google through Firebase Authentication. Apple sign-in is present in the code but requires platform and provider configuration.

## Technology

- Flutter / Dart
- Firebase Authentication
- Cloud Firestore
- Firebase Analytics package
- Google Sign-In
- Optional Gemini API integration

## Requirements

- Flutter SDK with Dart 3.3 or later
- Android Studio and an Android SDK for Android builds
- A Firebase project for authentication and Firestore-backed app data

Check your local setup with:

```shell
flutter doctor
```

## Get started

1. Clone the repository and install its Dart dependencies:

   ```shell
   git clone https://github.com/Charis-E-Shiny/MoneySplit.git
   cd MoneySplit
   flutter pub get
   ```

2. Create a local environment file from the template:

   ```powershell
   Copy-Item .env.example .env
   ```

   On macOS or Linux, use `cp .env.example .env`.

3. Configure Firebase:
   - Create a Firebase project and register an Android app with application ID `com.paisavasool.paisa_vasool`.
   - Enable Email/Password and Google under **Authentication → Sign-in method**. For Google sign-in, register the Android signing certificate fingerprints in Firebase.
   - Create a Cloud Firestore database.
   - Set the required Firebase values in `.env` using the Firebase project settings and Android app configuration.
   - Review `firestore.rules` before publishing rules. The current rules are a prototype starting point, not a production security policy.

4. Configure optional integrations in `.env`:
   - `GOOGLE_WEB_CLIENT_ID` is used by Google sign-in.
   - `GEMINI_API_KEY` enables Ask PV, live Discover deals and live payment offers. `GEMINI_MODEL` defaults to `gemini-flash-latest`.
   - Optional `GEMINI_API_KEY_CHAT`, `GEMINI_API_KEY_DISCOVER` and `GEMINI_API_KEY_OFFERS` give each feature its own key; the app falls back to the other keys when one hits its quota (429). Quota is per Google Cloud project, so use keys from different projects.
   - `DEALS_FEED_URL`, `DEALS_FEED_NAME`, `DEALS_FEED_HEADER`: your affiliate network's deal feed for Discover (for example an INRDeals or Cuelinks publisher account with API/feed access activated). The token in this URL ships inside the app like other `.env` values; move the fetch to a backend before a public release.
   - `PAYMENT_MODE`: `demo` (default) only records contributions; `test` opens Razorpay Checkout for **Add money** using `RAZORPAY_KEY_ID`, which must be a test key (`rzp_test_…`). `live` is refused until server-side order creation and signature verification exist. Paying merchants from the pool stays simulated in every mode. Never put the Razorpay Key Secret in `.env` or the app.

   The required Firebase values are listed in [`.env.example`](.env.example). The app reads `.env` as a bundled Flutter asset; fully restart or rebuild after changing it.

5. Run checks and launch on a connected Android device or emulator:

   ```shell
   flutter analyze
   flutter test
   flutter run
   ```

**Phone verification (SMS):** In Firebase console → Authentication → Sign-in method, enable **Phone**. Add your app's SHA-1 and SHA-256 fingerprints under Project settings → Your apps (the same ones Google sign-in needs). Sending real SMS may require the Blaze plan; for free testing add test numbers with fixed codes under Phone → *Phone numbers for testing*. Only numbers verified this way can be registered for contact matching; the Firestore rules check the hash against the verified number on the sign-in token.

**Google Contacts sync (optional):** In Google Cloud console for the same project, enable the **People API** and add the `contacts.readonly` scope to the OAuth consent screen. Until Google verifies the app, only accounts listed as test users can connect, and they will see an "unverified app" notice. Phone contacts (which usually already include Google contacts synced to the device) work without this.

**Deploy the Firestore rules** after pulling these changes, or contact sync and chat will fail with permission errors: open Firebase console → Firestore Database → Rules, paste [`firestore.rules`](firestore.rules) and publish (or run `firebase deploy --only firestore:rules` in a Firebase-initialised project).

If a required Firebase value is missing, the app displays a setup screen. Never commit `.env` or put production secrets in a mobile app bundle.

## Build

To build an Android ARM64 APK for local testing:

```shell
flutter build apk --release --target-platform android-arm64
```

The output is `build/app/outputs/flutter-apk/app-release.apk`. **Do not distribute this artifact as a production release yet:** the checked-in Gradle configuration signs release builds with the debug key. Configure and protect a release keystore, verify the signing setup, and test the release build before publishing.

## Before a public release

This repository is not ready to handle real money or sensitive financial data. At minimum:

- **Payments:** `lib/services/payment_gateway.dart` uses Razorpay Checkout in test mode for contributions (client-side only, no signature verification), simulates merchant payouts, and rejects live mode. Test-mode payments made without an order may be auto-refunded by Razorpay if not captured. A real integration needs a trusted backend to create orders and verify provider signatures. Do not treat Firestore ledger entries as proof of payment.
- **Security rules:** The current `firestore.rules` lets any signed-in user read group documents (to support invite lookup) and allows broad member writes. Redesign and test rules to enforce least privilege, validate all fields and transitions, and protect invite codes before onboarding real users.
- **Secrets:** `.env` is bundled into the application and can be extracted from an APK. Firebase client configuration is not an authorization boundary; secure access with Firebase rules and provider restrictions. Do not ship a Gemini key in the app; proxy AI requests through a secured backend.
- **Offers:** Discover deals and optimizer offers are found by an AI model from web search results. They can be outdated or misread, so the app links every source and tells users to confirm on the merchant's site. For guaranteed offers, use partner data feeds. Google Search grounding has its own quota and billing on the Gemini API.
- **Release:** Configure app signing, app-store metadata, crash/analytics settings, supported-device testing, and operational monitoring.
- **Privacy and compliance:** Review [`PRIVACY.md`](PRIVACY.md), complete its release checklist, and obtain appropriate legal and regulatory review for the markets in which the app will be offered.

## Project layout

```text
lib/
  data/          Sample Discover deals
  screens/       Authentication, groups, requests, savings, and other UI
  services/      Firebase access, authentication, payment hook, AI, optimizer
  env.dart       Environment/configuration access
  models.dart    Group, payment request, and transaction models
android/         Android application and Gradle configuration
test/            Dart and Flutter tests
docs/screenshots/ Screenshot capture guidance
firestore.rules  Prototype Firestore security rules
.env.example    Local configuration template
```

## Contributing

Bug reports, documentation fixes, and code contributions are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) before opening a change. Please do not include credentials, personal financial data, or screenshots containing real account information in issues or pull requests.

## Security

Please report suspected vulnerabilities privately rather than posting exploit details publicly. See [`SECURITY.md`](SECURITY.md) for reporting guidance.

## Privacy

See [`PRIVACY.md`](PRIVACY.md) for the current code-level data summary and the actions required before publishing a user-facing privacy notice.

## License

This project is licensed under the [MIT License](LICENSE).
