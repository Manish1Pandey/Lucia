#!/bin/zsh
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"; . "$LUCIA_ROOT/tools/remote/machines.sh"
# One-time: create AVD lucia_bench (android-36 google_apis_playstore arm64, Pixel 7 size) under
# ~/lucia-bench/avd. Written by hand: avdmanager resolves the SDK symlinks to ~/Library and
# does not see the system image kept in ~/lucia-bench/android-sdk.
ssh -o BatchMode=yes -o HostKeyAlias=$LUCIA_BENCH_ALIAS $LUCIA_BENCH_SSH 'source ~/lucia-bench/env.sh
  mkdir -p $ANDROID_AVD_HOME/lucia_bench.avd $LB/android-home $LB/tmp
  printf "avd.ini.encoding=UTF-8\npath=$ANDROID_AVD_HOME/lucia_bench.avd\npath.rel=avd/lucia_bench.avd\ntarget=android-36\n" > $ANDROID_AVD_HOME/lucia_bench.ini
  cat > $ANDROID_AVD_HOME/lucia_bench.avd/config.ini <<CFG
AvdId=lucia_bench
avd.ini.displayname=lucia_bench
avd.ini.encoding=UTF-8
abi.type=arm64-v8a
hw.cpu.arch=arm64
hw.cpu.ncore=4
hw.ramSize=4096
vm.heapSize=512
disk.dataPartition.size=8G
hw.lcd.width=1080
hw.lcd.height=2400
hw.lcd.density=420
hw.keyboard=yes
hw.gpu.enabled=yes
hw.gpu.mode=host
hw.device.manufacturer=Google
hw.device.name=pixel_7
image.sysdir.1=system-images/android-36/google_apis_playstore/arm64-v8a/
tag.id=google_apis_playstore
tag.display=Google Play
PlayStore.enabled=yes
fastboot.forceColdBoot=yes
CFG
  emulator -list-avds'
