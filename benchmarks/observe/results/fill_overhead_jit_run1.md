| Option | baseline ns | prod (filtered) ns | prod overhead | dev ns | dev overhead |
|---|---:|---:|---:|---:|---:|
| lucia | 25 | 24 | +-1 | 315 | +289 |
| bloc+logger | 39294 | 35400 | +-3895 | 37559 | +-1735 |
| bloc+talker | 43716 | 37262 | +-6454 | 45092 | +1375 |
| riverpod+logging | 3315 | 3471 | +156 | 5344 | +2029 |
| riverpod+talker | 3307 | 3776 | +469 | 9374 | +6066 |
| getx | 25 | 145 | +120 | 1486 | +1461 |
| bloc+sentry | 34055 | 34084 | +29 | 117018 | +82963 |
| bloc+crashlytics | 41695 | 36727 | +-4968 | 36666 | +-5029 |
| provider+logging | 35 | 33 | +-2 | 1403 | +1368 |
| mobx+logging | 481 | 475 | +-6 | 2331 | +1850 |
| signals+logging | 395 | 384 | +-11 | 1570 | +1175 |
| redux+logging | 60 | 58 | +-2 | 1470 | +1410 |
BLoC observer path alone (onTransition called directly):
| Option | no observer ns | prod (filtered) ns | dev ns |
|---|---:|---:|---:|
| bloc+logger | 0 | 228 | 1571 |
| bloc+talker | 5 | 788 | 5017 |
| bloc+sentry | 5 | 115 | 63607 |
| bloc+crashlytics | 3 | 125 | 1560 |
