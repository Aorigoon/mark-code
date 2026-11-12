#!/bin/bash
# Installs the test APK, opens Mark and saves screenshots + logcat to probe/.
mkdir -p probe
adb install -r build/app/outputs/flutter-apk/app-release.apk > probe/install.txt 2>&1
adb logcat -c
adb shell am start -n com.aorigoon.mark/.MainActivity > probe/start.txt 2>&1
for t in 5 12 25 45 75 110; do
  sleep $(( t - ${last:-0} )); last=$t
  adb exec-out screencap -p > probe/shot_${t}s.png
done
adb shell input tap 540 1900; sleep 5; adb exec-out screencap -p > probe/shot_tap.png
adb logcat -d > probe/logcat.txt
adb logcat -d -s flutter > probe/flutter.txt
adb shell dumpsys activity top | head -60 > probe/top.txt
true
