#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

EMULATOR_JAVA_HOME="${EMULATOR_JAVA_HOME:-${JAVA25_HOME:-$HOME/tools/jdk25}}"
GRADLE_JAVA_HOME="${GRADLE_JAVA_HOME:-${JAVA21_HOME:-$HOME/tools/jdk21}}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"

if [ ! -x "$EMULATOR_JAVA_HOME/bin/java" ]; then
  echo "Set EMULATOR_JAVA_HOME or JAVA25_HOME to a JDK 25 installation for firebase-tools." >&2
  exit 2
fi
if [ ! -x "$GRADLE_JAVA_HOME/bin/java" ]; then
  echo "Set GRADLE_JAVA_HOME or JAVA21_HOME to a JDK installation supported by Android Gradle." >&2
  exit 2
fi
if [ ! -x node_modules/.bin/firebase ]; then
  npm ci
fi

export JAVA_HOME="$EMULATOR_JAVA_HOME"
export PATH="$EMULATOR_JAVA_HOME/bin:$PATH"

child_command="env JAVA_HOME='$GRADLE_JAVA_HOME' ANDROID_HOME='$ANDROID_HOME' ANDROID_SDK_ROOT='$ANDROID_SDK_ROOT' PATH='$GRADLE_JAVA_HOME/bin:/usr/local/bin:/usr/bin:/bin' ./gradlew :app:testDebugUnitTest --tests com.example.FirestoreKindBudgetRepositoryBehaviorTest --tests com.example.LocalKindBudgetRepositoryBehaviorTest --tests com.example.FirestorePersonalFinanceRepositoryBehaviorTest --tests com.example.LocalPersonalFinanceRepositoryBehaviorTest"
npx firebase emulators:exec --only firestore,auth --project demo-no-project "$child_command"
