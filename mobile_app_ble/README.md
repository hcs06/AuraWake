# AuraWake Android App · 0.2.0+6

以 Flutter 製作介面，透過 Android 原生 BLE 連接 AuraWake-C3。沿用專題團隊的手機介面設計，加入 C3 相容性調整、呼吸週期及聲音喚醒。此目錄提供原始碼，不含 APK、簽章金鑰或個人音檔。

| 舒適光 | 日出喚醒 | 心情光 |
| --- | --- | --- |
| ![舒適光](docs/screenshots/home.png) | ![喚醒](docs/screenshots/wake.png) | ![心情光](docs/screenshots/mood.png) |

上圖為初版介面示意。首次啟動可使用展示模式，或點「連接眼罩」選擇實體裝置。

- 舒適光、四色心情光、恆亮及呼吸。新版韌體支援 6、10、15 秒及頻率顯示，使用 BLE 指令 `R:6`、`R:10`、`R:15`，由狀態 `d[28]` 回報。未提供此欄位的舊韌體顯示固定 4 秒。
- 最終起床時間前 20 分鐘開始日出，15 分鐘漸亮，接著維持白天光。手機聲音獨立於眼罩燈光，請在聲音設定啟用並允許通知與精準鬧鐘，再儲存實機排程。
- 可選本機 MP3 或含音軌的 MP4、調音量、試聽及貪睡 5 分鐘。15 秒日出預覽不會自動播放鈴聲。鎖屏與背景播放仍需在目標手機驗證。

## 建置

使用 Flutter 3.47.2、Dart 3.13.2、JDK 17、Android SDK 36。從本目錄執行：

```sh
flutter pub get
dart analyze lib test
flutter test
flutter build apk --debug
```

Windows 路徑含中文時可使用 [建置腳本](tools/build_debug.ps1)。正式更新請沿用自己的簽章金鑰。設計與字型來源見 [DESIGN.md](DESIGN.md) 和 [Outfit 授權](assets/OFL.txt)。
