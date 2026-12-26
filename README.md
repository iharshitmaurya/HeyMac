<div align="center">

<img src="assets/logo.svg" width="88" alt="">

# Hey Mac

**Wake your Mac. Look at the camera. Get back to work.**

Unlock your screen and protect individual apps with face recognition that runs on your Mac.

<a href="https://github.com/iharshitmaurya/HeyMac">
  <img src="assets/star-heymac-arrow.png" width="540" alt="Built for Mac users, like you. Star Hey Mac and help others find it. Select Star at the top right of the repository.">
</a>

<p align="center"><a href="https://github.com/iharshitmaurya/HeyMac/releases/latest/download/HeyMac.dmg"><img src="https://img.shields.io/badge/Download_Hey_Mac-0071E3?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="Download Hey Mac for macOS" height="28"></a> <a href="https://github.com/iharshitmaurya/HeyMac"><img src="https://img.shields.io/github/stars/iharshitmaurya/HeyMac?style=for-the-badge&amp;label=%E2%98%85%20Stars&amp;color=FFCC4D&amp;labelColor=24292f" alt="GitHub stars" height="28"></a> <img src="https://komarev.com/ghpvc/?username=iharshitmaurya&amp;repo=HeyMac&amp;label=Views&amp;color=0071E3&amp;style=for-the-badge" alt="Views" height="28"></p>

Apple Silicon and Intel (beta) · macOS 14 or later · [Install with Homebrew](#homebrew) · [Release notes](https://github.com/iharshitmaurya/HeyMac/releases/latest)

</div>

---

## Choose what to protect

| | How it works |
| --- | --- |
| **Lock Screen** | Wake your Mac, or come back to it, and look at the camera. After you lock it, Hey Mac waits until you’ve left the camera’s view before it will unlock again. An animation near the notch shows when Hey Mac is scanning and whether it recognized you. |
| **App Lock** | Choose apps like Messages, Notes, or Mail. When you open a locked app, Hey Mac blurs it until you authenticate with your face, Touch ID, or your Mac password. |

Use either feature on its own or turn on both. For App Lock, you can blur just the selected app or the whole screen. Set each app to lock again when you switch away or after a delay.

## Install

[Download the latest DMG](https://github.com/iharshitmaurya/HeyMac/releases/latest/download/HeyMac.dmg), open it, and drag **Hey Mac** into **Applications**.

<a href="https://github.com/iharshitmaurya/HeyMac/releases/latest/download/HeyMac.dmg">
  <img src="https://img.shields.io/badge/↓%20Download%20HeyMac-0071E3?style=for-the-badge&logo=apple&logoColor=white" alt="Download Hey Mac"/>
</a>

> [!NOTE]
> If macOS blocks the app, verify that you downloaded it from this repository’s releases. Then go to **System Settings → Privacy & Security → Open Anyway**.

### Homebrew

```bash
brew install --cask iharshitmaurya/tap/heymac
```

## Set up Hey Mac

1. Open **Hey Mac** and choose **Lock Screen**, **App Lock**, or both.
2. Allow camera access, enroll your face, and complete the recognition test.
3. For **Lock Screen**, grant Accessibility access and save your Mac login password. For **App Lock**, pick the apps you want to protect.

To try Lock Screen, press **Control + Command + Q** to lock your Mac, move out of the camera’s view for a few seconds, then look at the camera. You can pause recognition or change settings from the Hey Mac menu bar icon.

## What stays on your Mac

- **Face data.** Hey Mac processes camera frames locally and stores an encrypted numerical representation of your face. It doesn’t save enrollment photos. macOS Keychain protects the encryption key.
- **Login password.** Lock Screen stores your password encrypted on your Mac and uses Accessibility to enter it after a successful match. App Lock alone doesn’t require saving your login password.

## Limits to know

Hey Mac uses a regular camera. Its liveness check helps reject photos and screens, but it lacks the depth sensing of Apple’s Face ID. You still need your password for the first login after a restart.

App Lock covers windows to discourage casual viewing. The protected apps keep running behind the blur.

## Star history

[![Hey Mac GitHub stars over time](https://api.star-history.com/svg?repos=iharshitmaurya/HeyMac&type=Date)](https://star-history.com/#iharshitmaurya/HeyMac&Date)
