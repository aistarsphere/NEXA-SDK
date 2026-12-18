# Notes for SDK hosts — effective voice configuration (2026-11-25)

One API addition needs host action only if you implement `VoiceProvisioner` yourself. Everything else is
additive. Details: `docs/voice/flutter-voice-sdk.md` → "Effective configuration".

**Contract status:** the gateway route and the `effective_config` field are a **proposed** contract, being
implemented in the gateway in parallel. The SDK is built against it and covered by unit tests with
hand-written payloads; it has **not** been run against a deployed gateway.

## 1. `VoiceProvisioner.effectiveConfig` (new interface method)
`effectiveConfig(String voiceSessionId) → Future<VoiceEffectiveConfig>` performs
`GET /v1/sdk/voice/sessions/{id}/config`.

**What to change:** only hosts that **implement** `VoiceProvisioner` (custom provisioners passed through
`NexaOverrides.voiceProvisioner`, test fakes). Delegate to your gateway, or throw a `ServerException` with
`statusCode: 404` if you have no such route; the SDK then shows the configuration as unavailable and the call
is unaffected. `MockVoiceProvisioner` already implements it (404 unless a test scripts
`serverEffectiveConfig`; `effectiveConfigOnCreate` scripts the create response).

## 2. New, additive API (no change required)
* `NexaVoiceController.effectiveConfig` (`ValueListenable<NexaVoiceEffectiveConfigState>`),
  `refreshEffectiveConfig()`, `getEffectiveConfig(voiceSessionId)`.
* `VoiceEffectiveConfig` and its parts (`VoiceConfigurationRef`, `VoiceModelRef`, `VoiceTtsRef`,
  `VoiceIsolationConfig`, `VoiceIsolationRuntime`, `VoiceIsolationRuntimeState`), `VoiceGrant.effectiveConfig`.
* `NexaEffectiveConfigStatus`, `NexaEffectiveConfigUnavailableReason`.
* `NexaVoiceOptions.effectiveConfigFollowUp` (default 5 s; `Duration.zero` disables the second read).

## 3. Platforms
Pure Dart: no platform channel, plugin, permission or manifest change. Nothing to do for Android or iOS.
