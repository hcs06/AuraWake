# AuraWake 智慧喚醒眼罩

ESP32-C3 純 BLE 智慧眼罩專題，包含 Arduino 韌體、網站控制介面、硬體接線說明與測試工具。

- [完整操作與接線說明](AuraWake_Smart_Mask/README.md)
- [Arduino 主程式](AuraWake_Smart_Mask/AuraWake_Smart_Mask.ino)
- [網站原始碼](AuraWake_Smart_Mask/site)
- [線上控制網站](https://aurawake-smart-mask.huangsimon476.chatgpt.site)

目前功能包含配戴偵測、觸控滑動亮度、點擊換色與呼吸燈、長按開關，以及提前 35 分鐘開始的定時日出喚醒。

## 換電腦繼續開發

在已登入 GitHub 的電腦下載或 clone 本私人儲存庫。Arduino IDE 開啟 `AuraWake_Smart_Mask/AuraWake_Smart_Mask.ino`，板型選擇 ESP32C3 Dev Module，安裝 ESP32 3.x 開發板套件並啟用 USB CDC On Boot。

網站開發與部署說明見 `AuraWake_Smart_Mask/site/README.md`。GitHub 保存的是專案來源；線上網站仍由 Sites 提供。

更換電腦前先 commit 並 push，另一台電腦開始修改前先 pull。不要在兩台電腦同時修改同一批檔案而未同步。

儲存庫排除套件安裝目錄、編譯輸出、暫存檔、測試影片與本機環境設定。
