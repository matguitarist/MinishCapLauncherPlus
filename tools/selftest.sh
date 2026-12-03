#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
# Set FUSION_ROM_PATH and/or ZERO_MISSION_ROM_PATH to your own ROMs (.gba, .zip or .7z) to check them too;
# they are read in place. With APP_SELFTEST_BUILD=1 as well, each game is built (a few minutes) and played headless.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.mathieu.minishcaplauncherplus.savedState
store=/tmp/MinishCapLauncherPlus-self.store
rm -f $store $store-shm $store-wal ${store:r}.log
rm -rf ${store:r}-data ${store:r}-data-build
APP_STORE=$store ~/Applications/MinishCapLauncherPlus.app/Contents/MacOS/MinishCapLauncherPlus --selftest
