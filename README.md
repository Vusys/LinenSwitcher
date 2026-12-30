# Linen Switcher

<img src="screenshot.png" width="320" alt="Cards for the Home screen, Clock and Stocks on grey linen, with app icons underneath">

A full-screen app switcher for jailbroken iOS 6. It works like the iOS 7 switcher, but looks like iOS 6: app cards on
Notification Center's linen, with a row of icons underneath.

Double-press Home to open it. Tap a card or icon to switch to that app, or the first card for the Home screen. Swipe a
card up to quit the app, or the Home screen's card to close every app, which asks first. Tap the linen or press Home to
go back.

It saves a picture of each app as you leave it, in `/var/mobile/Library/Caches/com.vusys.linenswitcher`, because iOS
doesn't keep one for every app. Quitting an app from the switcher deletes its picture.

To turn it off, use the switch in Settings > Linen Switcher.

## Install

Download the `.deb` from [Releases](https://github.com/Vusys/LinenSwitcher/releases), copy it to the device, then run
this there as root:

    dpkg -i com.vusys.linenswitcher_*.deb
    killall SpringBoard

It needs iOS 6, MobileSubstrate and PreferenceLoader.

## Build

You need [Theos](https://theos.dev) and an iPhoneOS 6.1 SDK.

    make package FINALPACKAGE=1

The package goes in `debs/packages`. Each `make package` takes the next number from `build-number`, which shows in the
package version and the settings pane.

`make package LS_DEBUG=1` makes a test build that runs commands written to `/tmp/linen-command` on the device, so the
switcher can be driven over SSH. The commands are at the end of `Tweak.x`. Don't release a test build: any process on
the device can use them, including to unlock the screen.

## Status

Developed on an emulated iPod touch 4G with iOS 6.1.6, and installed on an iPhone 4S with iOS 6.0, an iPhone 5 with
iOS 6.1.4 and an iPad 4 with iOS 6.1.3. The private API it uses was checked against SpringBoard from 6.0 and 6.1.3.
Landscape has only been tested on the emulated iPod.

## Licence

[MIT](LICENSE)
