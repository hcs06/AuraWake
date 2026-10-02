# AuraWake Sites Web App

這是 AuraWake 智慧喚醒眼罩唯一的正式 Web Bluetooth 控制介面。使用公開 HTTPS 網址直接連線 `AuraWake-C3`，不需要另外啟動 localhost。

- 支援新版 compact BLE 狀態封包與 BLE 狀態通知；若韌體尚未提供通知，會在無操作時每 5 秒低頻讀取一次作為保底。
- 所有控制都使用這塊 ESP32-C3 實機驗證穩定的快速寫入，再由狀態通知確認真正生效；連續拖曳只保留最新值。
- 模式與設定寫入優先於背景讀取；關燈會清除尚未送出的設定並優先處理。
- 紅外線未確認配戴時，網站會顯示待機並停用開燈控制。
- 自然喚醒最高 100%、舒適護眼最高 45%、心情光最高 80%。
- 心情光可選擇恆亮或約 4 秒一次的柔和呼吸效果，設定會同步到 ESP32-C3 並保存。
- 顯示滑動板、LED、配戴、記憶體與 1200 mA 安全映射狀態；安全映射後亮度滑桿全段仍有效。
- 純藍牙控制，不保存 Wi-Fi 名稱或密碼。

## 使用條件

- Android Chrome 支援 Web Bluetooth。
- 網站必須透過 HTTPS 開啟，Sites 正式網址已符合這項條件。
- ESP32-C3 必須開機並廣播 `AuraWake-C3`。
- iPhone Safari 目前不支援 Web Bluetooth。

## 本機開發

```bash
pnpm install
pnpm run dev
pnpm run build
pnpm test
```

Sites 是正式入口；`demo-app` 僅保留作為韌體診斷參考，不再作為日常控制頁。
