#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.ali.storagebuddy.savedState
store=/tmp/StorageBuddy-self.store
rm -f $store $store-shm $store-wal
home=/tmp/StorageBuddy-home
rm -rf $home
drive=/tmp/StorageBuddy-gdrive-$$
mkdir -p $drive
APP_GDRIVE=$drive APP_HOME=$home APP_STORE=$store ~/Applications/StorageBuddy.app/Contents/MacOS/StorageBuddy --selftest
