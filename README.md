# Focus 2027

A Flutter starter app for the user's 2027 SPM study routine. It is a native Flutter app (not an HTML/web app) targeting Android and iPadOS, with local-first records and optional Supabase cloud sync.

## Included
- Today dashboard with a 120-minute daily self-study target
- Editable daily tasks (title, subject, date, optional time)
- Focus timer presets: 25, 50, 60 and 120 minutes
- Timer completion notification (Android/iOS; OS permission and exact-alarm behavior may vary)
- Weekly Sunday–Saturday timetable with editable custom entries
- Local persistence using SharedPreferences
- Supabase account sign-in and cloud sync
- Simple last-write-wins conflict resolution based on `updated_at`

## Important implementation notes
This is a source project scaffold. Flutter platform folders (android/ and ios/) should be generated on the developer's machine with `flutter create .` after installing Flutter. The app has not been compiled or device-tested in this environment.

## 1. Install Flutter
Install the Flutter SDK and Android Studio on Windows. For iPad builds, Apple requires Xcode on macOS for signing and building the iOS app. You can still edit the same Flutter source on Windows and build the iPad version on a Mac or supported cloud macOS build service.

## 2. Generate platform folders and fetch packages
From this folder:

```bash
flutter create . --platforms=android,ios
flutter pub get
```

If `flutter create` overwrites `lib/main.dart`, restore this project's `lib/main.dart` afterward.

## 3. Set up cloud sync (Supabase)
1. Create a Supabase project.
2. Open `supabase/schema.sql` and run it in the Supabase SQL Editor.
3. In Supabase Project Settings -> API, copy the Project URL and anon/public key.
4. Configure the app before `runApp` in `lib/main.dart` by adding:

```dart
await Supabase.initialize(
  url: 'YOUR_SUPABASE_PROJECT_URL',
  anonKey: 'YOUR_SUPABASE_ANON_KEY',
);
```

5. Create an account in Supabase Authentication (or enable email sign-up in the Supabase Auth settings). This starter includes sign-in; create the account through the Supabase dashboard initially, or add a sign-up screen.
6. Sign in on each device with the same account. Records sync when the app opens/resumes, after edits, and approximately every 45 seconds while the app is open.

The anon/public key is designed for client apps; never put a Supabase service-role key in the app. Row Level Security is enabled and restricts records to the signed-in user.

## 4. Notifications
The timer schedules a local notification. Android may require notification permission and, depending on OS version and exact-alarm policy, exact alarm permission. iPadOS requires notification permission. Users must allow notifications in system settings. A scheduled notification can still be delayed by operating-system power management.

After generating platform folders, follow the current `flutter_local_notifications` setup instructions for Android manifest permissions and iOS notification capabilities if required by the package version resolved by `flutter pub get`.

## 5. Build Android
```bash
flutter run
# or
flutter build apk --release
```

## 6. Build iPad
Use a Mac with Xcode:
```bash
flutter build ios --release
```
Then sign and install through Xcode/TestFlight. Windows alone cannot produce a signed iPadOS app because Apple's iOS toolchain requires macOS/Xcode.

## Sync behavior and limitations
- Local records remain available without internet.
- Cloud sync merges records by ID and uses the newest `updated_at` value (last-write-wins).
- Deletions are represented as tombstones so they propagate to other devices.
- This first version does not implement a full conflict-resolution UI, encrypted export, account registration UI, or push notifications. Timer completion is a local notification, not a remote push notification.
- Do not run simultaneous edits to the same record on two offline devices for long periods; the most recently timestamped version will win.

## Data categories
- `task`: daily task and completion state
- `schedule`: custom weekly timetable item
- `session`: completed focus session
