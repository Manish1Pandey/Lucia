// This is a generated file - do not edit.
//
// Generated from bench.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use payloadDescriptor instead')
const Payload$json = {
  '1': 'Payload',
  '2': [
    {'1': 'body', '3': 1, '4': 1, '5': 12, '10': 'body'},
    {'1': 'seq', '3': 2, '4': 1, '5': 3, '10': 'seq'},
  ],
};

/// Descriptor for `Payload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List payloadDescriptor = $convert.base64Decode(
    'CgdQYXlsb2FkEhIKBGJvZHkYASABKAxSBGJvZHkSEAoDc2VxGAIgASgDUgNzZXE=');

@$core.Deprecated('Use streamRequestDescriptor instead')
const StreamRequest$json = {
  '1': 'StreamRequest',
  '2': [
    {'1': 'count', '3': 1, '4': 1, '5': 5, '10': 'count'},
    {'1': 'size', '3': 2, '4': 1, '5': 5, '10': 'size'},
  ],
};

/// Descriptor for `StreamRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamRequestDescriptor = $convert.base64Decode(
    'Cg1TdHJlYW1SZXF1ZXN0EhQKBWNvdW50GAEgASgFUgVjb3VudBISCgRzaXplGAIgASgFUgRzaX'
    'pl');

@$core.Deprecated('Use sleepRequestDescriptor instead')
const SleepRequest$json = {
  '1': 'SleepRequest',
  '2': [
    {'1': 'ms', '3': 1, '4': 1, '5': 5, '10': 'ms'},
  ],
};

/// Descriptor for `SleepRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sleepRequestDescriptor =
    $convert.base64Decode('CgxTbGVlcFJlcXVlc3QSDgoCbXMYASABKAVSAm1z');

@$core.Deprecated('Use stampDescriptor instead')
const Stamp$json = {
  '1': 'Stamp',
  '2': [
    {'1': 'micros', '3': 1, '4': 1, '5': 3, '10': 'micros'},
  ],
};

/// Descriptor for `Stamp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stampDescriptor =
    $convert.base64Decode('CgVTdGFtcBIWCgZtaWNyb3MYASABKANSBm1pY3Jvcw==');
