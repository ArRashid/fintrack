import 'dart:convert';

/// In-app Google Sheets config: a spreadsheet ID (or URL) plus the
/// service-account JSON uploaded in the Setup tab. The JSON is kept
/// only on-device (secure storage) — never in the repo or the APK.
class SheetConfig {
  const SheetConfig({required this.spreadsheetId, required this.credentialsJson});

  final String spreadsheetId;
  final String credentialsJson;

  bool get isConfigured =>
      spreadsheetId.isNotEmpty && credentialsJson.isNotEmpty;

  /// The service-account e-mail that an existing sheet must be shared with.
  String? get serviceAccountEmail {
    try {
      final decoded = jsonDecode(credentialsJson);
      return decoded is Map ? decoded['client_email'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  /// Accepts a docs.google.com URL or a bare spreadsheet ID.
  static String parseSpreadsheetId(String input) {
    final match = RegExp(r'/spreadsheets/d/([a-zA-Z0-9_-]+)').firstMatch(input);
    if (match != null) return match.group(1)!;
    final trimmed = input.trim();
    return trimmed.isNotEmpty && !trimmed.contains('/') ? trimmed : '';
  }
}
