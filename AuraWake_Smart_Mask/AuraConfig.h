#pragma once

#include <Arduino.h>

namespace AuraConfig {

// ===== 硬體基本設定 =====
// LED 資料線接 GPIO4；燈帶共有 160 顆；序列埠用 115200 baud。
constexpr uint8_t LED_PIN = 4;
constexpr uint16_t LED_COUNT = 160;
constexpr uint32_t SERIAL_BAUD = 115200;

// ===== I²C 感測與觸控 =====
// APDS-9930 與 BMS00040 共用同一組資料線，只要兩塊板的位址不同就不衝突。
// 兩塊板都接 ESP32-C3 的 3V3，SDA 接 GPIO6，SCL 接 GPIO7。
constexpr uint8_t I2C_SDA_PIN = 6;
constexpr uint8_t I2C_SCL_PIN = 7;
constexpr uint32_t I2C_FREQUENCY_HZ = 100000;
constexpr uint16_t INPUT_POLL_INTERVAL_MS = 25;
// 單次 I²C 最多等待 10 ms；失敗後休息 250 ms，避免感測器故障拖慢藍牙。
constexpr uint16_t I2C_TIMEOUT_MS = 10;
constexpr uint16_t INPUT_FAILURE_RETRY_MS = 250;

// APDS-9930 是紅外線接近／環境光感測器；目前只讀取接近值 0～1023。
constexpr uint8_t APDS9930_I2C_ADDRESS = 0x39;

// BMS00040 滑條回傳 0～7；未觸碰時回傳 0xFF。
constexpr uint8_t TOUCH_SLIDER_I2C_ADDRESS = 0x50;
constexpr uint8_t TOUCH_SLIDER_READ_COMMAND = 0x0D;
constexpr bool TOUCH_SLIDER_REVERSED = false;

// ===== 滑條手勢 =====
// 手指至少跨過兩個感應格才算一次滑動，避免短按時的小抖動被誤判。
// 不論滑多遠，每次放開只固定增減 5 個百分點。
constexpr uint8_t TOUCH_SLIDE_MIN_STEPS = 2;
constexpr uint8_t TOUCH_SWIPE_BRIGHTNESS_STEP_PERCENT = 2;
constexpr uint8_t TOUCH_RELEASE_CONFIRM_SAMPLES = 2;
constexpr uint8_t TOUCH_TAP_MIN_SAMPLES = 2;
constexpr uint16_t TOUCH_TAP_MAX_MS = 450;
constexpr uint16_t TOUCH_MULTI_TAP_GAP_MS = 320;
constexpr uint16_t TOUCH_LONG_PRESS_MS = 1000;  // 按住 1 秒切換開／關。

// ===== 眼罩配戴判定 =====
// APDS-9930 數值越高通常代表物體越靠近。
// 使用不同的戴上／拿掉門檻可以避免臨界值附近反覆切換。
// 這是安全起始值，仍需用 SENSORSTREAM 依實際安裝位置校準。
// 2026-08-11 實機校準：未遮擋約 84～205，靠近皮膚距離時約 1023。
// 使用兩個不同門檻可避免數值在邊界附近跳動，造成待機狀態反覆切換。
constexpr uint16_t PROXIMITY_WORN_THRESHOLD = 700;
constexpr uint16_t PROXIMITY_REMOVED_THRESHOLD = 300;
constexpr uint16_t PROXIMITY_WORN_CONFIRM_MS = 500;
constexpr uint16_t PROXIMITY_REMOVED_CONFIRM_MS = 1200;
// 已啟動的紅外線感測器若 1 秒沒有成功讀值，就立刻視為不可用並關燈。
constexpr uint16_t PROXIMITY_RUNTIME_TIMEOUT_MS = 1000;

// ===== 用電安全限制 =====
// 眼罩會貼近人體，所以先把軟體限流設得保守一點。
// LED 燈帶一定要用獨立 5V 電源，不能從 ESP32-C3 的 5V／3V3 腳供電。
constexpr uint16_t DEFAULT_CURRENT_LIMIT_MA = 1200;
constexpr uint16_t MIN_CURRENT_LIMIT_MA = 300;
// 不論網站、舊設定或除錯指令，都不能超過目前硬體採用的 1200 mA 上限。
constexpr uint16_t MAX_CURRENT_LIMIT_MA = 1200;

// ===== 各模式的亮度上限 =====
// 即使主亮度設得更高，舒適光和心情光也不會超過下面的百分比。
constexpr uint8_t EYE_COMFORT_MAX_PERCENT = 100;
constexpr uint8_t MOOD_MAX_PERCENT = 100;
constexpr uint8_t BEDTIME_OUTPUT_MAX_PERCENT = 50;

// ===== 藍牙 BLE 服務 =====
// 網頁會寫入簡短指令（例如 B:35），再讀取 JSON 格式的眼罩狀態。
// 三組 UUID 分別代表：整個服務、接收指令、提供目前狀態。
constexpr char BLE_DEVICE_NAME[] = "AuraWake-C3";
constexpr char BLE_SERVICE_UUID[] = "7b8f0001-6f7a-4a20-9c4a-a7d231fa0001";
constexpr char BLE_COMMAND_UUID[] = "7b8f0002-6f7a-4a20-9c4a-a7d231fa0001";
constexpr char BLE_STATE_UUID[] = "7b8f0003-6f7a-4a20-9c4a-a7d231fa0001";
// 一次完整設定只佔一筆；保留 16 筆空間可吸收短時間的模式與控制連發。
constexpr uint8_t BLE_COMMAND_QUEUE_DEPTH = 16;

// ===== 時間校準 =====
// 預設使用台灣時區（UTC+8 = 480 分鐘）；手機會透過 BLE 寫入時間與時區。
constexpr int16_t DEFAULT_TIMEZONE_OFFSET_MINUTES = 480;

// ===== 動畫速度 =====
// 約每 33 ms 更新一次畫面；切換模式時用 150 ms 快速淡入。
// 喚醒跑馬燈的亮點尾巴長度是 24 顆 LED。
constexpr uint16_t FRAME_INTERVAL_MS = 33;
constexpr uint16_t MODE_FADE_MS = 150;
constexpr uint8_t WAKE_TAIL_LENGTH = 24;
// 心情光的呼吸效果每 4 秒完成一次明暗循環，最低保留 30% 亮度，
// 避免貼近眼睛時出現快速閃爍或突然全黑。
constexpr uint8_t MOOD_BREATH_DEFAULT_SECONDS = 6;
constexpr uint8_t MOOD_BREATH_MIN_SCALE_PERCENT = 30;
// 160 顆 LED 正常約 4.6 ms 傳完，25 ms 是保守但有限的等待時間。
constexpr uint16_t LED_WRITE_TIMEOUT_MS = 25;

}  // AuraConfig 設定區結束
