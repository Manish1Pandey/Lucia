// This is a generated file - do not edit.
//
// Generated from bench.proto.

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

import 'bench.pb.dart' as $0;

export 'bench.pb.dart';

@$pb.GrpcServiceName('bench.Bench')
class BenchClient extends $grpc.Client {
  /// The hostname for this service.
  static const $core.String defaultHost = '';

  /// OAuth scopes needed for the client.
  static const $core.List<$core.String> oauthScopes = [
    '',
  ];

  BenchClient(super.channel, {super.options, super.interceptors});

  $grpc.ResponseFuture<$0.Payload> unary(
    $0.Payload request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$unary, request, options: options);
  }

  $grpc.ResponseStream<$0.Payload> serverStream(
    $0.StreamRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(
        _$serverStream, $async.Stream.fromIterable([request]),
        options: options);
  }

  $grpc.ResponseStream<$0.Payload> pingPong(
    $async.Stream<$0.Payload> request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(_$pingPong, request, options: options);
  }

  /// Answers after `ms`; the cancel and deadline rows use it.
  $grpc.ResponseFuture<$0.Payload> sleep(
    $0.SleepRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$sleep, request, options: options);
  }

  /// Sends nothing until cancelled; the server stamps when it sees the cancel.
  $grpc.ResponseStream<$0.Payload> hold(
    $0.SleepRequest request, {
    $grpc.CallOptions? options,
  }) {
    return $createStreamingCall(_$hold, $async.Stream.fromIterable([request]),
        options: options);
  }

  /// The stamp of the last Hold cancel the server saw.
  $grpc.ResponseFuture<$0.Stamp> lastCancel(
    $0.Payload request, {
    $grpc.CallOptions? options,
  }) {
    return $createUnaryCall(_$lastCancel, request, options: options);
  }

  // method descriptors

  static final _$unary = $grpc.ClientMethod<$0.Payload, $0.Payload>(
      '/bench.Bench/Unary',
      ($0.Payload value) => value.writeToBuffer(),
      $0.Payload.fromBuffer);
  static final _$serverStream =
      $grpc.ClientMethod<$0.StreamRequest, $0.Payload>(
          '/bench.Bench/ServerStream',
          ($0.StreamRequest value) => value.writeToBuffer(),
          $0.Payload.fromBuffer);
  static final _$pingPong = $grpc.ClientMethod<$0.Payload, $0.Payload>(
      '/bench.Bench/PingPong',
      ($0.Payload value) => value.writeToBuffer(),
      $0.Payload.fromBuffer);
  static final _$sleep = $grpc.ClientMethod<$0.SleepRequest, $0.Payload>(
      '/bench.Bench/Sleep',
      ($0.SleepRequest value) => value.writeToBuffer(),
      $0.Payload.fromBuffer);
  static final _$hold = $grpc.ClientMethod<$0.SleepRequest, $0.Payload>(
      '/bench.Bench/Hold',
      ($0.SleepRequest value) => value.writeToBuffer(),
      $0.Payload.fromBuffer);
  static final _$lastCancel = $grpc.ClientMethod<$0.Payload, $0.Stamp>(
      '/bench.Bench/LastCancel',
      ($0.Payload value) => value.writeToBuffer(),
      $0.Stamp.fromBuffer);
}

@$pb.GrpcServiceName('bench.Bench')
abstract class BenchServiceBase extends $grpc.Service {
  $core.String get $name => 'bench.Bench';

  BenchServiceBase() {
    $addMethod($grpc.ServiceMethod<$0.Payload, $0.Payload>(
        'Unary',
        unary_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Payload.fromBuffer(value),
        ($0.Payload value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.StreamRequest, $0.Payload>(
        'ServerStream',
        serverStream_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.StreamRequest.fromBuffer(value),
        ($0.Payload value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Payload, $0.Payload>(
        'PingPong',
        pingPong,
        true,
        true,
        ($core.List<$core.int> value) => $0.Payload.fromBuffer(value),
        ($0.Payload value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.SleepRequest, $0.Payload>(
        'Sleep',
        sleep_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.SleepRequest.fromBuffer(value),
        ($0.Payload value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.SleepRequest, $0.Payload>(
        'Hold',
        hold_Pre,
        false,
        true,
        ($core.List<$core.int> value) => $0.SleepRequest.fromBuffer(value),
        ($0.Payload value) => value.writeToBuffer()));
    $addMethod($grpc.ServiceMethod<$0.Payload, $0.Stamp>(
        'LastCancel',
        lastCancel_Pre,
        false,
        false,
        ($core.List<$core.int> value) => $0.Payload.fromBuffer(value),
        ($0.Stamp value) => value.writeToBuffer()));
  }

  $async.Future<$0.Payload> unary_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Payload> $request) async {
    return unary($call, await $request);
  }

  $async.Future<$0.Payload> unary($grpc.ServiceCall call, $0.Payload request);

  $async.Stream<$0.Payload> serverStream_Pre($grpc.ServiceCall $call,
      $async.Future<$0.StreamRequest> $request) async* {
    yield* serverStream($call, await $request);
  }

  $async.Stream<$0.Payload> serverStream(
      $grpc.ServiceCall call, $0.StreamRequest request);

  $async.Stream<$0.Payload> pingPong(
      $grpc.ServiceCall call, $async.Stream<$0.Payload> request);

  $async.Future<$0.Payload> sleep_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.SleepRequest> $request) async {
    return sleep($call, await $request);
  }

  $async.Future<$0.Payload> sleep(
      $grpc.ServiceCall call, $0.SleepRequest request);

  $async.Stream<$0.Payload> hold_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.SleepRequest> $request) async* {
    yield* hold($call, await $request);
  }

  $async.Stream<$0.Payload> hold(
      $grpc.ServiceCall call, $0.SleepRequest request);

  $async.Future<$0.Stamp> lastCancel_Pre(
      $grpc.ServiceCall $call, $async.Future<$0.Payload> $request) async {
    return lastCancel($call, await $request);
  }

  $async.Future<$0.Stamp> lastCancel(
      $grpc.ServiceCall call, $0.Payload request);
}
