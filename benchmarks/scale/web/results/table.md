
### JS (ms for 10,000 stores; median of per-load medians, (best single run))

| Library | method | create | change one (10k sets) | change all | dispose | empty flush |
|---|---|---|---|---|---|---|
| Lucia | dart compile | 0.06 (0.04) | 0.07 (0.05) | 0.07 (0.05) | 0.03 (0.02) | 0.00 (0.00) |
| Riverpod | dart compile | 15.38 (12.62) | 4.56 (4.21) | 5.33 (4.49) | 13.15 (10.50) | 0.01 (0.00) |
| BLoC | dart compile | 0.29 (0.27) | 0.29 (0.26) | 0.34 (0.32) | 2.45 (2.33) | 0.00 (0.00) |
| GetX | flutter build web | 1.50 (1.48) | 0.12 (0.11) | 0.12 (0.12) | 1.70 (1.67) | 0.00 (0.00) |
| Provider | flutter build web | 0.22 (0.21) | 0.07 (0.07) | 0.07 (0.06) | 0.03 (0.02) | 0.00 (0.00) |
| MobX | dart compile | 1.31 (1.24) | 1.22 (1.17) | 1.26 (1.20) | 0.46 (0.40) | 0.00 (0.00) |
| signals | dart compile | 0.66 (0.42) | 0.34 (0.31) | 0.38 (0.35) | 0.26 (0.22) | 0.00 (0.00) |
| Redux | dart compile | 1.03 (0.98) | 0.14 (0.12) | 0.19 (0.16) | 2.09 (1.97) | 0.00 (0.00) |
| Lucia (cross-check) | flutter build web | 0.10 (0.07) | 0.08 (0.06) | 0.08 (0.06) | 0.04 (0.02) | 0.00 (0.00) |

### WASM (ms for 10,000 stores; median of per-load medians, (best single run))

| Library | method | create | change one (10k sets) | change all | dispose | empty flush |
|---|---|---|---|---|---|---|
| Lucia | dart compile | 0.04 (0.03) | 0.10 (0.09) | 0.09 (0.08) | 0.04 (0.03) | 0.00 (0.00) |
| Riverpod | dart compile | 15.24 (13.64) | 1.77 (1.73) | 2.22 (2.02) | 4.67 (3.00) | 0.00 (0.00) |
| BLoC | dart compile | 0.20 (0.19) | 0.31 (0.29) | 0.37 (0.36) | 1.85 (1.70) | 0.00 (0.00) |
| GetX | flutter build web | 0.46 (0.43) | 0.20 (0.19) | 0.25 (0.24) | 0.98 (0.95) | 0.00 (0.00) |
| Provider | flutter build web | 0.15 (0.12) | 0.08 (0.07) | 0.08 (0.07) | 0.04 (0.03) | 0.00 (0.00) |
| MobX | dart compile | 1.11 (0.78) | 0.71 (0.67) | 0.79 (0.72) | 0.42 (0.30) | 0.00 (0.00) |
| signals | dart compile | 0.58 (0.33) | 0.36 (0.34) | 0.39 (0.36) | 0.21 (0.19) | 0.00 (0.00) |
| Redux | dart compile | 0.79 (0.67) | 0.16 (0.14) | 0.20 (0.17) | 1.60 (1.37) | 0.00 (0.00) |
| Lucia (cross-check) | flutter build web | 0.05 (0.03) | 0.12 (0.08) | 0.12 (0.08) | 0.05 (0.03) | 0.00 (0.00) |
