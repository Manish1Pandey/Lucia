| Option | baseline ns | prod (filtered) ns | prod overhead | dev ns | dev overhead |
|---|---:|---:|---:|---:|---:|
| lucia | 35 | 25 | +-10 | 317 | +282 |
| bloc+logger | 36782 | 38167 | +1386 | 39461 | +2679 |
| bloc+talker | 37233 | 38263 | +1029 | 46102 | +8868 |
| riverpod+logging | 3703 | 3919 | +216 | 6004 | +2301 |
| riverpod+talker | 4269 | 4618 | +349 | 10125 | +5856 |
| getx | 27 | 157 | +130 | 1550 | +1523 |
| bloc+sentry | 38568 | 36506 | +-2063 | 137798 | +99229 |
| bloc+crashlytics | 53207 | 53130 | +-77 | 57013 | +3806 |
| provider+logging | 35 | 34 | +-1 | 1823 | +1788 |
| mobx+logging | 746 | 744 | +-2 | 4028 | +3282 |
| signals+logging | 680 | 520 | +-160 | 1648 | +968 |
| redux+logging | 81 | 70 | +-11 | 2150 | +2070 |
BLoC observer path alone (onTransition called directly):
| Option | no observer ns | prod (filtered) ns | dev ns |
|---|---:|---:|---:|
| bloc+logger | 0 | 389 | 2557 |
| bloc+talker | 5 | 1348 | 8866 |
| bloc+sentry | 5 | 221 | 60788 |
| bloc+crashlytics | 6 | 203 | 2357 |
