#!/bin/sh
# App size added by each client: AOT executables and dart2js -O4 output,
# each minus the same app without a gRPC client (size/base_app.dart).
set -e
cd "$(dirname "$0")/.."
OUT=${TMPDIR:-/tmp}/grpcsize; mkdir -p $OUT
for a in base_app lucia_app grpc_app; do dart compile exe size/$a.dart -o $OUT/$a >/dev/null; done
for a in base_app lucia_web grpc_web base_app_in_lucia lucia_web_in_lucia grpc_web_in_lucia; do dart compile js -O4 size/$a.dart -o $OUT/$a.js >/dev/null; done
sz() { stat -f %z "$1" 2>/dev/null || stat -c %s "$1"; }
gz() { gzip -9 -c "$1" | wc -c | tr -d ' '; }
B=$(sz $OUT/base_app); BJ=$(sz $OUT/base_app.js); BG=$(gz $OUT/base_app.js)
echo "{"
echo "  \"aot_lucia_added\": $(( $(sz $OUT/lucia_app) - B )),"
echo "  \"aot_grpc_added\": $(( $(sz $OUT/grpc_app) - B )),"
echo "  \"js_lucia_added\": $(( $(sz $OUT/lucia_web.js) - BJ )),"
echo "  \"js_grpc_added\": $(( $(sz $OUT/grpc_web.js) - BJ )),"
echo "  \"js_gz_lucia_added\": $(( $(gz $OUT/lucia_web.js) - BG )),"
echo "  \"js_gz_grpc_added\": $(( $(gz $OUT/grpc_web.js) - BG )),"
LJ=$(sz $OUT/base_app_in_lucia.js); LG=$(gz $OUT/base_app_in_lucia.js)
echo "  \"in_lucia_app_js_lucia_added\": $(( $(sz $OUT/lucia_web_in_lucia.js) - LJ )),"
echo "  \"in_lucia_app_js_grpc_added\": $(( $(sz $OUT/grpc_web_in_lucia.js) - LJ )),"
echo "  \"in_lucia_app_js_gz_lucia_added\": $(( $(gz $OUT/lucia_web_in_lucia.js) - LG )),"
echo "  \"in_lucia_app_js_gz_grpc_added\": $(( $(gz $OUT/grpc_web_in_lucia.js) - LG ))"
echo "}"
