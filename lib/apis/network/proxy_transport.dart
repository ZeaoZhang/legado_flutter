import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:socks5_proxy/socks_client.dart';

/// Only plain host names and addresses belong in HttpClient.findProxy.
bool isProxyHost(String host) {
  if (host.isEmpty || host.length > 253) return false;
  if (InternetAddress.tryParse(host) != null) return true;
  return host
      .split('.')
      .every(
        (label) =>
            label.isNotEmpty &&
            label.length <= 63 &&
            RegExp(
              r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?$',
            ).hasMatch(label),
      );
}

/// An error while connecting or negotiating with the proxy itself.
class ProxyConnectionException implements Exception {
  const ProxyConnectionException(this.cause);
  final Exception cause;

  @override
  String toString() => 'Proxy connection failed (${cause.runtimeType})';
}

Future<Socket> _connectSocks(ProxySettings settings, Uri uri) async {
  final host = InternetAddress(uri.host, type: InternetAddressType.unix);
  final client = await SocksTCPClient.connect(
    [settings],
    host,
    uri.port,
  ).onError<Exception>((error, _) => throw ProxyConnectionException(error));
  return uri.scheme == 'https' ? client.secure(uri.host) : client;
}

/// The supplied Dio must own its adapter.
/// A request and its redirects use the same proxy. No shared adapter is
/// mutated and credentials are kept out of the destination request headers.
Future<void> configureProxyTransport(
  Dio dio,
  ProxyConfig proxy, {
  Future<List<InternetAddress>> Function(String)? lookupHost,
  CancelToken? cancelToken,
}) async {
  if (!isProxyHost(proxy.host) || proxy.port < 1 || proxy.port > 65535) {
    throw ArgumentError('代理地址或端口无效');
  }
  final timeout = dio.options.connectTimeout ?? const Duration(seconds: 15);
  final cancellation = cancelToken?.cancelError;
  if (cancellation != null) throw cancellation;

  InternetAddress? socksAddress;
  if (proxy.type == ProxyType.socks5) {
    socksAddress = InternetAddress.tryParse(proxy.host);
    if (socksAddress == null) {
      final lookup = (lookupHost ?? InternetAddress.lookup)(
        proxy.host,
      ).timeout(timeout);
      final addresses = cancelToken == null
          ? await lookup
          : await Future.any([
              lookup,
              cancelToken.whenCancel.then<List<InternetAddress>>(
                (error) => throw error,
              ),
            ]);
      socksAddress = addresses.first;
    }
  }

  final address = socksAddress;
  dio.httpClientAdapter.close(force: true);
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient()..connectionTimeout = timeout;
      if (address != null) {
        client.findProxy = (_) => 'DIRECT';
        final settings = ProxySettings(
          address,
          proxy.port,
          username: proxy.username,
          password: proxy.password,
        );
        client.connectionFactory = (uri, _, _) async {
          final connecting = _connectSocks(settings, uri);
          return ConnectionTask.fromSocket(
            connecting,
            () => connecting.then((socket) => socket.destroy()).ignore(),
          );
        };
        return client;
      }
      client.findProxy = (_) => proxy.toProxyString();
      if (proxy.type == ProxyType.https) {
        client.connectionFactory = (url, host, port) async {
          final task = await SecureSocket.startConnect(proxy.host, proxy.port);
          final socket = task.socket.onError<HandshakeException>(
            (error, stackTrace) => throw ProxyConnectionException(error),
          );
          return ConnectionTask.fromSocket(socket, task.cancel);
        };
      }
      if (proxy.username?.isNotEmpty == true) {
        client.addProxyCredentials(
          proxy.host,
          proxy.port,
          '',
          HttpClientBasicCredentials(proxy.username!, proxy.password ?? ''),
        );
      }
      return client;
    },
  );
}
