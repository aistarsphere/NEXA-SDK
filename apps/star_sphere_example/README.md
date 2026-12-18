# Star Sphere SDK: generic example

A minimal host app for any company. It depends only on `star_sphere_sdk` (plus `permission_handler` for the
microphone prompt) and contains no client-specific code.

| Shows | Where |
|---|---|
| Configuration (`StarSphereConfig`, application id, gateway) | `lib/main.dart` |
| Host credential provider: your backend mints the token | `lib/auth/company_backend_auth_provider.dart` |
| Offline demo provider (fake tokens, no secrets) | `lib/auth/demo_auth_provider.dart` |
| Managed chat widget (`client.chatView()`) | `lib/home.dart` (Chat tab) |
| Headless chat (`client.createChat()`) | `lib/screens/headless_chat_screen.dart` |
| Live voice (`client.voice`, `client.voiceView()`) | `lib/screens/voice_screen.dart` |
| Conversation list and restore | `lib/screens/conversations_screen.dart` |
| Auth state, SDK errors, sign-out, user switch | `lib/home.dart` (app bar) |
| OS permissions through `NexaPermissionHandler` | `lib/permissions.dart` |

## Run

Offline demo (mock chat and voice, no backend):

```sh
flutter run
```

Against a Star Sphere gateway, with your backend minting tokens:

```sh
flutter run \
  --dart-define=STAR_SPHERE_GATEWAY=https://gateway.example.com/nexa/api \
  --dart-define=STAR_SPHERE_APP_ID=app_... \
  --dart-define=COMPANY_TOKEN_ENDPOINT=https://api.example.com/star-sphere/token \
  --dart-define=COMPANY_DEV_SESSION=<your app's own dev session token>
```

`COMPANY_DEV_SESSION` stands in for your login flow; a real app reads its own session from its auth layer. No Star
Sphere secret ever ships in the app.
