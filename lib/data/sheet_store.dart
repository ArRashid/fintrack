import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'sheet_config.dart';

/// Persists the Sheet URL/ID and the uploaded service-account JSON
/// in encrypted on-device storage. Nothing leaves the phone.
class SecureSheetStore {
  SecureSheetStore({FlutterSecureStorage? storage})
      : _storage = storage ?? FlutterSecureStorage();

  static const _idKey = 'ledger_sheet_id';
  static const _jsonKey = 'ledger_sheet_credentials_json';

  final FlutterSecureStorage _storage;

  Future<SheetConfig?> read() async {
    final id = await _storage.read(key: _idKey);
    final json = await _storage.read(key: _jsonKey);
    if (id == null || json == null || id.isEmpty || json.isEmpty) {
      return null;
    }
    return SheetConfig(spreadsheetId: id, credentialsJson: json);
  }

  Future<void> write(SheetConfig config) async {
    await _storage.write(key: _idKey, value: config.spreadsheetId);
    await _storage.write(key: _jsonKey, value: config.credentialsJson);
  }

  Future<void> clear() async {
    await _storage.delete(key: _idKey);
    await _storage.delete(key: _jsonKey);
  }
}
