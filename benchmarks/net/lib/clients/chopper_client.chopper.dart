// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'chopper_client.dart';

// **************************************************************************
// ChopperGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: type=lint
final class _$ItemService extends ItemService {
  _$ItemService([ChopperClient? client]) {
    if (client == null) return;
    this.client = client;
  }

  @override
  final Type definitionType = ItemService;

  @override
  Future<Response<Map<String, dynamic>>> getItem(int id) {
    final Uri $url = Uri.parse('/items/${id}');
    final Request $request = Request('GET', $url, client.baseUrl);
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> createItem(Map<String, dynamic> body) {
    final Uri $url = Uri.parse('/items');
    final $body = body;
    final Request $request = Request('POST', $url, client.baseUrl, body: $body);
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> flaky(String key) {
    final Uri $url = Uri.parse('/flaky');
    final Map<String, dynamic> $params = <String, dynamic>{'key': key};
    final Request $request = Request(
      'GET',
      $url,
      client.baseUrl,
      parameters: $params,
    );
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> always500() {
    final Uri $url = Uri.parse('/always500');
    final Request $request = Request('GET', $url, client.baseUrl);
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> badJson() {
    final Uri $url = Uri.parse('/bad-json');
    final Request $request = Request('GET', $url, client.baseUrl);
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> slow(
    String id,
    int ms,
    Future<void>? abort,
  ) {
    final Uri $url = Uri.parse('/slow');
    final Map<String, dynamic> $params = <String, dynamic>{'id': id, 'ms': ms};
    final Request $request = Request(
      'GET',
      $url,
      client.baseUrl,
      parameters: $params,
      abortTrigger: abort,
    );
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Map<String, dynamic>>> secure() {
    final Uri $url = Uri.parse('/secure');
    final Request $request = Request('GET', $url, client.baseUrl);
    return client.send<Map<String, dynamic>, Map<String, dynamic>>($request);
  }

  @override
  Future<Response<Stream<List<int>>>> download() {
    final Uri $url = Uri.parse('/large');
    final Request $request = Request('GET', $url, client.baseUrl);
    return client.send<Stream<List<int>>, int>(
      $request,
      responseConverter: rawResponse,
    );
  }
}
