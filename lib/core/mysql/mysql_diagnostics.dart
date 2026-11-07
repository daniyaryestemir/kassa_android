import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../config/mysql_config.dart';

enum DiagStatus { pending, running, ok, fail, warn }

class DiagStep {
  DiagStep(this.title);

  final String title;
  DiagStatus status = DiagStatus.pending;
  final List<String> lines = [];
  int? elapsedMs;

  void note(String text) => lines.add(text);

  void fail(String text) {
    lines.add(text);
    status = DiagStatus.fail;
  }

  void warn(String text) {
    if (status != DiagStatus.fail) status = DiagStatus.warn;
    lines.add(text);
  }
}

class DiagReport {
  DiagReport(this.startedAt);

  final DateTime startedAt;
  final List<DiagStep> steps = [];

  bool get hasFailures => steps.any((step) => step.status == DiagStatus.fail);

  String asText() {
    final buffer = StringBuffer()
      ..writeln('Диагностика MySQL/TiDB')
      ..writeln('Начало: $startedAt')
      ..writeln('Итог: ${hasFailures ? 'есть ошибки' : 'ошибок нет'}')
      ..writeln();
    for (final step in steps) {
      final time = step.elapsedMs == null ? '' : ' (${step.elapsedMs} мс)';
      buffer.writeln(
          '[${DiagReport.statusLabel(step.status)}] ${step.title}$time');
      for (final line in step.lines) {
        buffer.writeln('    $line');
      }
      buffer.writeln();
    }
    return buffer.toString();
  }

  static String statusLabel(DiagStatus status) {
    switch (status) {
      case DiagStatus.pending:
        return 'ожидает';
      case DiagStatus.running:
        return 'идёт';
      case DiagStatus.ok:
        return 'ОК';
      case DiagStatus.fail:
        return 'ОШИБКА';
      case DiagStatus.warn:
        return 'ВНИМАНИЕ';
    }
  }
}

/// Step-by-step raw MySQL probe: talks the protocol directly so the server's
/// real behaviour is visible even where the mysql1 driver hides it.
class MySqlDiagnostics {
  MySqlDiagnostics(this.settings);

  final MySqlSettings settings;

  static const clientSsl = 0x00000800;
  static const _maxPacketSize = 0x01000000;

  int get _clientFlags {
    var flags = 0x00000001 | // LONG_PASSWORD
        0x00000200 | // PROTOCOL_41
        0x00002000 | // TRANSACTIONS
        0x00008000 | // SECURE_CONNECTION
        0x00080000 | // PLUGIN_AUTH
        0x00100000; // CONNECT_ATTRS
    if (settings.database.isNotEmpty) {
      flags |= 0x00000008; // CONNECT_WITH_DB
    }
    return flags;
  }

  int _charsetId() => settings.charset.toLowerCase() == 'utf8mb4' ? 45 : 33;

