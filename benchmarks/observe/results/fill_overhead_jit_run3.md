| Option | baseline ns | prod (filtered) ns | prod overhead | dev ns | dev overhead |
|---|---:|---:|---:|---:|---:|
| lucia | 46 | 46 | +0 | 513 | +468 |
| bloc+logger | 54006 | 36325 | +-17681 | 38640 | +-15366 |
| bloc+talker | 35303 | 38723 | +3419 | 45572 | +10268 |
| riverpod+logging | 3604 | 3760 | +156 | 6906 | +3302 |
| riverpod+talker | 4728 | 3924 | +-804 | 9625 | +4896 |
| getx | 26 | 149 | +123 | 1499 | +1472 |
| bloc+sentry | 34214 | 34234 | +20 | 115711 | +81497 |
| bloc+crashlytics | 34023 | 34501 | +477 | 35736 | +1713 |
| provider+logging | 33 | 33 | +-0 | 1479 | +1446 |
| mobx+logging | 500 | 485 | +-15 | 2334 | +1834 |
| signals+logging | 385 | 376 | +-10 | 1573 | +1188 |
| redux+logging | 58 | 60 | +1 | 1569 | +1510 |
BLoC observer path alone (onTransition called directly):
| Option | no observer ns | prod (filtered) ns | dev ns |
|---|---:|---:|---:|
| bloc+logger | 0 | 232 | 1600 |
| bloc+talker | 5 | 829 | 5067 |
| bloc+sentry | 4 | 117 | 56052 |
| bloc+crashlytics | 3 | 136 | 1592 |
