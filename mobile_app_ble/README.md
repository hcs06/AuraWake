# AuraWake Android App · 0.3.5+12

以手機鬧鐘為主，支援搭配 AuraWake-C3 單次日出排程。使用 Flutter 介面、Android AlarmManager 和原生 BLE。此目錄不含個人音檔、安裝檔或簽章金鑰。

| 鬧鐘 | 編輯 | 眼罩 | 設定 |
| --- | --- | --- | --- |
| ![鬧鐘](docs/screenshots/alarms.png) | ![編輯](docs/screenshots/editor.png) | ![眼罩](docs/screenshots/mask.png) | ![設定](docs/screenshots/settings.png) |

## 使用方式

- **鬧鐘**　點「新增鬧鐘」或右上角的加號，按儲存後啟用。點頂部時間可編輯下一個鬧鐘。翻牌左邊是小時，右邊是分鐘。點上半部加一、下半部減一，也可上下滑動。星期留空即為單次，可分別選擇音樂、眼罩或兩者。點上排卡片開關音樂或眼罩，有勾號表示已開啟。點音樂卡底部的曲名可換歌，保留原有開關狀態。下排可試聽、拖動音量條或調整貪睡時間。手機響鈴需通知和精準鬧鐘權限。音量為系統鬧鐘音量的相對比例，請先試聽。通知可停止或貪睡，未操作時五分鐘後停止。
- **眼罩**　選擇實體裝置以同步最近一次眼罩喚醒。提前 20 分鐘開始，15 分鐘漸亮。點「眼罩喚醒」卡底部的預覽或漸亮時間可查看日出效果。啟用後可從下方連接眼罩。眼罩須有電並配戴，展示模式只模擬眼罩，手機鬧鐘仍會響。離線編輯或取消時，眼罩可能保留舊排程。請在每次喚醒前開啟 App 連線，確認已同步。貪睡只延後手機鈴聲。
- **設定**　「基本設定」中的預設音量、鈴聲與貪睡套用至新增的鬧鐘。音量漸強、震動及時間顯示為共用設定。從「我的音樂」匯入不超過 100 MB 的 MP3，App 會保留副本。刪除副本後相關鬧鐘回到系統鈴聲，不影響原始檔。

## 建置

使用 Flutter 3.47.2、Dart 3.13.2、JDK 17、Android SDK 36。從本目錄執行：

```sh
flutter pub get
dart analyze lib test
flutter test
flutter build apk --debug
```

Windows 路徑含中文時可使用 [建置腳本](tools/build_debug.ps1)。正式更新請沿用自己的簽章金鑰。設計與字型來源見 [DESIGN.md](DESIGN.md) 和 [Outfit 授權](assets/OFL.txt)。