  Future<DiagReport> run({
    required bool acceptAnyCertificate,
    void Function(DiagReport report)? onStepChanged,
  }) async {
    final report = DiagReport(DateTime.now());

    Future<bool> stage(
        String title, Future<void> Function(DiagStep step) body) async {
      final step = DiagStep(title);
      report.steps.add(step);
      onStepChanged?.call(report);
      final stopwatch = Stopwatch()..start();
      step.status = DiagStatus.running;
      try {
        await body(step);
        if (step.status == DiagStatus.running) step.status = DiagStatus.ok;
      } catch (error) {
        step.fail('$error');
      } finally {
        step.elapsedMs = stopwatch.elapsedMilliseconds;
        onStepChanged?.call(report);
      }
      return step.status != DiagStatus.fail;
    }

    await stage('0. Параметры подключения', (step) async {
      step
        ..note('Host: ${settings.host}')
        ..note('Port: ${settings.port}')
        ..note('User: ${settings.user}')
        ..note('Database: ${settings.database}')
        ..note('Charset: ${settings.charset}')
        ..note('SSL: ${settings.useSSL}')
        ..note('Пароль: *** (${settings.password.length} симв.)');
      if (!settings.isComplete) {
        step.fail('Заполните Host / User / Password / Database.');
      }
    });

    if (report.hasFailures) return report;

    await stage('1. DNS-резолвинг', (step) async {
      List<InternetAddress> addresses = const [];
      Object? lastError;
      for (var attempt = 1; attempt <= 3; attempt++) {
        try {
          addresses = await InternetAddress.lookup(settings.host);
          lastError = null;
          break;
        } catch (error) {
          lastError = error;
          step.note('Попытка $attempt: $error');
          if (attempt < 3) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
      }
      if (lastError != null) throw lastError;
      if (addresses.isEmpty) {
        step.fail('Адрес не найден.');
        return;
      }
      for (final address in addresses) {
        step.note('${address.address} (${address.type.name})');
      }
    });

    if (report.hasFailures) return report;

    final channel = _Channel();
    late _HandshakeInfo beforeTls;
    _HandshakeInfo? afterTls;
    try {
      await stage('2. TCP-соединение', (step) async {
        await channel.open(settings.host, settings.port);
        final socket = channel.sink;
        step
          ..note('Удалённый адрес: '
              '${socket.remoteAddress.address}:${socket.remotePort}')
          ..note('Сокет: ${socket.address.address}:${socket.port}');
      });

      if (report.hasFailures) return report;

      await stage('3. Handshake до TLS', (step) async {
        final packet = await channel.readPacket();
        beforeTls = _parseHandshake(packet.payload);
        channel.expectSeq = packet.seq + 1;
        step
          ..note('Пакет: seq=${packet.seq}, длина=${packet.payload.length}')
          ..note('Протокол: ${beforeTls.protocolVersion}')
          ..note('Версия сервера: ${beforeTls.serverVersion}')
          ..note('Connection id: ${beforeTls.connectionId}')
          ..note('Capabilities: ${beforeTls.capabilitiesHex} '
              '[${beforeTls.capabilityNames.join(', ')}]')
          ..note('Charset id: ${beforeTls.charsetId}')
          ..note('Auth plugin: ${beforeTls.authPlugin}')
          ..note('Scramble до TLS (${beforeTls.scramble.length} байт, '
              'field=${beforeTls.scrambleLengthField}): '
              '${_hex(beforeTls.scramble)}');
        if (!beforeTls.capabilityNames.contains('SSL')) {
          step.fail('Сервер не объявляет CLIENT_SSL — TLS недоступен.');
        }
      });

      if (report.hasFailures) return report;

      await stage('4. SSLRequest и переход на TLS', (step) async {
        final sslRequest = Uint8List(32);
        final sslData = ByteData.sublistView(sslRequest);
        sslData.setUint32(0, _clientFlags | clientSsl, Endian.little);
        sslData.setUint32(4, _maxPacketSize, Endian.little);
        sslRequest[8] = _charsetId();
        step
          ..note('Отправлен SSLRequest: 32 байт, seq=${channel.expectSeq}, '
              'flags=0x${(_clientFlags | clientSsl).toRadixString(16)}')
          ..note('Charset id в запросе: ${sslRequest[8]}');
        await channel.send(sslRequest);
        final pending = await channel.poll(400);
        if (pending.isNotEmpty) {
          step
            ..note('Ответ сервера ДО начала TLS (${pending.length} байт):')
            ..note('  ${_hex(pending)}')
            ..note(
                '  ${String.fromCharCodes(pending.where((b) => b >= 32 && b < 127))}');
        } else {
          step.note(
              'До начала TLS сервер ничего не ответил — ждёт ClientHello.');
        }
        await channel.upgradeToTls(settings.host, acceptAnyCertificate);
        final certificate = channel.peerCertificate;
        step
          ..note('TLS установлен'
              '${acceptAnyCertificate ? ' (любой сертификат принимается)' : ''}')
          ..note(
              'ALPN/протокол: ${channel.negotiatedProtocol ?? 'не согласован'}');
        if (certificate != null) {
          step
            ..note('Сертификат subject: ${certificate.subject}')
            ..note('Сертификат issuer: ${certificate.issuer}')
            ..note(
                'Действует: ${certificate.startValidity} — ${certificate.endValidity}')
            ..note('Отпечаток SHA1: ${_hex(certificate.sha1)}');
        }
      });

      if (report.hasFailures) return report;

      await stage('5. Handshake после TLS', (step) async {
        final pending = await channel.poll(3000);
        if (pending.length < 4) {
          step.warn('Второго handshake нет — сервер оставляет scramble, '
              'полученный до TLS.');
          return;
        }
        final packet = await channel.readPacket();
        afterTls = _parseHandshake(packet.payload);
        channel.expectSeq = packet.seq + 1;
        step
          ..note('Пакет: seq=${packet.seq}, длина=${packet.payload.length}')
          ..note('Версия сервера: ${afterTls!.serverVersion}')
          ..note('Auth plugin: ${afterTls!.authPlugin}')
          ..note('Scramble после TLS (${afterTls!.scramble.length} байт): '
              '${_hex(afterTls!.scramble)}')
          ..note('Совпадает со scramble до TLS: '
              '${_hex(afterTls!.scramble) == _hex(beforeTls.scramble)}');
      });

      if (report.hasFailures) return report;

      await stage('6. Аутентификация mysql_native_password', (step) async {
        final scramble = (afterTls ?? beforeTls).scramble;
        var token = _nativeToken(scramble, settings.password);
        step
          ..note('Scramble для токена: ${_hex(scramble)}')
          ..note(
              'SHA1(password): ${_hex(sha1.convert(utf8.encode(settings.password)).bytes)}')
          ..note('Токен: ${_hex(token)}');
        var packet = await _sendAuth(channel, token, step);
        if (packet.payload.isNotEmpty && packet.payload[0] == 0xfe) {
          final switchTo = _readNullString(packet.payload, 1);
          step.note('Сервер просит сменить плагин на: $switchTo');
          var challenge = packet.payload.sublist(1 + switchTo.length + 1);
          step.note('Scramble из AuthSwitchRequest (${challenge.length} байт): '
              '${_hex(challenge)}');
          if (switchTo == 'mysql_native_password' &&
              challenge.length > 20 &&
              challenge[20] == 0) {
            challenge = challenge.sublist(0, 20);
            step.note('Отброшен завершающий NUL: рабочий scramble '
                '${challenge.length} байт = ${_hex(challenge)}');
          }
          token = _nativeToken(challenge, settings.password);
          step.note('Токен по новому scramble: ${_hex(token)}');
          final switchPayload = Uint8List.fromList(token);
          step.note('Отправлен AuthSwitchResponse: только токен, '
              '${switchPayload.length} байт, seq=${channel.expectSeq}');
          await channel.send(switchPayload);
          packet = await channel.readPacket();
        }
        _describeReply(packet, step);
      });

      if (report.hasFailures) return report;

      await stage('7. Запрос через сырой канал', (step) async {
        channel.readTimeout = const Duration(seconds: 8);
        try {
          channel.expectSeq = 0;
          await channel.send(Uint8List.fromList([0x0e])); // COM_PING
          final ping = await channel.readPacket();
          step.note('COM_PING: ${ping.payload[0] == 0 ? 'OK' : 'не OK'} '
              '(seq=${ping.seq}, ${_hex(ping.payload)})');
          channel.expectSeq = 0;
          await channel.send(_queryPacket(
              'SELECT CURRENT_USER() AS user, VERSION() AS version, DATABASE() AS db'));
          step.note('COM_QUERY отправлен, seq=0');
          final header = await channel.readPacket();
          final columnCount = header.payload[0];
          step.note('Колонок: $columnCount');
          for (var i = 0; i < columnCount; i++) {
            final definition = await channel.readPacket();
            step.note('  колонка ${i + 1}: ${_columnName(definition.payload)}');
          }
          var row = await channel.readPacket();
          if (_isEof(row.payload)) row = await channel.readPacket();
          while (!_isEof(row.payload)) {
            step.note('  строка: ${_readRow(row.payload).join(' | ')}');
            row = await channel.readPacket();
          }
        } on TimeoutException catch (error) {
          step.warn('Сырой канал не ответил на COM_QUERY: $error. '
              'Вход и COM_PING при этом прошли — запросы ниже проверяются '
              'через драйвер mysql1.');
        } finally {
          channel.readTimeout = const Duration(seconds: 20);
        }
      });
    } finally {
      await channel.close();
    }
    return report;
  }

  Future<_Packet> _sendAuth(_Channel channel, List<int> token, DiagStep step,
      {String plugin = 'mysql_native_password'}) async {
    final packet = _authPacket(token, plugin);
    step.note('Отправлен auth-пакет: ${packet.length} байт, '
        'seq=${channel.expectSeq}');
    await channel.send(packet);
    return channel.readPacket();
  }

  void _describeReply(_Packet packet, DiagStep step) {
    final code = packet.payload.isEmpty ? -1 : packet.payload[0];
    step.note('Ответ: seq=${packet.seq}, длина=${packet.payload.length}, '
        'первый байт=0x${code.toRadixString(16)}');
    switch (code) {
      case 0:
        step.note('Сервер принял аутентификацию.');
        break;
      case 0xff:
        step.fail('Error ${_errorText(packet.payload)}');
        break;
      case 0xfe:
        step.fail('Сервер не согласен на предложенный плагин.');
        break;
      default:
        step.warn('Неожиданный ответ: ${_hex(packet.payload.sublist(0, 16))}');
    }
  }

  String _errorText(Uint8List payload) {
    final code = payload[1] | (payload[2] << 8);
    var offset = 3;
    if (offset < payload.length && payload[offset] == 0x23) offset += 6;
    return '$code: ${String.fromCharCodes(payload.sublist(offset))}';
  }

  Uint8List _authPacket(List<int> token, String plugin) {
    final out = BytesBuilder(copy: false);
    void uint32(int value) => out.add([
          value & 0xff,
          (value >> 8) & 0xff,
          (value >> 16) & 0xff,
          (value >> 24) & 0xff,
        ]);
    void cstring(String value) {
      out.add(utf8.encode(value));
      out.addByte(0);
    }

    uint32(_clientFlags | (settings.useSSL ? clientSsl : 0));
    uint32(_maxPacketSize);
    out
      ..addByte(_charsetId())
      ..add(List<int>.filled(23, 0))
      ..add(utf8.encode(settings.user))
      ..addByte(0)
      ..addByte(token.length)
      ..add(token);
    if (settings.database.isNotEmpty) {
      cstring(settings.database);
    }
    cstring(plugin);
    final attributes = BytesBuilder(copy: false);
    for (final entry in {
      '_client_name': 'kassa_diagnostics',
      '_os': Platform.operatingSystem,
    }.entries) {
      attributes
        ..addByte(entry.key.length)
        ..add(utf8.encode(entry.key))
        ..addByte(entry.value.length)
        ..add(utf8.encode(entry.value));
    }
    final attributeBytes = attributes.toBytes();
    out
      ..addByte(attributeBytes.length)
      ..add(attributeBytes);
    return out.toBytes();
  }

  Uint8List _queryPacket(String sql) {
    final encoded = utf8.encode(sql);
    return Uint8List(encoded.length + 1)
      ..[0] = 0x01
      ..setRange(1, encoded.length + 1, encoded);
  }

  bool _isEof(Uint8List payload) =>
      payload.isNotEmpty && payload[0] == 0xfe && payload.length < 9;

  String _columnName(Uint8List payload) {
    final fields = _readRow(payload);
    return fields.length > 4 ? fields[4] : fields.join('/');
  }

  List<String> _readRow(Uint8List payload) {
    final fields = <String>[];
    var offset = 0;
    while (offset < payload.length) {
      if (payload[offset] == 0xfb) {
        offset += 1;
        fields.add('NULL');
        continue;
      }
      if (payload[offset] < 0xfb) {
        final size = payload[offset++];
        fields
            .add(String.fromCharCodes(payload.sublist(offset, offset + size)));
        offset += size;
        continue;
      }
      fields.add(String.fromCharCodes(payload.sublist(offset)));
      break;
    }
    return fields;
  }

  String _readNullString(Uint8List payload, int start) {
    final end = payload.indexOf(0, start);
    return String.fromCharCodes(
        payload.sublist(start, end < 0 ? payload.length : end));
  }

  /// The token MySQL sends instead of a password:
  /// SHA1(scramble + SHA1(SHA1(password))) XOR SHA1(password).
  List<int> _nativeToken(List<int> scramble, String password) {
    final shaPassword = sha1.convert(utf8.encode(password)).bytes;
    final shaShaPassword = sha1.convert(shaPassword).bytes;
    final hash = sha1.convert([...scramble, ...shaShaPassword]).bytes;
    return List<int>.generate(hash.length, (i) => hash[i] ^ shaPassword[i]);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

class _HandshakeInfo {
  _HandshakeInfo({
    required this.protocolVersion,
    required this.serverVersion,
    required this.connectionId,
    required this.capabilities,
    required this.charsetId,
    required this.scramble,
    required this.scrambleLengthField,
    required this.authPlugin,
  });

  final int protocolVersion;
  final String serverVersion;
  final int connectionId;
  final int capabilities;
  final int charsetId;
  final List<int> scramble;
  final int scrambleLengthField;
  final String authPlugin;

  String get capabilitiesHex => '0x${capabilities.toRadixString(16)}';

  List<String> get capabilityNames {
    const known = <String, int>{
      'LONG_PASSWORD': 0x00000001,
      'PROTOCOL_41': 0x00000200,
      'TRANSACTIONS': 0x00002000,
      'SECURE_CONNECTION': 0x00008000,
      'SSL_VERIFY': 0x00004000,
      'PLUGIN_AUTH': 0x00080000,
      'CONNECT_ATTRS': 0x00100000,
      'SSL': MySqlDiagnostics.clientSsl,
    };
    return [
      for (final entry in known.entries)
        if (capabilities & entry.value != 0) entry.key,
    ];
  }
}

_HandshakeInfo _parseHandshake(Uint8List payload) {
  final data = ByteData.sublistView(payload);
  var offset = 0;
  final protocolVersion = payload[offset++];
  final versionEnd = payload.indexOf(0, offset);
  final serverVersion =
      String.fromCharCodes(payload.sublist(offset, versionEnd));
  offset = versionEnd + 1;
  final connectionId = data.getUint32(offset, Endian.little);
  offset += 4;
  final scramble = <int>[...payload.sublist(offset, offset + 8)];
  offset += 8 + 1;
  var capabilities = data.getUint16(offset, Endian.little);
  offset += 2;
  final charsetId = payload[offset++];
  offset += 2;
  capabilities |= data.getUint16(offset, Endian.little) << 16;
  offset += 2;
  final scrambleLengthField = payload[offset];
  offset += 1 + 10;
  if (capabilities & 0x00008000 != 0 && offset < payload.length) {
    final available = payload.length - offset;
    final take = available > 12 ? 12 : available;
    scramble.addAll(payload.sublist(offset, offset + take));
    offset += 12 + 1;
  }
  var authPlugin = '';
  if (offset < payload.length) {
    authPlugin =
        String.fromCharCodes(payload.sublist(offset)).split('\u0000').first;
  }
  return _HandshakeInfo(
    protocolVersion: protocolVersion,
    serverVersion: serverVersion,
    connectionId: connectionId,
    capabilities: capabilities,
    charsetId: charsetId,
    scramble: scramble,
    scrambleLengthField: scrambleLengthField,
    authPlugin: authPlugin,
  );
}

class _Packet {
  _Packet(this.seq, this.payload);

  final int seq;
  final Uint8List payload;
}

/// RawSocket plus a manual byte pump; RawSecureSocket.secure upgrades it in
/// place, which is what a MySQL SSLRequest (STARTTLS) needs.
class _Channel {
  RawSocket? _socket;
  RawSecureSocket? _tlsSocket;
  StreamSubscription<RawSocketEvent>? _sub;
  final List<int> _buffer = [];
  Completer<void>? _waiter;
  Object? _streamError;
  bool _closedByRemote = false;
  int expectSeq = 0;
  Duration readTimeout = const Duration(seconds: 20);

  RawSocket get sink => _tlsSocket ?? _socket!;

  X509Certificate? get peerCertificate => _tlsSocket?.peerCertificate;

  String? get negotiatedProtocol => _tlsSocket?.selectedProtocol;

  Future<void> open(String host, int port) async {
    _socket = await RawSocket.connect(host, port,
        timeout: const Duration(seconds: 15));
    _socket!.setOption(SocketOption.tcpNoDelay, true);
    _attach(_socket!);
  }

  void _attach(RawSocket socket) {
    _sub = socket.listen(
      (event) {
        if (event == RawSocketEvent.read ||
            event == RawSocketEvent.readClosed) {
          final chunk = socket.read();
          if (chunk != null && chunk.isNotEmpty) _buffer.addAll(chunk);
        }
        if (event == RawSocketEvent.readClosed ||
            event == RawSocketEvent.closed) {
          _closedByRemote = true;
        }
        _wake();
      },
      onError: (Object error) {
        _streamError = error;
        _wake();
      },
      onDone: () {
        _closedByRemote = true;
        _wake();
      },
      cancelOnError: false,
    );
  }

  void _wake() {
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<Uint8List> read(int length) async {
    while (_buffer.length < length) {
      if (_streamError != null) throw _streamError!;
      if (_closedByRemote) {
        throw const SocketException('Сервер закрыл соединение');
      }
      final waiter = Completer<void>();
      _waiter = waiter;
      if (_buffer.length >= length) break;
      try {
        await waiter.future.timeout(readTimeout);
      } on TimeoutException {
        _waiter = null;
        throw TimeoutException(
            'Сервер не прислал данные (ожидал $length байт, есть ${_buffer.length})',
            readTimeout);
      }
    }
    final out = Uint8List.fromList(_buffer.sublist(0, length));
    _buffer.removeRange(0, length);
    return out;
  }

  Future<_Packet> readPacket() async {
    final header = await read(4);
    final length = header[0] | (header[1] << 8) | (header[2] << 16);
    final payload = await read(length);
    return _Packet(header[3], payload);
  }

  /// Bytes the peer already sent, waiting up to [ms] for the first one.
  Future<List<int>> poll(int ms) async {
    if (_buffer.isEmpty) {
      await Future<void>.delayed(Duration(milliseconds: ms));
    }
    return List<int>.from(_buffer);
  }

  Future<void> send(Uint8List payload, {int? seq}) async {
    final header = Uint8List(4)
      ..[0] = payload.length & 0xff
      ..[1] = (payload.length >> 8) & 0xff
      ..[2] = (payload.length >> 16) & 0xff
      ..[3] = seq ?? expectSeq;
    expectSeq = header[3] + 1;
    await _writeAll([...header, ...payload]);
  }

  /// RawSocket.write may accept only part of the buffer; keep pushing until
  /// everything is out. Diagnostic packets are tiny, so a short wait is enough.
  Future<void> _writeAll(List<int> data) async {
    var offset = 0;
    var retries = 0;
    while (offset < data.length) {
      final written = sink.write(data.sublist(offset));
      if (written <= 0) {
        if (++retries > 2000) {
          throw const SocketException('Сервер не принимает данные');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
        continue;
      }
      retries = 0;
      offset += written;
    }
  }

  Future<void> upgradeToTls(String host, bool acceptAnyCertificate) async {
    final secure = await RawSecureSocket.secure(
      _socket!,
      host: host,
      subscription: _sub,
      onBadCertificate: (certificate) => acceptAnyCertificate,
    ).timeout(const Duration(seconds: 20), onTimeout: () {
      throw TimeoutException('TLS-рукопожатие не завершилось за 20 с',
          const Duration(seconds: 20));
    });
    _tlsSocket = secure;
    _sub = null;
    secure.setOption(SocketOption.tcpNoDelay, true);
    _attach(secure);
  }

  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await sink.close();
    } catch (_) {}
    _tlsSocket = null;
    _socket = null;
  }
}
