// This is a generated file - do not edit.
//
// Generated from interop.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// The messages and service the interop tests drive (lucia_grpc client
/// against the official package:grpc server).
class Echo extends $pb.GeneratedMessage {
  factory Echo({
    $core.String? text,
    $core.List<$core.int>? body,
    $core.int? count,
    $core.int? status,
    $core.int? sleepMs,
  }) {
    final result = Echo._();
    if (text != null) result.text = text;
    if (body != null) result.body = body;
    if (count != null) result.count = count;
    if (status != null) result.status = status;
    if (sleepMs != null) result.sleepMs = sleepMs;
    return result;
  }

  Echo._();

  factory Echo.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Echo()..mergeFromBuffer(data, registry);
  factory Echo.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Echo()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Echo',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'interop'),
      createEmptyInstance: Echo.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'text')
    ..a<$core.List<$core.int>>(
        2, _omitFieldNames ? '' : 'body', $pb.PbFieldType.OY)
    ..aI(3, _omitFieldNames ? '' : 'count')
    ..aI(4, _omitFieldNames ? '' : 'status')
    ..aI(5, _omitFieldNames ? '' : 'sleepMs')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Echo clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Echo copyWith(void Function(Echo) updates) =>
      super.copyWith((message) => updates(message as Echo)) as Echo;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Echo() / Echo.new instead')
  static Echo create() => Echo._();
  static $pb.GeneratedMessage $_createMessage() => Echo._();
  @$core.override
  Echo createEmptyInstance() => Echo._();
  @$core.pragma('dart2js:noInline')
  static Echo getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Echo>(Echo.$_createMessage);
  static Echo? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get text => $_getSZ(0);
  @$pb.TagNumber(1)
  set text($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasText() => $_has(0);
  @$pb.TagNumber(1)
  void clearText() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.List<$core.int> get body => $_getN(1);
  @$pb.TagNumber(2)
  set body($core.List<$core.int> value) => $_setBytes(1, value);
  @$pb.TagNumber(2)
  $core.bool hasBody() => $_has(1);
  @$pb.TagNumber(2)
  void clearBody() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get count => $_getIZ(2);
  @$pb.TagNumber(3)
  set count($core.int value) => $_setSignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCount() => $_has(2);
  @$pb.TagNumber(3)
  void clearCount() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get status => $_getIZ(3);
  @$pb.TagNumber(4)
  set status($core.int value) => $_setSignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasStatus() => $_has(3);
  @$pb.TagNumber(4)
  void clearStatus() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get sleepMs => $_getIZ(4);
  @$pb.TagNumber(5)
  set sleepMs($core.int value) => $_setSignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasSleepMs() => $_has(4);
  @$pb.TagNumber(5)
  void clearSleepMs() => $_clearField(5);
}

class ErrorInfo extends $pb.GeneratedMessage {
  factory ErrorInfo({
    $core.String? reason,
    $core.String? domain,
  }) {
    final result = ErrorInfo._();
    if (reason != null) result.reason = reason;
    if (domain != null) result.domain = domain;
    return result;
  }

  ErrorInfo._();

  factory ErrorInfo.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ErrorInfo()..mergeFromBuffer(data, registry);
  factory ErrorInfo.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ErrorInfo()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ErrorInfo',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'interop'),
      createEmptyInstance: ErrorInfo.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'reason')
    ..aOS(2, _omitFieldNames ? '' : 'domain')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ErrorInfo clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ErrorInfo copyWith(void Function(ErrorInfo) updates) =>
      super.copyWith((message) => updates(message as ErrorInfo)) as ErrorInfo;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ErrorInfo() / ErrorInfo.new instead')
  static ErrorInfo create() => ErrorInfo._();
  static $pb.GeneratedMessage $_createMessage() => ErrorInfo._();
  @$core.override
  ErrorInfo createEmptyInstance() => ErrorInfo._();
  @$core.pragma('dart2js:noInline')
  static ErrorInfo getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ErrorInfo>(ErrorInfo.$_createMessage);
  static ErrorInfo? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get reason => $_getSZ(0);
  @$pb.TagNumber(1)
  set reason($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasReason() => $_has(0);
  @$pb.TagNumber(1)
  void clearReason() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get domain => $_getSZ(1);
  @$pb.TagNumber(2)
  set domain($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDomain() => $_has(1);
  @$pb.TagNumber(2)
  void clearDomain() => $_clearField(2);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
