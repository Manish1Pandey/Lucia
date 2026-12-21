// This is a generated file - do not edit.
//
// Generated from bench.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// One message for every row: `body` sets the size, `seq` orders replies.
class Payload extends $pb.GeneratedMessage {
  factory Payload({
    $core.List<$core.int>? body,
    $fixnum.Int64? seq,
  }) {
    final result = Payload._();
    if (body != null) result.body = body;
    if (seq != null) result.seq = seq;
    return result;
  }

  Payload._();

  factory Payload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Payload()..mergeFromBuffer(data, registry);
  factory Payload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Payload()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Payload',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'bench'),
      createEmptyInstance: Payload.$_createMessage)
    ..a<$core.List<$core.int>>(
        1, _omitFieldNames ? '' : 'body', $pb.PbFieldType.OY)
    ..aInt64(2, _omitFieldNames ? '' : 'seq')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Payload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Payload copyWith(void Function(Payload) updates) =>
      super.copyWith((message) => updates(message as Payload)) as Payload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Payload() / Payload.new instead')
  static Payload create() => Payload._();
  static $pb.GeneratedMessage $_createMessage() => Payload._();
  @$core.override
  Payload createEmptyInstance() => Payload._();
  @$core.pragma('dart2js:noInline')
  static Payload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Payload>(Payload.$_createMessage);
  static Payload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get body => $_getN(0);
  @$pb.TagNumber(1)
  set body($core.List<$core.int> value) => $_setBytes(0, value);
  @$pb.TagNumber(1)
  $core.bool hasBody() => $_has(0);
  @$pb.TagNumber(1)
  void clearBody() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get seq => $_getI64(1);
  @$pb.TagNumber(2)
  set seq($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeq() => $_clearField(2);
}

class StreamRequest extends $pb.GeneratedMessage {
  factory StreamRequest({
    $core.int? count,
    $core.int? size,
  }) {
    final result = StreamRequest._();
    if (count != null) result.count = count;
    if (size != null) result.size = size;
    return result;
  }

  StreamRequest._();

  factory StreamRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamRequest()..mergeFromBuffer(data, registry);
  factory StreamRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      StreamRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StreamRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'bench'),
      createEmptyInstance: StreamRequest.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'count')
    ..aI(2, _omitFieldNames ? '' : 'size')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StreamRequest copyWith(void Function(StreamRequest) updates) =>
      super.copyWith((message) => updates(message as StreamRequest))
          as StreamRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use StreamRequest() / StreamRequest.new instead')
  static StreamRequest create() => StreamRequest._();
  static $pb.GeneratedMessage $_createMessage() => StreamRequest._();
  @$core.override
  StreamRequest createEmptyInstance() => StreamRequest._();
  @$core.pragma('dart2js:noInline')
  static StreamRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StreamRequest>(
          StreamRequest.$_createMessage);
  static StreamRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get count => $_getIZ(0);
  @$pb.TagNumber(1)
  set count($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCount() => $_has(0);
  @$pb.TagNumber(1)
  void clearCount() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get size => $_getIZ(1);
  @$pb.TagNumber(2)
  set size($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSize() => $_has(1);
  @$pb.TagNumber(2)
  void clearSize() => $_clearField(2);
}

class SleepRequest extends $pb.GeneratedMessage {
  factory SleepRequest({
    $core.int? ms,
  }) {
    final result = SleepRequest._();
    if (ms != null) result.ms = ms;
    return result;
  }

  SleepRequest._();

  factory SleepRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SleepRequest()..mergeFromBuffer(data, registry);
  factory SleepRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SleepRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SleepRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'bench'),
      createEmptyInstance: SleepRequest.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'ms')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SleepRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SleepRequest copyWith(void Function(SleepRequest) updates) =>
      super.copyWith((message) => updates(message as SleepRequest))
          as SleepRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SleepRequest() / SleepRequest.new instead')
  static SleepRequest create() => SleepRequest._();
  static $pb.GeneratedMessage $_createMessage() => SleepRequest._();
  @$core.override
  SleepRequest createEmptyInstance() => SleepRequest._();
  @$core.pragma('dart2js:noInline')
  static SleepRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SleepRequest>(
          SleepRequest.$_createMessage);
  static SleepRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get ms => $_getIZ(0);
  @$pb.TagNumber(1)
  set ms($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMs() => $_has(0);
  @$pb.TagNumber(1)
  void clearMs() => $_clearField(1);
}

class Stamp extends $pb.GeneratedMessage {
  factory Stamp({
    $fixnum.Int64? micros,
  }) {
    final result = Stamp._();
    if (micros != null) result.micros = micros;
    return result;
  }

  Stamp._();

  factory Stamp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Stamp()..mergeFromBuffer(data, registry);
  factory Stamp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Stamp()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Stamp',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'bench'),
      createEmptyInstance: Stamp.$_createMessage)
    ..aInt64(1, _omitFieldNames ? '' : 'micros')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Stamp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Stamp copyWith(void Function(Stamp) updates) =>
      super.copyWith((message) => updates(message as Stamp)) as Stamp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Stamp() / Stamp.new instead')
  static Stamp create() => Stamp._();
  static $pb.GeneratedMessage $_createMessage() => Stamp._();
  @$core.override
  Stamp createEmptyInstance() => Stamp._();
  @$core.pragma('dart2js:noInline')
  static Stamp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Stamp>(Stamp.$_createMessage);
  static Stamp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get micros => $_getI64(0);
  @$pb.TagNumber(1)
  set micros($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMicros() => $_has(0);
  @$pb.TagNumber(1)
  void clearMicros() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
