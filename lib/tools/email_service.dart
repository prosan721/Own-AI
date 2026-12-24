import 'dart:convert';

import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../security/banking_blocker.dart';

enum EmailProviderMode { gmailApi, imapSmtp }

class EmailSummary {
  const EmailSummary({
    required this.id,
    required this.from,
    required this.subject,
    required this.snippet,
    required this.date,
    required this.provider,
    this.threadId,
    this.imapMessage,
    this.isSensitiveRedacted = false,
  });

  final String id;
  final String from;
  final String subject;
  final String snippet;
  final DateTime date;
  final EmailProviderMode provider;
  final String? threadId;
  final MimeMessage? imapMessage;
  final bool isSensitiveRedacted;
}

class ImapConfig {
  const ImapConfig({
    required this.email,
    required this.appPassword,
    this.imapHost = 'imap.gmail.com',
    this.imapPort = 993,
    this.smtpHost = 'smtp.gmail.com',
    this.smtpPort = 465,
  });

  final String email;
  final String appPassword;
  final String imapHost;
  final int imapPort;
  final String smtpHost;
  final int smtpPort;
}

/// Direct on-device Email service (NO backend server).
///
/// Supports BOTH:
/// - **Gmail REST API** (OAuth2 via `google_sign_in` 7.2 + `http`)
/// - **IMAP / SMTP** (via `enough_mail` 3.0 with credentials in `flutter_secure_storage`)
///
/// Supports searching back **2+ years** by sender, subject, keyword, or date range.
/// IMPORTANT: UI/Router MUST request explicit user confirmation before calling
/// [sendEmail], [replyToEmail], or [deleteEmail].
class EmailService {
  EmailService({http.Client? client}) : _client = client ?? http.Client();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions.defaultOptions,
  );
  static const _gmailScopes = [
    'https://www.googleapis.com/auth/gmail.modify',
    'https://www.googleapis.com/auth/gmail.send',
  ];

  static const _keyMode = 'email_provider_mode';
  static const _keyEmail = 'email_imap_address';
  static const _keyPassword = 'email_imap_password';
  static const _keyImapHost = 'email_imap_host';
  static const _keySmtpHost = 'email_smtp_host';

  final http.Client _client;
  bool _googleInitialized = false;
  GoogleSignInAccount? _googleAccount;

  EmailProviderMode activeMode = EmailProviderMode.gmailApi;

  Future<void> loadPreferences() async {
    final modeStr = await _storage.read(key: _keyMode);
    activeMode = modeStr == 'imap'
        ? EmailProviderMode.imapSmtp
        : EmailProviderMode.gmailApi;
  }

  Future<void> setMode(EmailProviderMode mode) async {
    activeMode = mode;
    await _storage.write(
      key: _keyMode,
      value: mode == EmailProviderMode.imapSmtp ? 'imap' : 'gmail',
    );
  }

  Future<void> saveImapConfig(ImapConfig config) async {
    await _storage.write(key: _keyEmail, value: config.email.trim());
    await _storage.write(key: _keyPassword, value: config.appPassword);
    await _storage.write(key: _keyImapHost, value: config.imapHost.trim());
    await _storage.write(key: _keySmtpHost, value: config.smtpHost.trim());
    await setMode(EmailProviderMode.imapSmtp);
  }

  Future<ImapConfig?> loadImapConfig() async {
    final email = await _storage.read(key: _keyEmail) ?? '';
    final password = await _storage.read(key: _keyPassword) ?? '';
    if (email.isEmpty || password.isEmpty) return null;
    final imapHost = await _storage.read(key: _keyImapHost) ?? 'imap.gmail.com';
    final smtpHost = await _storage.read(key: _keySmtpHost) ?? 'smtp.gmail.com';
    return ImapConfig(
      email: email,
      appPassword: password,
      imapHost: imapHost,
      smtpHost: smtpHost,
    );
  }

  Future<void> clearImapCredentials() async {
    await _storage.delete(key: _keyPassword);
  }

  // ---- Gmail REST API (OAuth2 directly from phone) ----

  Future<GoogleSignInAccount> signInGmail() async {
    if (!_googleInitialized) {
      await GoogleSignIn.instance.initialize();
      _googleInitialized = true;
    }
    _googleAccount = await GoogleSignIn.instance.authenticate(
      scopeHint: _gmailScopes,
    );
    await setMode(EmailProviderMode.gmailApi);
    return _googleAccount!;
  }

  Future<void> signOutGmail() async {
    if (_googleInitialized) {
      await GoogleSignIn.instance.signOut();
    }
    _googleAccount = null;
  }

  Future<Map<String, String>> _gmailAuthHeaders() async {
    final account = _googleAccount ?? await signInGmail();
    final headers = await account.authorizationClient.authorizationHeaders(
      _gmailScopes,
      promptIfNecessary: true,
    );
    if (headers == null || headers.isEmpty) {
      throw StateError('GMAIL_AUTH_HEADERS_UNAVAILABLE');
    }
    return headers;
  }

  /// Builds Gmail search query string including 2+ years `after:/before:` dates.
  static String buildGmailQuery({
    String? sender,
    String? subject,
    String? keyword,
    DateTime? afterDate,
    DateTime? beforeDate,
  }) {
    final fmt = DateFormat('yyyy/MM/dd');
    final parts = <String>[];
    if (sender != null && sender.trim().isNotEmpty) {
      parts.add('from:${sender.trim()}');
    }
    if (subject != null && subject.trim().isNotEmpty) {
      parts.add('subject:(${subject.trim()})');
    }
    if (keyword != null && keyword.trim().isNotEmpty) {
      parts.add(keyword.trim());
    }
    if (afterDate != null) {
      parts.add('after:${fmt.format(afterDate)}');
    }
    if (beforeDate != null) {
      parts.add('before:${fmt.format(beforeDate)}');
    }
    return parts.join(' ').trim();
  }

  // ---- Unified Public Operations ----

  Future<List<EmailSummary>> fetchTodayInbox({int maxResults = 15}) {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    return searchEmails(
      afterDate: startOfDay,
      maxResults: maxResults,
    );
  }

  /// Searches emails across sender/subject/keyword and date ranges going back 2+ years.
  Future<List<EmailSummary>> searchEmails({
    String? sender,
    String? subject,
    String? keyword,
    DateTime? afterDate,
    DateTime? beforeDate,
    int maxResults = 15,
  }) async {
    if (activeMode == EmailProviderMode.imapSmtp) {
      return _searchImap(
        sender: sender,
        subject: subject,
        keyword: keyword,
        afterDate: afterDate,
        beforeDate: beforeDate,
        maxResults: maxResults,
      );
    }
    return _searchGmail(
      sender: sender,
      subject: subject,
      keyword: keyword,
      afterDate: afterDate,
      beforeDate: beforeDate,
      maxResults: maxResults,
    );
  }

  Future<bool> sendEmail({
    required String to,
    required String subject,
    required String body,
    String? replyThreadId,
  }) async {
    if (activeMode == EmailProviderMode.imapSmtp) {
      return _sendImap(to: to, subject: subject, body: body);
    }
    return _sendGmail(
      to: to,
      subject: subject,
      body: body,
      threadId: replyThreadId,
    );
  }

  Future<bool> saveDraft({
    required String to,
    required String subject,
    required String body,
  }) async {
    if (activeMode == EmailProviderMode.imapSmtp) {
      final client = await _connectImap();
      try {
        final cfg = await loadImapConfig();
        if (cfg == null) return false;
        final builder = MessageBuilder.prepareMultipartAlternativeMessage(
          plainText: body,
        )
          ..from = [MailAddress('', cfg.email)]
          ..to = [MailAddress('', to)]
          ..subject = subject;
        final mime = builder.buildMimeMessage();
        await client.appendMessageToFlag(
          mime,
          MailboxFlag.drafts,
          flags: [MessageFlags.draft],
        );
        return true;
      } finally {
        await client.disconnect();
      }
    }

    final headers = await _gmailAuthHeaders();
    final raw = _encodeRfc822(to: to, subject: subject, body: body);
    final resp = await _client.post(
      Uri.parse('https://gmail.googleapis.com/gmail/v1/users/me/drafts'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'message': {'raw': raw},
      }),
    );
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }

  Future<bool> archiveEmail(EmailSummary email) async {
    if (email.provider == EmailProviderMode.imapSmtp) {
      final client = await _connectImap();
      try {
        await client.selectInbox();
        if (email.imapMessage == null) return false;
        await client.moveMessageToFlag(email.imapMessage!, MailboxFlag.archive);
        return true;
      } finally {
        await client.disconnect();
      }
    }

    final headers = await _gmailAuthHeaders();
    final resp = await _client.post(
      Uri.parse(
        'https://gmail.googleapis.com/gmail/v1/users/me/messages/${email.id}/modify',
      ),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'removeLabelIds': ['INBOX'],
      }),
    );
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }

  /// Deletes/trashes an email. Caller MUST confirm with user before calling.
  Future<bool> deleteEmail(EmailSummary email) async {
    if (email.provider == EmailProviderMode.imapSmtp) {
      final client = await _connectImap();
      try {
        await client.selectInbox();
        if (email.imapMessage == null) return false;
        await client.deleteMessage(email.imapMessage!);
        return true;
      } finally {
        await client.disconnect();
      }
    }

    final headers = await _gmailAuthHeaders();
    final resp = await _client.post(
      Uri.parse(
        'https://gmail.googleapis.com/gmail/v1/users/me/messages/${email.id}/trash',
      ),
      headers: headers,
    );
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }

  // ---- Internal Gmail REST Helpers ----

  Future<List<EmailSummary>> _searchGmail({
    String? sender,
    String? subject,
    String? keyword,
    DateTime? afterDate,
    DateTime? beforeDate,
    required int maxResults,
  }) async {
    final headers = await _gmailAuthHeaders();
    final q = buildGmailQuery(
      sender: sender,
      subject: subject,
      keyword: keyword,
      afterDate: afterDate,
      beforeDate: beforeDate,
    );
    final uri = Uri.https(
      'gmail.googleapis.com',
      '/gmail/v1/users/me/messages',
      {
        if (q.isNotEmpty) 'q': q,
        'maxResults': '$maxResults',
      },
    );
    final listResp = await _client.get(uri, headers: headers);
    if (listResp.statusCode != 200) {
      throw StateError('GMAIL_LIST_HTTP_${listResp.statusCode}');
    }
    final listData = jsonDecode(listResp.body) as Map<String, dynamic>;
    final messages = (listData['messages'] as List?) ?? [];
    final results = <EmailSummary>[];

    for (final item in messages.whereType<Map>()) {
      final id = item['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final detailResp = await _client.get(
        Uri.https(
          'gmail.googleapis.com',
          '/gmail/v1/users/me/messages/$id',
          {'format': 'metadata'},
        ),
        headers: headers,
      );
      if (detailResp.statusCode != 200) continue;
      final detail = jsonDecode(detailResp.body) as Map<String, dynamic>;
      final payload = (detail['payload'] as Map?) ?? {};
      final headerList = (payload['headers'] as List?) ?? [];
      String headerVal(String name) {
        for (final h in headerList.whereType<Map>()) {
          if ((h['name']?.toString().toLowerCase() ?? '') ==
              name.toLowerCase()) {
            return h['value']?.toString() ?? '';
          }
        }
        return '';
      }

      final rawSnippet = (detail['snippet'] ?? '').toString();
      final rawSubject = headerVal('Subject');
      final isSensitive =
          BankingBlocker.containsSensitiveText(rawSnippet).sensitive ||
              BankingBlocker.containsSensitiveText(rawSubject).sensitive;

      final internalMs = int.tryParse(detail['internalDate']?.toString() ?? '');
      results.add(
        EmailSummary(
          id: id,
          threadId: detail['threadId']?.toString(),
          from: headerVal('From'),
          subject: isSensitive ? '[Protected Banking/OTP Email]' : rawSubject,
          snippet: isSensitive ? '[Redacted for security]' : rawSnippet,
          date: internalMs != null
              ? DateTime.fromMillisecondsSinceEpoch(internalMs)
              : DateTime.now(),
          provider: EmailProviderMode.gmailApi,
          isSensitiveRedacted: isSensitive,
        ),
      );
    }
    return results;
  }

  Future<bool> _sendGmail({
    required String to,
    required String subject,
    required String body,
    String? threadId,
  }) async {
    final headers = await _gmailAuthHeaders();
    final raw = _encodeRfc822(to: to, subject: subject, body: body);
    final resp = await _client.post(
      Uri.parse('https://gmail.googleapis.com/gmail/v1/users/me/messages/send'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'raw': raw,
        if (threadId != null && threadId.isNotEmpty) 'threadId': threadId,
      }),
    );
    return resp.statusCode >= 200 && resp.statusCode < 300;
  }

  String _encodeRfc822({
    required String to,
    required String subject,
    required String body,
  }) {
    final msg = 'To: $to\r\n'
        'Subject: $subject\r\n'
        'Content-Type: text/plain; charset=utf-8\r\n\r\n'
        '$body';
    return base64UrlEncode(utf8.encode(msg)).replaceAll('=', '');
  }

  // ---- Internal IMAP / SMTP Helpers (`enough_mail` 3.0) ----

  Future<MailClient> _connectImap() async {
    final cfg = await loadImapConfig();
    if (cfg == null) {
      throw StateError('IMAP_NOT_CONFIGURED');
    }
    final account = MailAccount.fromManualSettings(
      name: 'Own AI Mail',
      email: cfg.email,
      incomingHost: cfg.imapHost,
      incomingPort: cfg.imapPort,
      outgoingHost: cfg.smtpHost,
      outgoingPort: cfg.smtpPort,
      password: cfg.appPassword,
    );
    final client = MailClient(account);
    await client.connect();
    return client;
  }

  Future<List<EmailSummary>> _searchImap({
    String? sender,
    String? subject,
    String? keyword,
    DateTime? afterDate,
    DateTime? beforeDate,
    required int maxResults,
  }) async {
    final client = await _connectImap();
    try {
      await client.selectInbox();
      final queryText = (sender ?? subject ?? keyword ?? '').trim();
      final queryType = sender != null && sender.trim().isNotEmpty
          ? SearchQueryType.from
          : subject != null && subject.trim().isNotEmpty
              ? SearchQueryType.subject
              : SearchQueryType.fromOrSubject;

      final List<MimeMessage> messages;
      if (queryText.isEmpty && afterDate == null && beforeDate == null) {
        messages = await client.fetchMessages(count: maxResults);
      } else {
        final search = MailSearch(
          queryText,
          queryType,
          pageSize: maxResults,
          since: afterDate,
          before: beforeDate,
        );
        final searchResult = await client.searchMessages(search);
        messages = searchResult.messages;
      }

      return messages.take(maxResults).map((msg) {
        final rawSubject = msg.decodeSubject() ?? '';
        final rawSnippet = msg.decodeTextPlainPart() ?? '';
        final trimmedSnippet = rawSnippet.length > 200
            ? '${rawSnippet.substring(0, 200)}...'
            : rawSnippet;
        final isSensitive =
            BankingBlocker.containsSensitiveText(rawSubject).sensitive ||
                BankingBlocker.containsSensitiveText(trimmedSnippet).sensitive;
        return EmailSummary(
          id: msg.uid?.toString() ?? msg.sequenceId?.toString() ?? '',
          from: msg.from?.map((e) => e.email).join(', ') ?? '',
          subject: isSensitive ? '[Protected Banking/OTP Email]' : rawSubject,
          snippet: isSensitive ? '[Redacted for security]' : trimmedSnippet,
          date: msg.decodeDate() ?? DateTime.now(),
          provider: EmailProviderMode.imapSmtp,
          imapMessage: msg,
          isSensitiveRedacted: isSensitive,
        );
      }).toList();
    } finally {
      await client.disconnect();
    }
  }

  Future<bool> _sendImap({
    required String to,
    required String subject,
    required String body,
  }) async {
    final cfg = await loadImapConfig();
    if (cfg == null) return false;
    final client = await _connectImap();
    try {
      final builder = MessageBuilder.prepareMultipartAlternativeMessage(
        plainText: body,
      )
        ..from = [MailAddress('', cfg.email)]
        ..to = [MailAddress('', to)]
        ..subject = subject;
      await client.sendMessage(builder.buildMimeMessage());
      return true;
    } finally {
      await client.disconnect();
    }
  }
}
