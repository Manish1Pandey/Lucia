// This is a generated file - do not edit.
//
// Generated from interop.proto.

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

@$core.Deprecated('Use echoDescriptor instead')
const Echo$json = {
  '1': 'Echo',
  '2': [
    {'1': 'text', '3': 1, '4': 1, '5': 9, '10': 'text'},
    {'1': 'body', '3': 2, '4': 1, '5': 12, '10': 'body'},
    {'1': 'count', '3': 3, '4': 1, '5': 5, '10': 'count'},
    {'1': 'status', '3': 4, '4': 1, '5': 5, '10': 'status'},
    {'1': 'sleep_ms', '3': 5, '4': 1, '5': 5, '10': 'sleepMs'},
  ],
};

/// Descriptor for `Echo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List echoDescriptor = $convert.base64Decode(
    'CgRFY2hvEhIKBHRleHQYASABKAlSBHRleHQSEgoEYm9keRgCIAEoDFIEYm9keRIUCgVjb3VudB'
    'gDIAEoBVIFY291bnQSFgoGc3RhdHVzGAQgASgFUgZzdGF0dXMSGQoIc2xlZXBfbXMYBSABKAVS'
    'B3NsZWVwTXM=');

@$core.Deprecated('Use errorInfoDescriptor instead')
const ErrorInfo$json = {
  '1': 'ErrorInfo',
  '2': [
    {'1': 'reason', '3': 1, '4': 1, '5': 9, '10': 'reason'},
    {'1': 'domain', '3': 2, '4': 1, '5': 9, '10': 'domain'},
  ],
};

/// Descriptor for `ErrorInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List errorInfoDescriptor = $convert.base64Decode(
    'CglFcnJvckluZm8SFgoGcmVhc29uGAEgASgJUgZyZWFzb24SFgoGZG9tYWluGAIgASgJUgZkb2'
    '1haW4=');
