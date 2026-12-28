# Linen Switcher

A full-screen app switcher for jailbroken iOS 6. It works like the iOS 7 switcher, but looks like iOS 6: app cards on
Notification Center's linen, with a row of icons underneath.

Double-press Home to open it. Tap a card or icon to switch to that app, or the first card for the Home screen. Swipe a
card up to quit the app. Tap the linen or press Home to go back.

It saves a picture of each app as you leave it, in `/var/mobile/Library/Caches/com.vusys.linenswitcher`, because iOS
doesn't keep one for every app. Quitting an app from the switcher deletes its picture.

## Build

You need [Theos](https://theos.dev) and an iPhoneOS 6.1 SDK.

    make package FINALPACKAGE=1

The package goes in `debs/packages`. Each `make package` takes the next number from `build-number`, which shows in the
package version and the settings pane.

`make package LS_DEBUG=1` makes a test build that runs commands written to `/tmp/linen-command` on the device, so the
switcher can be driven over SSH. The commands are at the end of `Tweak.x`. Don't release a test build: any process on
the device can use them, including to unlock the screen.

## Status

Developed on an emulated iPod touch 4G with iOS 6.1.6. Not yet tested on real hardware, or in landscape with a real
rotation. The gestures have had little testing. The package allows iOS 6.0 to 6.x, but the private API was only checked against SpringBoard from 6.1.3.
