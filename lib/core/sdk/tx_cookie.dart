/// A QQ Music web session, as captured by the login page the app hosts.
///
/// [raw] is sent verbatim as the `Cookie` header. [uin] matters just as much:
/// the vkey request has to echo the account id, otherwise QQ answers as an
/// anonymous visitor and refuses every VIP quality even though the session key
/// is valid.
class TxCookie {
  const TxCookie._(this.raw, this._values);

  final String raw;
  final Map<String, String> _values;

  static const _uinNames = ['uin', 'p_uin', 'qqmusic_uin', 'wxuin'];
  static const _keyNames = ['qm_keyst', 'qqmusic_key', 'p_skey'];

  /// Numeric QQ number, or empty when the cookie carries none.
  String get uin {
    for (final name in _uinNames) {
      final value = (_values[name] ?? '')
          .replaceFirst(RegExp('^[A-Za-z]+'), '')
          .trim();
      if (RegExp(r'^\d{4,}$').hasMatch(value)) return value;
    }
    return '';
  }

  /// The session key QQ uses to look up the account's entitlements.
  String get key {
    for (final name in _keyNames) {
      final value = (_values[name] ?? '').trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  /// A cookie without both pieces still works anonymously, so the app treats it
  /// as logged out rather than pretending 320k is available.
  bool get isLoggedIn => uin.isNotEmpty && key.isNotEmpty;

  /// `尾号 1234`-style label, so the settings row identifies the account
  /// without printing the whole number.
  String get maskedUin {
    final value = uin;
    if (value.isEmpty) return '';
    if (value.length <= 4) return value;
    return '尾号 ${value.substring(value.length - 4)}';
  }

  Map<String, String> get values => Map.unmodifiable(_values);

  static TxCookie? parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final values = <String, String>{};
    for (final part in text.split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      final name = part.substring(0, index).trim().toLowerCase();
      if (name.isEmpty) continue;
      values[name] = part.substring(index + 1).trim();
    }
    if (values.isEmpty) return null;
    return TxCookie._(text, Map.unmodifiable(values));
  }

  /// Builds the cookie string from what the WebView's cookie jar holds.
  static TxCookie? fromMap(Map<String, String> cookies) {
    final pairs = <String>[
      for (final entry in cookies.entries)
        if (entry.key.trim().isNotEmpty) '${entry.key}=${entry.value}',
    ];
    if (pairs.isEmpty) return null;
    return parse(pairs.join('; '));
  }
}
