# Sourced on the remote Mac (copied to ~/lucia-bench/env.sh by sync.sh).
# Keeps every cache inside ~/lucia-bench so nothing else on that Mac changes.
export LB="$HOME/lucia-bench"
export PATH="$LB/bin:/Users/Development/flutter/bin:/Users/Development/flutter/bin/cache/dart-sdk/bin:$PATH"
export PUB_CACHE="$LB/pub-cache"
export GRADLE_USER_HOME="$LB/gradle-home"
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
export ANDROID_HOME="$LB/android-sdk"   # symlinks into ~/Library/Android/sdk plus own system image; new installs land here
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_AVD_HOME="$LB/avd"
export ANDROID_EMULATOR_HOME="$LB/android-home"
export ANDROID_USER_HOME="$LB/android-home"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$JAVA_HOME/bin:$PATH"
export CHROME_EXECUTABLE="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
export FLUTTER_SUPPRESS_ANALYTICS=true
export CI=true
