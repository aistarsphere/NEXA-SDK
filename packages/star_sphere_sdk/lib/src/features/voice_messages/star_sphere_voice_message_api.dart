import 'dart:typed_data';

/// The REST calls a voice message needs beyond `POST /messages`
/// (Engine guide "Voice messages in text chat" §1 and §6). Implemented by
/// `StarSphereSdkClient`; a seam for tests and development previews.
abstract interface class StarSphereVoiceMessageApi {
  /// `POST /v1/sdk/conversations/{id}/assets` with `Content-Type:
  /// audio/wav` and the raw WAV bytes; returns the asset id (`ast_*`).
  /// [onProgress] gets the sent fraction; completing [cancel] aborts.
  Future<String> uploadVoice(
    String conversationId,
    Uint8List wav, {
    void Function(double sent)? onProgress,
    Future<void>? cancel,
  });

  /// `GET /v1/sdk/assets/{id}/content` (owner only, always a download).
  Future<Uint8List> voiceContent(String assetId);
}
