// This is a generated file - do not edit.
//
// Generated from interop.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:grpc/service_api.dart' as $grpc;
import 'package:protobuf/protobuf.dart' as $pb;

import 'interop.pb.dart' as $0;

export 'interop.pb.dart';

@$pb.GrpcServiceName('interop.Interop')
class InteropClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  InteropClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.Echo> unary(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$unary, request, options: options);
  }

  $grpc.ResponseStream<$0.Echo> serverStream(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$serverStream, $async.Stream.fromIterable([request]),
        options: options);
  }

  $grpc.ResponseFuture<$0.Echo> clientStream(
    $async.Stream<$0.Echo> request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(_$clientStream, request, options: options)
        .single;
  }

  $grpc.ResponseStream<$0.Echo> bidi(
    $async.Stream<$0.Echo> request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(_$bidi, request, options: options);
  }

  /// Echoes request metadata back as headers and trailers.
  $grpc.ResponseFuture<$0.Echo> metadata(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$metadata, request, options: options);
  }

  /// Fails with `status`, message `text`, and an ErrorInfo detail.
  $grpc.ResponseFuture<$0.Echo> fail(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$fail, request, options: options);
  }

  /// Answers after sleep_ms; records whether it saw the cancel.
  $grpc.ResponseFuture<$0.Echo> sleep(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$sleep, request, options: options);
  }

  /// Did the last Sleep see the client go away?
  $grpc.ResponseFuture<$0.Echo> lastSleepCancelled(
    $0.Echo request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$lastSleepCancelled, request, options: options);
  }

  // method descriptors

  static final _$unary = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/Unary',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$serverStream = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/ServerStream',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$clientStream = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/ClientStream',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$bidi = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/Bidi',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$metadata = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/Metadata',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$fail = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/Fail',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$sleep = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/Sleep',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
  static final _$lastSleepCancelled = $grpc.ClientMethod<$0.Echo, $0.Echo>(
      '/interop.Interop/LastSleepCancelled',
      ($0.Echo value) => value.writeToBuffer(),
      $0.Echo.fromBuffer);
}

@$pb.GrpcServiceName('interop.Interop')
abstract class InteropServiceBase extends $grpc.Service {
  $core.String get $name => 'interop.Interop';

  InteropServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'Unary',
        unary_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'ServerStream',
        serverStream_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'ClientStream',
        clientStream,
        true,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'Bidi',
        bidi,
        true,
        true,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'Metadata',
        metadata_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'Fail',
        fail_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'Sleep',
        sleep_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Echo, $0.Echo>(
        'LastSleepCancelled',
        lastSleepCancelled_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Echo.fromBuffer(value),
        ($0.Echo value) => value.writeToBuffer()));
  }

  $async.Future<$0.Echo> unary_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async {
    return unary($call, await $request);
  }

  $async.Future<$0.Echo> unary($grpc.ServiceCall call, $0.Echo request);

  $async.Stream<$0.Echo> serverStream_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async* {
    yield* serverStream($call, await $request);
  }

  $async.Stream<$0.Echo> serverStream($grpc.ServiceCall call, $0.Echo request);

  $async.Future<$0.Echo> clientStream(
      $grpc.ServiceCall call, $async.Stream<$0.Echo> request);

  $async.Stream<$0.Echo> bidi(
      $grpc.ServiceCall call, $async.Stream<$0.Echo> request);

  $async.Future<$0.Echo> metadata_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async {
    return metadata($call, await $request);
  }

  $async.Future<$0.Echo> metadata($grpc.ServiceCall call, $0.Echo request);

  $async.Future<$0.Echo> fail_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async {
    return fail($call, await $request);
  }

  $async.Future<$0.Echo> fail($grpc.ServiceCall call, $0.Echo request);

  $async.Future<$0.Echo> sleep_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async {
    return sleep($call, await $request);
  }

  $async.Future<$0.Echo> sleep($grpc.ServiceCall call, $0.Echo request);

  $async.Future<$0.Echo> lastSleepCancelled_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Echo> $request) async {
    return lastSleepCancelled($call, await $request);
  }

  $async.Future<$0.Echo> lastSleepCancelled(
      $grpc.ServiceCall call, $0.Echo request);
}
