# AuraWake 智慧喚醒眼罩

ESP32-C3 純 BLE 智慧眼罩專題，包含 Arduino 韌體、網站控制介面、硬體接線說明與測試工具。

- [完整操作與接線說明](AuraWake_Smart_Mask/README.md)
- [最新版：AuraWake 展示 0.4.12 原始碼](AuraWake_Demo_0412/)（基於 [ivan17lai 的 v0.4.12](https://github.com/ivan17lai/AuraWake/releases/tag/v0.4.12)，獨立安裝）
- [一般版 Android App 0.4.11 原始碼](mobile_app_ble/)
- [Arduino 主程式](AuraWake_Smart_Mask/AuraWake_Smart_Mask.ino)
- [網站原始碼](AuraWake_Smart_Mask/site)
- [線上控制網站](https://aurawake-smart-mask.huangsimon476.chatgpt.site)

定時日出可選 10、15、20 分鐘，起床前 5 分鐘恆亮。心情光與舒適光從手機開啟，亮燈後可三擊切換、滑動調亮度（每次 4 個百分點）、長按關燈。日出滑動每次調整 2 個百分點。

桌面展示：先斷開一般版，再用「AuraWake 展示」連接眼罩，從「鬧鐘 → 實體日出展示」選擇亮度（7～15%）。保持頁面開啟，30 秒漸亮後恆亮 5 秒，結束時關燈並試播手機鈴聲。展示不改起床時間，亮度設定與正式日出共用。

## 換電腦繼續開發

在已登入 GitHub 的電腦下載或 clone 本私人儲存庫。Arduino IDE 開啟 `AuraWake_Smart_Mask/AuraWake_Smart_Mask.ino`，板型選擇 ESP32C3 Dev Module，安裝 ESP32 3.x 開發板套件並啟用 USB CDC On Boot。

網站開發與部署說明見 `AuraWake_Smart_Mask/site/README.md`。GitHub 保存的是專案來源；線上網站仍由 Sites 提供。

更換電腦前先 commit 並 push，另一台電腦開始修改前先 pull。不要在兩台電腦同時修改同一批檔案而未同步。

儲存庫排除套件安裝目錄、編譯輸出、暫存檔、測試影片與本機環境設定。

## GitHub 自動編譯與本機燒入

更新 main 分支的 Arduino 程式或標頭後，Actions 的 **Build ESP32-C3 firmware** 會自動編譯；也可以按 Run workflow 手動執行。固定使用 Arduino CLI 1.5.1、ESP32 core 3.3.11、ESP32-C3 並啟用 USB CDC。

成功後下載 **AuraWake-ESP32C3-firmware**，解壓縮到本機。下載包包含來源 commit 與 SHA-256 校驗碼，GitHub 保留 30 天；請自行保存需要長期使用的韌體。同一版韌體可以重複燒入，不必重新編譯。

USB 接上 C3，確認序列埠（例如 COM4），使用 Arduino CLI 的 `upload --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc --port COM4 --input-dir <解壓縮資料夾> <Arduino sketch 資料夾>`。upload 不會重新編譯。上傳會重新啟動板子，之後重新連線、同步時間與儲存喚醒時間。這個流程不會改動 Windows 安全防護。
