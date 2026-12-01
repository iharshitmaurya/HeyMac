<div align="center">

<img src="assets/logo.svg" width="90" alt="Animated Hey Mac Logo" style="margin-bottom: 20px; box-shadow: 0 10px 20px rgba(0,0,0,0.15); border-radius: 22px;"/>

# Hey Mac

**Your face is the password.**<br>
Unlock your Mac's lock screen and secure individual apps with a single look.

<br>

![macOS](https://img.shields.io/badge/macOS-14.0%2B-black?style=for-the-badge&logo=apple&logoColor=white)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-Native-0071E3?style=for-the-badge&logo=apple&logoColor=white)
![Privacy](https://img.shields.io/badge/100%25-On--Device-34C759?style=for-the-badge&logo=shield&logoColor=white)
![Views](https://komarev.com/ghpvc/?username=iharshitmaurya&repo=HeyMac&label=Views&color=0071E3&style=for-the-badge)

</div>

<br>

---

## ✨ Features

Hey Mac bridges the gap between iOS-level convenience and macOS security, bringing native-feeling facial recognition to your desktop.

*   🔓 **Zero-Touch Unlock:** Wake your Mac, look at the screen, and you're immediately logged in. No keyboard required.
*   🛡️ **Application-Level Shielding:** Protect sensitive apps (Messages, Notes, Mail). Unauthorized viewers see a blurred interface until your identity is verified via Face, Touch ID, or password.
*   🌫️ **Adaptive Privacy Blurs:** Choose your obfuscation level. Blur the entire display for maximum privacy, or strictly blur the locked application window to maintain workflow context.
*   ⏱️ **Intelligent Relock Policies:** Granular control per application. Require authentication immediately upon launch, after a set duration (5-15 mins), or gracefully lock after you switch focus away from the app.
*   🏝️ **Dynamic Notch Island:** A fluid, native-feeling UI drops down from the macOS notch, providing instant visual feedback during biometric scans.
*   🧑‍🚀 **Frictionless Onboarding:** Choose Lock Screen, App Lock, or both, then follow the setup steps needed for those features.

---

## 📦 Install

### Download

> ⚠️  **IMPORTANT:** If macOS blocks Hey Mac, go to **System Settings → Privacy & Security → Open Anyway**.

Download the latest `.dmg` and drag **Hey Mac** into your Applications folder.

<a href="https://github.com/iharshitmaurya/HeyMac/releases/latest/download/HeyMac.dmg">
  <img src="https://img.shields.io/badge/↓%20Download%20HeyMac-0071E3?style=for-the-badge&logo=apple&logoColor=white" alt="Download Hey Mac"/>
</a>

### Homebrew

```bash
brew install --cask iharshitmaurya/tap/heymac
```
---

## 🔒 Private & Secure by Design

Security is not an afterthought; it is the foundation of Hey Mac. This application operates on a strict zero-trust, local-only model.

> **100% On-Device Processing:** All facial recognition is handled locally by the Apple Neural Engine via Core ML. **No data ever leaves your machine.**

*   **Zero Photo Storage:** Hey Mac does not save images of your face. It generates a mathematical, numeric embedding of your facial structure, stored encrypted on this Mac, with its encryption key protected by **macOS Keychain**.
*   **Anti-Spoofing:** A built-in liveness check helps reject photos and screens held up to the camera. Hey Mac uses your Mac's regular camera, not a depth sensor like Face ID on iPhone, so keep a strong password.
*   **Quit Protection:** If Hey Mac is securing an app, quitting the app requires biometric authentication. A background launch agent can restart Hey Mac after unexpected termination.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=iharshitmaurya/HeyMac&type=Date)](https://star-history.com/#iharshitmaurya/HeyMac&Date)
