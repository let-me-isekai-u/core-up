# Google Sign-In — iOS / Android configuration

Core-Up uses `google_sign_in` 7.x and `Google.Apis.Auth` for Google ID-token
authentication. The interactive sign-in is an owner acceptance step.

## Google Cloud

Create/configure the OAuth consent screen and authorized test users as needed.
Create three appropriate OAuth client configurations in the same project:

- iOS: actual bundle identifier `com.coreup.coreUpMobile`.
- Android: actual application ID `com.coreup.core_up_mobile`; register the real
  development/release signing SHA-1/SHA-256 fingerprints for the intended builds.
  The owner can inspect the chosen keystore with `keytool -list -v -keystore PATH`.
- Web/server: use its client ID as the audience for backend ID tokens.

The ID-token flow does not require a client secret in Flutter. Keep all private
credentials outside Git. Do not configure macOS Desktop; the service rejects
non-iOS/Android platforms. Transitive web/macOS plugin packages are SDK packaging,
not additional Core-Up platform support.

## iOS

After obtaining actual values, the owner can configure Info.plist with:

```sh
python3 tools/auth/configure_google_ios.py \
  --ios-client-id "$GOOGLE_IOS_CLIENT_ID" \
  --web-client-id "$GOOGLE_SERVER_CLIENT_ID"
```

The current iOS configuration supplies `GIDClientID`, `GIDServerClientID`
and the reversed iOS client ID in `CFBundleURLTypes`. The app reads these
through the SDK, so its local Simulator launch does not need OAuth defines.
Use the script above only when switching to a different client configuration.

## Android

Register package/signing certificates in Google Cloud and pass the real Web
client ID via `GOOGLE_SERVER_CLIENT_ID`. This integration uses explicit
serverClientId initialization, so a fabricated google-services.json is unnecessary.
Check the actual signing flavor; a matching package name with a wrong certificate
will not authenticate. Native CocoaPods/Gradle resolution and device build remain
owner verification steps; no Simulator/Emulator/build ran here.

## Backend

Configure the explicit audience allowlist, e.g. environment variable
`Google__ClientIds__0` with the real Web OAuth client ID used by Flutter. Add more
indices only for independently trusted client IDs that actually issue this app's
tokens. Empty configuration returns 503. Startup does not invent credentials.
Production API_BASE_URL must use HTTPS; Flutter only allows HTTP for loopback /
Android host bridge in debug builds.

`POST /api/auth/google` takes `{idToken}`. The Google library verifies signed token,
issuer, audience and expiry with Google's public certificates. Additional checks
require subject, valid verified email and accepted issuer. No tokeninfo debug
endpoint or unverified Base64 claims are used.

Identity mapping uses unique (Provider, ProviderSubject), and unique
(UserId, Provider). An existing subject resolves the original Core-Up account even
if Google's email changes; no IDs/history are replaced. For a new identity without
email conflict, create a normal User with a random valid `g_…` username and NULL
PasswordHash. Password login rejects null/empty hashes. Google's verified Gmail /
Workspace email satisfies email verification; third-party Google email addresses
still use Core-Up email ownership verification because Google may not remain
mailbox-authoritative. No fake password or Premium/Admin grant is created.

Email collisions return a clear 409 and never merge. Authenticated users may use
Profile → Liên kết Google: current Core-Up password + verified Core-Up email +
verified Google ID token with the same email are required by
`POST /api/auth/google/link`. Unique constraints and TokenVersion concurrency guard
linking races. Successful linking invalidates sessions; sign in again. No unlink
endpoint exists. Google-only accounts continue to use Google. Email reset applies
to accounts with an existing Core-Up password.

Flutter initializes the v7 singleton once per successful initialization, observes
authentication events, uses user-initiated authenticate and reads ID token. The Core-Up access and refresh tokens are saved in secure storage. The backend
rotates refresh tokens once per use, stores only their hashes, and uses the
existing TokenVersion check when a password reset or change revokes sessions. Google cancellation returns
to auth without creating a session; SDK/network/config/token/conflict errors allow
retry. Existing Guest, password registration/login, recovery and questionnaire
routes are retained. A backend failure never becomes fake Google success.

## Schema and manual checks

Apply the Core-Up migrations before running the updated backend. The
`RefreshSessions` migration adds a table for refresh-token hashes and expiry.
Use the normal local EF workflow from the repository root.

```sh
ASPNETCORE_ENVIRONMENT=Development dotnet ef database update \
  --project src/CoreUp.Infrastructure --startup-project src/CoreUp.Api
dotnet run --project src/CoreUp.Api --launch-profile http
```

Start the iOS Simulator and run Flutter from `mobile`. Verify the Google
account picker, sign-in, logout and repeat sign-in, including a matched tier.

## Gmail SMTP for local Development

From your own Terminal at the repository root:

```sh
python3 tools/auth/configure_gmail_smtp.py
```

Enter the sending Gmail address and its App Password into the hidden prompts.
The script writes Development User Secrets outside the repository and enables
registration OTP. Gmail uses port 587 with STARTTLS. Restart the Development
API after changing the settings. Remove any stale process-level `Smtp__*` or
`Auth__RequireRegistrationOtp` overrides before running with these secrets.
For a separate Mailpit process, set `Smtp__Host=localhost`, `Smtp__Port=1025`,
`Smtp__EnableSsl=false`, `Smtp__From=noreply@coreup.local` and blank SMTP
credentials in the process environment, or run Development without Gmail
User Secrets configured for that process.

To verify delivery, register or request a password reset for an eligible test
account and check the recipient inbox. API acceptance queues the email and
does not imply delivery. With SMTP diagnostic level Debug, the sender logs only
whether the server accepted a message, without the OTP, address or credentials.

Official references consulted 24/10/2026:
- https://pub.dev/packages/google_sign_in
- https://pub.dev/packages/google_sign_in_ios
- https://pub.dev/packages/google_sign_in_android
- https://developers.google.com/identity/sign-in/ios/backend-auth
- https://developers.google.com/identity/openid-connect/openid-connect
- https://docs.cloud.google.com/dotnet/docs/reference/Google.Apis/latest/Google.Apis.Auth.GoogleJsonWebSignature.ValidationSettings
- https://www.nuget.org/packages/Google.Apis.Auth/1.77.0
