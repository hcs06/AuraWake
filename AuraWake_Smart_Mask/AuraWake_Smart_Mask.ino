#include <Arduino.h>
#include <BLEDevice.h>
#include <BLE2902.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <Preferences.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <sys/time.h>

#include "AuraConfig.h"
#include "InputDevices.h"
#include "LedEngine.h"
#include "WakePattern.h"

// ============================================================
// AuraWake 主程式
// 工作分成兩部分：控制 LED，以及接收手機送來的 BLE 藍牙指令。
// ============================================================

// 眼罩的四種燈光模式：
enum class AuraMode : uint8_t { 
  Off = 0,          // 關閉
  Wake = 1,         // 自然喚醒
  EyeComfort = 2,   // 護眼光
  Mood = 3          // 心情光
  };       

// 下方的手勢與待機函式會先呼叫這兩個函式，因此先告訴編譯器它們的格式。
void saveSettings();
void scheduleSettingsSave(uint16_t delayMs = 650);
void setMode(AuraMode mode, bool restartWake = true);
void turnOffFromTouch();  // 長按只關燈；待執行的喚醒排程獨立保留。

// 可以由手機調整、而且關機後仍要保留的設定。
struct AuraSettings {
  AuraMode mode = AuraMode::Off;                 // 目前燈光模式
  uint8_t brightnessPercent = 35;                // 主亮度百分比
  uint16_t eyeKelvin = 3200;                     // 舒適光色溫
  uint8_t moodPalette = 2;                       // 心情光色盤編號 0～3
  uint8_t moodShade = 50;                        // 心情光深淺 0～100
  bool moodBreathing = false;                    // false=恆亮，true=柔和呼吸
  uint8_t breathSeconds = AuraConfig::MOOD_BREATH_DEFAULT_SECONDS;
  uint8_t wakeMinutes = 15;                      // 舊設定欄位保留相容；實際由睡眠計畫決定
  uint8_t wakeLapSeconds = 15;                   // 舊設定欄位保留相容；實際由睡眠計畫決定
  uint16_t currentLimitMa = AuraConfig::DEFAULT_CURRENT_LIMIT_MA;  // 電流上限
  int16_t timezoneOffsetMinutes = AuraConfig::DEFAULT_TIMEZONE_OFFSET_MINUTES;  // 時區
};

// 所有設定改用一個版本化資料包保存，只需要寫入快閃記憶體一次。
constexpr uint32_t SETTINGS_BLOB_MAGIC = 0x41575231UL;  // "AWR1"
constexpr uint8_t SETTINGS_BLOB_VERSION = 2;
struct __attribute__((packed)) StoredSettingsV1 {
  uint32_t magic;
  uint8_t version;
  uint8_t mode;
  uint8_t brightnessPercent;
  uint16_t eyeKelvin;
  uint8_t moodPalette;
  uint8_t moodShade;
  uint8_t wakeMinutes;
  uint8_t wakeLapSeconds;
  uint16_t currentLimitMa;
  int16_t timezoneOffsetMinutes;
};

// V2 在舊設定尾端加入心情光效果；讀取時仍相容 V1，升級不會洗掉原設定。
struct __attribute__((packed)) StoredSettingsV2 {
  uint32_t magic;
  uint8_t version;
  uint8_t mode;
  uint8_t brightnessPercent;
  uint16_t eyeKelvin;
  uint8_t moodPalette;
  uint8_t moodShade;
  uint8_t wakeMinutes;
  uint8_t wakeLapSeconds;
  uint16_t currentLimitMa;
  int16_t timezoneOffsetMinutes;
  uint8_t moodBreathing;
};

// 共用的硬體／服務物件。
AuraLedEngine leds;
AuraApds9930 proximitySensor;
AuraTouchSlider touchSlider;
AuraSettings settings;
Preferences preferences;

// 動畫與開機狀態需要記住的時間點。millis() 是 ESP32 開機後經過的毫秒數。
uint32_t lastFrameMs = 0;
uint32_t modeEnteredMs = 0;
uint32_t wakeStartedMs = 0;
constexpr uint8_t MIN_BRIGHTNESS_PERCENT = 7;  // 主亮度最低7%，完全熄燈使用Off模式。
// 睡眠偏好獨立儲存，舊版網站的 W 指令不會意外改掉新排程。
uint8_t sleepPlan[4] = {15, 1, 0, 0}; // 漸亮分鐘、防誤觸、熄燈分鐘、柔和曲線
// 日出獨立記住最高亮度，不沿用睡前燈的亮度。
constexpr uint8_t MAX_WAKE_PERCENT = 15;
uint8_t wakePercent = 10;
// 桌面展示獨立計時，不修改正式排程、亮度或觸控鎖。
uint8_t demoLevel = 0;
uint32_t demoStart = 0;
bool demoDone = false;
void endDemo(bool completed = false) {
  if (!demoLevel) return;
  demoLevel = 0;
  demoDone = completed;
  leds.clear();
  leds.show(0);
  Serial.println(completed ? "DEMO:DONE" : "DEMO:STOP");
}
uint8_t& activePercent() {
  return settings.mode == AuraMode::Wake ? wakePercent : settings.brightnessPercent;
}
uint32_t sleepStarted = 0;
bool sleepTimerActive = false, touchLocked = false;
uint32_t wakeEvent[3] = {}; // 發生時間、原因、原定起床時間
uint32_t sunriseMs() { return sleepPlan[0] * 60000UL; }
uint32_t sleepRemaining(uint32_t now) {
  if (!sleepTimerActive) return 0;
  const uint32_t total = sleepPlan[2] * 60000UL, elapsed = now - sleepStarted;
  return elapsed >= total ? 0 : total - elapsed;
}
float sleepFade(uint32_t now) {
  return sleepTimerActive ? min(1.0f, sleepRemaining(now) / 60000.0f) : 1.0f;
}
bool validPlan(int m, int lock, int timer, int soft) {
  return (m == 20 || m == 10 || m == 15) && (lock == 0 || lock == 1) &&
    (timer == 0 || timer == 5 || timer == 10 || timer == 15 || timer == 30) &&
    (soft == 0 || soft == 1);
}
uint32_t leadSeconds() { return sunriseMs() / 1000UL + 300UL; }
uint32_t wakeAlarmEpoch = 0;  // 最終起床時間；0 表示未排程。
bool wakeAlarmRunning = false;
uint32_t wakeNext = 0, wakeLast = 0;
bool startupOk = false;
String serialLine;

// 兩個 I²C 輸入裝置的最新讀值。
uint16_t proximityRaw = 0;
uint8_t sliderPosition = 0xFF;  // 0xFF 代表目前沒有觸碰。
uint32_t lastInputPollMs = 0;
uint32_t lastSensorStreamMs = 0;
uint32_t proximityRetryAfterMs = 0;
uint32_t sliderRetryAfterMs = 0;
uint32_t lastProximitySuccessMs = 0;
bool proximityRuntimeReady = false;
bool sensorStreamEnabled = false;

// 開機先保持待機，直到紅外線連續確認眼罩已戴上。
bool standbyActive = true;
bool maskWorn = false;
uint32_t proximityTransitionStartedMs = 0;

// 滑條手勢狀態：同一段觸摸可判斷為滑動或短按。
bool sliderTouchActive = false;
bool sliderLongPressHandled = false;
bool sliderTouchMoved = false;
bool sliderTouchHadAnyMovement = false;
int8_t sliderSwipeDirection = 0;  // -1 往左、1 往右、0 尚未鎖定方向。
uint8_t sliderTouchStartPosition = 0xFF;
uint8_t sliderTouchLastPosition = 0xFF;
uint8_t sliderTouchSampleCount = 0;
uint8_t sliderNoTouchCount = 0;
uint32_t sliderTouchStartedMs = 0;
uint8_t pendingTapCount = 0;
uint32_t lastTapReleasedMs = 0;

// BLE 回呼只把短指令放進佇列，主 loop() 再安全地逐一處理。
struct AuraBleCommand {
  char text[64];
};

QueueHandle_t bleCommandQueue = nullptr;
BLEServer* bleServer = nullptr;
BLECharacteristic* bleStateCharacteristic = nullptr;
volatile bool bleConnected = false;
volatile bool bleDisconnectPending = false;
volatile bool bleReconnectCleanupPending = false;
uint32_t lastBleStateUpdateMs = 0;
bool bleStatePublishPending = false;
// 寫入快閃記憶體會短暫阻塞；控制後延後保存，讓 LED 先立即切換。
bool settingsSavePending = false;
uint32_t settingsSaveDueMs = 0;

// LED 自我測試會依序顯示紅、綠、藍三色。
bool selfTestActive = false;
uint8_t selfTestStage = 0;
uint32_t selfTestStageStartedMs = 0;

const AuraRgb MOOD_PALETTES[4] = {
    {28, 88, 255},    // 藍色
    {34, 190, 94},    // 綠色
    {255, 145, 28},   // 橘黃色
    {190, 210, 222},  // 冷灰白
};

// 深色與淺色各自使用明確的顏色端點，避免「顏色深淺」又把整體亮度乘一次。
// 這樣主亮度只由亮度滑桿控制，色彩在深、標準、淺之間仍保持容易辨認。
const AuraRgb MOOD_DEEP_PALETTES[4] = {
    {12, 45, 255},   // 深藍
    {10, 170, 45},   // 深綠
    {255, 72, 4},    // 深橘
    {125, 150, 175}  // 深冷灰
};

const AuraRgb MOOD_LIGHT_PALETTES[4] = {
    {155, 190, 255},  // 淺藍
    {155, 230, 175},  // 淺綠
    {255, 205, 145},  // 淺橘
    {245, 250, 255}   // 淺冷灰
};

// 把程式內的模式代號換成網頁／BLE 使用的英文短名稱。
const char* modeName(AuraMode mode) {
  switch (mode) {
    case AuraMode::Wake:
      return "wake";
    case AuraMode::EyeComfort:
      return "eye";
    case AuraMode::Mood:
      return "mood";
    case AuraMode::Off:
    default:
      return "off";
  }
}

// 將 0～100% 換算成 LED 使用的 0～255。
uint8_t percentToByte(uint8_t percent) {
  return static_cast<uint8_t>((static_cast<uint16_t>(percent) * 255U) / 100U);
}

// 讓淡入動畫一開始和結尾比較柔和，不會突然變亮或停下。
float easeInOut(float value) {
  value = constrain(value, 0.0f, 1.0f);
  return value < 0.5f ? 4.0f * value * value * value
                      : 1.0f - powf(-2.0f * value + 2.0f, 3.0f) / 2.0f;
}

// 計算自然喚醒已完成多少，回傳 0.0～1.0。
float wakeProgress() {
  if (settings.mode != AuraMode::Wake) return 0.0f;
  const uint32_t elapsed = millis() - wakeStartedMs;
  const uint32_t totalMs = sunriseMs();
  return constrain(elapsed / static_cast<float>(totalMs), 0.0f, 1.0f);
}

// BLE 狀態使用「版本 + 陣列」格式，避免長欄位名稱把每次讀取撐到 500 bytes。
// 網頁會依固定順序還原成有名稱的欄位；資料內容不減少，但傳輸快很多。
String buildBleStateJson() {
  const time_t now = time(nullptr);
  String json;
  json.reserve(220);
  json += F("{\"v\":1,\"d\":[\"");
  json += modeName(settings.mode);
  json += F("\",");
  json += activePercent();
  json += ',';
  json += settings.eyeKelvin;
  json += ',';
  json += settings.moodPalette;
  json += ',';
  json += settings.moodShade;
  json += ',';
  json += sleepPlan[0];
  json += ',';
  json += AuraWakePattern::lapMs(sunriseMs()) / 1000UL;
  json += ',';
  json += String(wakeProgress(), 3);
  json += ',';
  json += settings.currentLimitMa;
  json += ',';
  json += leds.estimatedCurrent();
  json += ',';
  json += leds.appliedScalePercent();
  json += ',';
  json += leds.ready() ? F("true") : F("false");
  json += ',';
  json += leds.lastWriteOk() ? F("true") : F("false");
  json += ',';
  json += selfTestActive ? F("true") : F("false");
  json += ',';
  json += proximityRuntimeReady ? F("true") : F("false");
  json += ',';
  json += proximityRaw;
  json += ',';
  json += maskWorn ? F("true") : F("false");
  json += ',';
  json += standbyActive ? F("true") : F("false");
  json += ',';
  json += touchSlider.ready() ? F("true") : F("false");
  json += ',';
  if (sliderPosition <= 7) {
    json += sliderPosition;
  } else {
    json += -1;
  }
  json += ',';
  json += static_cast<uint32_t>(now);
  json += ',';
  json += now > 1700000000 ? F("true") : F("false");
  json += ',';
  json += settings.timezoneOffsetMinutes;
  json += F(",\"");
  json += now > 1700000000 ? F("phone") : F("unsynced");
  json += F("\",");
  json += ESP.getFreeHeap();
  json += ',';
  json += settings.moodBreathing ? F("true") : F("false");
  json += ',';
  json += wakeAlarmEpoch;
  json += ',';
  json += wakeAlarmRunning ? F("true") : F("false");
  // 保留前 28 欄，讓舊版 App 仍能讀取原本的資料。
  json += ',';
  json += settings.breathSeconds;
  json += ',';
  json += wakeNext;
  json += ',';
  json += wakeLast;
  for (int i = 1; i < 4; ++i) { json += ','; json += sleepPlan[i]; }
  json += ','; json += touchLocked ? 1 : 0;
  json += ','; json += (sleepRemaining(millis()) + 999UL) / 1000UL;
  for (auto value : wakeEvent) { json += ','; json += value; }
  json += ','; json += wakePercent;
  json += ','; json += demoLevel ? int(min(34999UL, (unsigned long)(millis()-demoStart))+1) : (demoDone ? 35001 : 0);
  json += F("]}");
  return json;
}

// 依目前模式取得真正能使用的亮度上限，避免舒適光在 45% 以上滑很多次
// 才開始變暗，或心情光在 80% 以上看起來沒有反應。
uint8_t brightnessLimitForCurrentMode() {
  if (settings.mode == AuraMode::Wake) return MAX_WAKE_PERCENT;
  if (settings.mode == AuraMode::EyeComfort) {
    return AuraConfig::EYE_COMFORT_MAX_PERCENT;
  }
  if (settings.mode == AuraMode::Mood) {
    return AuraConfig::MOOD_MAX_PERCENT;
  }
  return 100;
}

// 整條滑動板只判斷方向，不把手指位置直接換算成亮度。
// 從任何位置往左滑一次固定降低，往右滑一次固定增加；滑多遠都只算一次。
void applySliderSwipeBrightness(int8_t direction) {        
  if (settings.mode == AuraMode::Off) return;
  if (direction == 0) return;                              // 如果根本沒有滑動，就直接離開這個函式，後面都不用做
  selfTestActive = false;                                  // 只要使用者開始用滑條調亮度，就停止硬體自我測試
  const bool increase = direction > 0;
  const uint8_t brightnessLimit = brightnessLimitForCurrentMode();    // 現在這個模式最多允許多亮
  const uint8_t currentBrightness = min(activePercent(),
                                        brightnessLimit);
  // 睡前燈每滑一次調整 4 個百分點，日出仍用原本的 2 個百分點。
  const int16_t step = (settings.mode == AuraMode::Mood || settings.mode == AuraMode::EyeComfort)
      ? 4 : AuraConfig::TOUCH_SWIPE_BRIGHTNESS_STEP_PERCENT;
  const int16_t signedStep = increase ? step : -step;
  // 新亮度 = 現在亮度 + 調整量
  const uint8_t nextBrightness = static_cast<uint8_t>(constrain(     // constrain(數值, 最低值, 最高值)
      static_cast<int16_t>(currentBrightness) + signedStep,
      static_cast<int16_t>(MIN_BRIGHTNESS_PERCENT), static_cast<int16_t>(brightnessLimit)));

  if (activePercent() != nextBrightness) {
    activePercent() = nextBrightness;
    scheduleSettingsSave();
    bleStatePublishPending = true;
  }
  Serial.printf("[SLIDER] swipe %s: %u%% -> %u%%\n",
                increase ? "right" : "left", currentBrightness,
                nextBrightness);
}

// 清空正在辨識的滑動／點擊，進入待機或重新戴上時從乾淨狀態開始。
void resetSliderGesture() {
  sliderTouchActive = false;
  sliderLongPressHandled = false;
  sliderTouchMoved = false;
  sliderTouchHadAnyMovement = false;
  sliderSwipeDirection = 0;
  sliderTouchStartPosition = 0xFF;
  sliderTouchLastPosition = 0xFF;
  sliderTouchSampleCount = 0;
  sliderNoTouchCount = 0;
  pendingTapCount = 0;
}

// 眼罩拿掉後立即停止所有燈光與手勢，並把關燈狀態保存下來。
// 整組寫入，避免斷電時只更新部分時間。
bool saveWakeQueue(uint32_t first, uint32_t second, uint32_t third) {
  uint32_t slots[] = {first, second, third};
  if (preferences.putBytes("wakeQueue", slots, sizeof(slots)) != sizeof(slots)) return false;
  wakeAlarmEpoch = first;
  wakeNext = second;
  wakeLast = third;
  return true;
}

void advanceWakeQueue() {
  if (!saveWakeQueue(wakeNext, wakeLast, 0)) {
    Serial.println(F("[WAKE] Storage error"));
    wakeAlarmEpoch = wakeNext;
    wakeNext = wakeLast;
    wakeLast = 0;
  }
  bleStatePublishPending = true;
}

void recordWake(uint32_t reason) {
  const time_t now = time(nullptr);
  if (now < 1700000000 || !wakeAlarmEpoch) return;
  wakeEvent[0] = now;
  wakeEvent[1] = reason;
  wakeEvent[2] = wakeAlarmEpoch;
  preferences.putBytes("wakeEvent", wakeEvent, sizeof(wakeEvent));
}

void enterStandby(uint32_t nowMs) {
  endDemo();
  sleepTimerActive = false;
  touchLocked = false;
  standbyActive = true;                 // 把待機狀態設成 true
  maskWorn = false;                     // 把眼罩佩戴狀態設成 false
  proximityTransitionStartedMs = 0;
  selfTestActive = false;               // 如果原本正在進行硬體自我測試，就把它停止
  if (wakeAlarmRunning) {
    recordWake(1);
    wakeAlarmRunning = false;
    advanceWakeQueue();
  }
  settings.mode = AuraMode::Off;        // 把目前燈光模式設定成 Off，也就是關閉模式
  modeEnteredMs = nowMs;
  wakeStartedMs = nowMs;
  resetSliderGesture();
  scheduleSettingsSave();
  leds.clear();
  leds.show(0);
  bleStatePublishPending = true;        
  Serial.println(F("[佩戴狀態] 偵測到眼罩已取下：待機模式開啟，所有 LED 關閉"));
}

// 再次戴上只解除待機，不自動恢復燈光，避免眼前突然變亮。
void leaveStandby(uint32_t nowMs) {
  standbyActive = false;                // 待機狀態關閉
  maskWorn = true;                      // 記錄「眼罩現在有戴著」
  proximityTransitionStartedMs = 0;     // 距離感測狀態開始變化的時間清成 0
  settings.mode = AuraMode::Off;        // 即使重新戴上眼罩，模式仍然保持 Off
  modeEnteredMs = nowMs;                // 進入目前模式的時間 = 現在時間
  resetSliderGesture();
  bleStatePublishPending = true;        // 需要把新狀態透過 BLE 告訴手機
  Serial.println(F("[佩戴狀態] 偵測到眼罩已戴上：待機模式關閉，等待使用者下達模式指令"));
}

// 使用兩個門檻與確認時間判斷戴上／拿掉，避免讀值抖動造成反覆切換。
void updateWearState(uint16_t value, uint32_t nowMs) {
  if (standbyActive) {
    // 判斷感測值有沒有高於門檻的 700
    if (value >= AuraConfig::PROXIMITY_WORN_THRESHOLD) {
      if (proximityTransitionStartedMs == 0) {
        proximityTransitionStartedMs = nowMs;
      } else if (nowMs - proximityTransitionStartedMs >=
                 AuraConfig::PROXIMITY_WORN_CONFIRM_MS) {
        leaveStandby(nowMs);
      }
    } else {
      proximityTransitionStartedMs = 0;
    }
    return;
  }

  if (value <= AuraConfig::PROXIMITY_REMOVED_THRESHOLD) {
    // 如果還沒開始計時，就把現在時間記下來
    if (proximityTransitionStartedMs == 0) {
      proximityTransitionStartedMs = nowMs;
    }
    // 計算戴上多久，避免偵測數值是感測器亂跳
    else if (nowMs - proximityTransitionStartedMs >=
               AuraConfig::PROXIMITY_REMOVED_CONFIRM_MS) {
      enterStandby(nowMs);
    }
  } else {
    proximityTransitionStartedMs = 0;
  }
}

// 已開啟心情光時可單擊切換恆亮／呼吸、雙擊換色；三擊只在已亮的睡前模式間切換。
// tapCount 是點擊次數
void applyTapGesture(uint8_t tapCount) {
  // 機狀態就忽視這函式
  if (standbyActive || touchLocked) return;
  if (settings.mode == AuraMode::Wake) return;  // 喚醒時點擊不切模式。
  if (tapCount == 1 && settings.mode == AuraMode::Mood) {
    settings.moodBreathing = !settings.moodBreathing;
    scheduleSettingsSave();
    bleStatePublishPending = true;
    Serial.printf("[SLIDER] single tap: %s\n",
                  settings.moodBreathing ? "breathing" : "steady");
  }
  else if (tapCount == 2 && settings.mode == AuraMode::Mood) {
    // 心情色盤切到下一個，總共只有 4 個色盤
    settings.moodPalette = (settings.moodPalette + 1) % 4;
    scheduleSettingsSave();
    bleStatePublishPending = true;
    Serial.printf("[SLIDER] double tap: mood palette=%u\n", settings.moodPalette);
  }
  else if (tapCount == 3 &&
           (settings.mode == AuraMode::Mood || settings.mode == AuraMode::EyeComfort)) {
    setMode(settings.mode == AuraMode::Mood ? AuraMode::EyeComfort : AuraMode::Mood);
  }
}

// 把一次觸摸分辨成滑動或短按；等待連擊結束後才執行對應功能。
void processSliderPosition(uint8_t nextPosition, uint32_t nowMs) {
  const uint8_t previousPosition = sliderPosition;
  sliderPosition = nextPosition;
  if (previousPosition != nextPosition) bleStatePublishPending = true;

  if (standbyActive) {
    resetSliderGesture();
    return;
  }

  if (nextPosition <= 7) {
    // 一次短暫的 0xFF 可能只是跨過感應格間隙；回到有效位置就繼續原手勢。
    sliderNoTouchCount = 0;
    if (!sliderTouchActive) {
      sliderTouchActive = true;
      sliderLongPressHandled = false;
      sliderTouchMoved = false;
      sliderTouchHadAnyMovement = false;
      sliderSwipeDirection = 0;
      sliderTouchStartPosition = nextPosition;
      sliderTouchLastPosition = nextPosition;
      sliderTouchSampleCount = 1;
      sliderTouchStartedMs = nowMs;
      return;
    }

    // 同一次按住只切換一次，放開以前不再計算點擊或滑動。
    if (sliderLongPressHandled) return;

    if (sliderTouchSampleCount < 255) ++sliderTouchSampleCount;
    if (nextPosition != sliderTouchLastPosition) {
      sliderTouchHadAnyMovement = true;
    }

    int8_t movement = static_cast<int8_t>(nextPosition) -
                      static_cast<int8_t>(sliderTouchStartPosition);
    if (AuraConfig::TOUCH_SLIDER_REVERSED) movement = -movement;
    if (!sliderTouchMoved &&
        abs(static_cast<int>(movement)) >= AuraConfig::TOUCH_SLIDE_MIN_STEPS) {
      sliderTouchMoved = true;
      sliderSwipeDirection = movement > 0 ? 1 : -1;
      pendingTapCount = 0;
    }

    sliderTouchLastPosition = nextPosition;
    // 容許手指在一格內微抖，已跨過滑動門檻則不算長按。
    if (!sliderTouchMoved &&
        nowMs - sliderTouchStartedMs >= (touchLocked ? 3000UL : AuraConfig::TOUCH_LONG_PRESS_MS)) {
      sliderLongPressHandled = true;
      pendingTapCount = 0;
      if (demoLevel) { endDemo(); return; }
      if (touchLocked) {
        touchLocked = false; // 解鎖不點燈，必須放開後再操作。
        bleStatePublishPending = true;
        return;
      }
      turnOffFromTouch();
    }
    return;
  }

  if (sliderTouchActive && sliderNoTouchCount < 255) ++sliderNoTouchCount;

  // 連續兩次讀到 0xFF 才確認放開，避免一次滑動被感應格間隙拆成兩次。
  if (sliderTouchActive &&
      sliderNoTouchCount >= AuraConfig::TOUCH_RELEASE_CONFIRM_SAMPLES) {
    const uint32_t touchDurationMs = nowMs - sliderTouchStartedMs;
    if (sliderLongPressHandled) {
      pendingTapCount = 0;  // 長按放開不再觸發其他手勢。
    } else if (sliderTouchMoved) {
      if (!touchLocked) applySliderSwipeBrightness(sliderSwipeDirection);
      pendingTapCount = 0;
    } else if (!sliderTouchHadAnyMovement &&
               sliderTouchSampleCount >= AuraConfig::TOUCH_TAP_MIN_SAMPLES &&
               touchDurationMs <= AuraConfig::TOUCH_TAP_MAX_MS) {
      if (pendingTapCount > 0 &&
          nowMs - lastTapReleasedMs > AuraConfig::TOUCH_MULTI_TAP_GAP_MS) {
        pendingTapCount = 0;
      }
      if (pendingTapCount < 3) ++pendingTapCount;
      lastTapReleasedMs = nowMs;
      Serial.printf("[SLIDER] short tap %u\n", pendingTapCount);
    } else if (sliderTouchHadAnyMovement) {
      // 只晃動一格、未達滑動門檻的動作不算滑動也不算點擊。
      pendingTapCount = 0;
      Serial.println(F("[SLIDER] ambiguous movement ignored"));
    }

    sliderTouchActive = false;
    sliderLongPressHandled = false;
    sliderTouchMoved = false;
    sliderTouchHadAnyMovement = false;
    sliderSwipeDirection = 0;
    sliderTouchStartPosition = 0xFF;
    sliderTouchLastPosition = 0xFF;
    sliderTouchSampleCount = 0;
    sliderNoTouchCount = 0;
  }

  // 等候時間結束後才執行，這樣第二下之後仍有機會辨識第三下。
  if (!sliderTouchActive && pendingTapCount > 0 &&
      nowMs - lastTapReleasedMs > AuraConfig::TOUCH_MULTI_TAP_GAP_MS) {
    const uint8_t completedTapCount = pendingTapCount;
    pendingTapCount = 0;
    applyTapGesture(completedTapCount);
  }
}

// 印出目前兩個輸入裝置的狀態，方便第一次接線與紅外線門檻校準。
void printInputStatus() {
  Serial.printf(
      "[SENSORS] APDS9930=%s proximity=%u worn=%s standby=%s | BMS00040=%s slider=%d\n",
                proximityRuntimeReady ? "OK" :
                    (proximitySensor.ready() ? "WAIT" : "FAIL"), proximityRaw,
                maskWorn ? "YES" : "NO", standbyActive ? "ON" : "OFF",
                touchSlider.ready() ? "OK" : "FAIL",
                sliderPosition <= 7 ? static_cast<int>(sliderPosition) : -1);
}

// 每 25ms 讀一次接近值與滑條位置；不使用 INT 腳也可以正常運作。
void serviceInputDevices(uint32_t nowMs) {
  if (nowMs - lastInputPollMs < AuraConfig::INPUT_POLL_INTERVAL_MS) return;
  lastInputPollMs = nowMs;

  if (proximitySensor.ready() &&
      (proximityRetryAfterMs == 0 ||
       static_cast<int32_t>(nowMs - proximityRetryAfterMs) >= 0)) {
    uint16_t nextProximity = 0;
    if (proximitySensor.readProximity(nextProximity)) {
      proximityRetryAfterMs = 0;
      const bool recovered = !proximityRuntimeReady;
      proximityRuntimeReady = true;
      lastProximitySuccessMs = nowMs;
      if (recovered) {
        // 恢復後重新開始配戴確認，不能沿用失聯前累積的時間。
        proximityTransitionStartedMs = 0;
        bleStatePublishPending = true;
      }
      proximityRaw = nextProximity;
      updateWearState(proximityRaw, nowMs);
    } else {
      // I²C 暫時失敗時先休息一下，不要每圈重試而拖慢藍牙。
      proximityRetryAfterMs = nowMs + AuraConfig::INPUT_FAILURE_RETRY_MS;
    }
  }

  if (proximitySensor.ready() && proximityRuntimeReady &&
      nowMs - lastProximitySuccessMs >=
          AuraConfig::PROXIMITY_RUNTIME_TIMEOUT_MS) {
    // 感測值過期時只執行一次；恢復後仍要重新連續確認配戴 500 ms。
    proximityRuntimeReady = false;
    proximityTransitionStartedMs = 0;
    bleStatePublishPending = true;
    enterStandby(nowMs);
    Serial.println(F("[WEAR] Proximity sensor timeout: standby ON"));
  }

  if (touchSlider.ready() &&
      (sliderRetryAfterMs == 0 ||
       static_cast<int32_t>(nowMs - sliderRetryAfterMs) >= 0)) {
    uint8_t nextPosition = 0xFF;
    if (touchSlider.readPosition(nextPosition)) {
      sliderRetryAfterMs = 0;
      processSliderPosition(nextPosition, nowMs);
    } else {
      sliderRetryAfterMs = nowMs + AuraConfig::INPUT_FAILURE_RETRY_MS;
    }
  }

  if (sensorStreamEnabled && nowMs - lastSensorStreamMs >= 500) {
    lastSensorStreamMs = nowMs;
    printInputStatus();
  }
}

// 把全部設定一次寫進 NVS，避免連續九次寫入造成 LED 暫停。
void saveSettings() {
  if (preferences.getUChar("wakePct", 10) != wakePercent)
    preferences.putUChar("wakePct", wakePercent);
  StoredSettingsV2 stored{};
  stored.magic = SETTINGS_BLOB_MAGIC;
  stored.version = SETTINGS_BLOB_VERSION;
  stored.mode = static_cast<uint8_t>(settings.mode);
  stored.brightnessPercent = settings.brightnessPercent;
  stored.eyeKelvin = settings.eyeKelvin;
  stored.moodPalette = settings.moodPalette;
  stored.moodShade = settings.moodShade;
  stored.wakeMinutes = settings.wakeMinutes;
  stored.wakeLapSeconds = settings.wakeLapSeconds;
  stored.currentLimitMa = settings.currentLimitMa;
  stored.timezoneOffsetMinutes = settings.timezoneOffsetMinutes;
  stored.moodBreathing = settings.moodBreathing ? 1 : 0;
  if (preferences.getUChar("breathSec", 0) != settings.breathSeconds)
    preferences.putUChar("breathSec", settings.breathSeconds);

  if (preferences.putBytes("cfg1", &stored, sizeof(stored)) != sizeof(stored)) {
    Serial.println(F("[SETTINGS] NVS save failed"));
  }
}

// 多次快速操作只在最後一次操作後保存一次，避免每次切換都等待 NVS。
void scheduleSettingsSave(uint16_t delayMs) {
  settingsSavePending = true;
  settingsSaveDueMs = millis() + delayMs;
}

void serviceSettingsSave(uint32_t nowMs) {
  if (!settingsSavePending ||
      static_cast<int32_t>(nowMs - settingsSaveDueMs) < 0) {
    return;
  }
  settingsSavePending = false;
  saveSettings();
}

// 開機時從 NVS 讀回設定，並用 constrain() 防止壞資料超出安全範圍。
void loadSettings() {
  const uint8_t savedWake = preferences.getUChar("wakePct", 10);
  wakePercent = constrain(savedWake, MIN_BRIGHTNESS_PERCENT, MAX_WAKE_PERCENT);
  uint8_t plan[4];
  if (preferences.getBytesLength("sleepPlan") == sizeof(plan) &&
      preferences.getBytes("sleepPlan", plan, sizeof(plan)) == sizeof(plan)) {
    // 舊自訂時長回到預設值，保留鎖定、熄燈計時和柔和設定。
    if (plan[0] != 20 && plan[0] != 10 && plan[0] != 15) plan[0] = 15;
    if (validPlan(plan[0], plan[1], plan[2], plan[3])) memcpy(sleepPlan, plan, sizeof(plan));
  }
  if (preferences.getBytesLength("wakeEvent") == sizeof(wakeEvent))
    preferences.getBytes("wakeEvent", wakeEvent, sizeof(wakeEvent));
  const uint8_t seconds = preferences.getUChar("breathSec", 6);
  if (seconds == 6 || seconds == 10 || seconds == 15) settings.breathSeconds = seconds;
  uint32_t slots[3];
  if (preferences.getBytesLength("wakeQueue") == sizeof(slots) &&
      preferences.getBytes("wakeQueue", slots, sizeof(slots)) == sizeof(slots)) {
    wakeAlarmEpoch = slots[0];
    wakeNext = slots[1];
    wakeLast = slots[2];
  } else {
    wakeAlarmEpoch = preferences.getULong("wakeAt", 0);
  }
  StoredSettingsV2 stored{};
  const bool blobValid =
      preferences.getBytesLength("cfg1") == sizeof(stored) &&
      preferences.getBytes("cfg1", &stored, sizeof(stored)) == sizeof(stored) &&
      stored.magic == SETTINGS_BLOB_MAGIC &&
      stored.version == SETTINGS_BLOB_VERSION;

  if (blobValid) {
    settings.mode = stored.mode <= 3
                        ? static_cast<AuraMode>(stored.mode)
                        : AuraMode::Off;
    settings.brightnessPercent = constrain(stored.brightnessPercent, MIN_BRIGHTNESS_PERCENT, 100);
    settings.eyeKelvin = constrain(stored.eyeKelvin, 2700, 5000);
    settings.moodPalette = constrain(stored.moodPalette, 0, 3);
    settings.moodShade = constrain(stored.moodShade, 0, 100);
    settings.moodBreathing = stored.moodBreathing != 0;
    settings.wakeMinutes = constrain(stored.wakeMinutes, 1, 60);
    settings.wakeLapSeconds = constrain(stored.wakeLapSeconds, 3, 20);
    settings.currentLimitMa = constrain(stored.currentLimitMa,
                                        AuraConfig::MIN_CURRENT_LIMIT_MA,
                                        AuraConfig::MAX_CURRENT_LIMIT_MA);
    settings.timezoneOffsetMinutes = constrain(
        stored.timezoneOffsetMinutes, -720, 840);

    const bool blobNeedsRewrite =
        stored.mode != static_cast<uint8_t>(settings.mode) ||
        stored.brightnessPercent != settings.brightnessPercent ||
        stored.eyeKelvin != settings.eyeKelvin ||
        stored.moodPalette != settings.moodPalette ||
        stored.moodShade != settings.moodShade ||
        stored.moodBreathing != (settings.moodBreathing ? 1 : 0) ||
        stored.wakeMinutes != settings.wakeMinutes ||
        stored.wakeLapSeconds != settings.wakeLapSeconds ||
        stored.currentLimitMa != settings.currentLimitMa ||
        stored.timezoneOffsetMinutes != settings.timezoneOffsetMinutes;
    if (blobNeedsRewrite) {
      // 例如舊資料是 2500 mA，夾回 1200 mA 後立刻把安全值寫回去。
      saveSettings();
    }
  } else {
    // V1 資料包沒有呼吸設定；先保留其他欄位，再以恆亮為預設升級成 V2。
    StoredSettingsV1 legacyBlob{};
    const bool legacyBlobValid =
        preferences.getBytesLength("cfg1") == sizeof(legacyBlob) &&
        preferences.getBytes("cfg1", &legacyBlob, sizeof(legacyBlob)) ==
            sizeof(legacyBlob) &&
        legacyBlob.magic == SETTINGS_BLOB_MAGIC && legacyBlob.version == 1;
    if (legacyBlobValid) {
      settings.mode = legacyBlob.mode <= 3
                          ? static_cast<AuraMode>(legacyBlob.mode)
                          : AuraMode::Off;
      settings.brightnessPercent = constrain(legacyBlob.brightnessPercent, MIN_BRIGHTNESS_PERCENT, 100);
      settings.eyeKelvin = constrain(legacyBlob.eyeKelvin, 2700, 5000);
      settings.moodPalette = constrain(legacyBlob.moodPalette, 0, 3);
      settings.moodShade = constrain(legacyBlob.moodShade, 0, 100);
      settings.moodBreathing = false;
      settings.wakeMinutes = constrain(legacyBlob.wakeMinutes, 1, 60);
      settings.wakeLapSeconds = constrain(legacyBlob.wakeLapSeconds, 3, 20);
      settings.currentLimitMa = constrain(
          legacyBlob.currentLimitMa, AuraConfig::MIN_CURRENT_LIMIT_MA,
          AuraConfig::MAX_CURRENT_LIMIT_MA);
      settings.timezoneOffsetMinutes = constrain(
          legacyBlob.timezoneOffsetMinutes, -720, 840);
      saveSettings();
    } else {
      // 更舊的分開保存格式仍然可以讀取，然後一次轉成 V2 資料包。
      const uint8_t storedMode = preferences.getUChar("mode", 0);
      settings.mode = storedMode <= 3
                          ? static_cast<AuraMode>(storedMode)
                          : AuraMode::Off;
      settings.brightnessPercent = constrain(
          preferences.getUChar("bright", 35), MIN_BRIGHTNESS_PERCENT, 100);
      settings.eyeKelvin = constrain(
          preferences.getUShort("eyeK", 3200), 2700, 5000);
      settings.moodPalette = constrain(
          preferences.getUChar("palette", 2), 0, 3);
      settings.moodShade = constrain(
          preferences.getUChar("shade", 50), 0, 100);
      settings.moodBreathing = false;
      settings.wakeMinutes = constrain(
          preferences.getUChar("wakeMin", 20), 1, 60);
      settings.wakeLapSeconds = constrain(
          preferences.getUChar("lapSec", 8), 3, 20);
      settings.currentLimitMa = constrain(
          preferences.getUShort("limit", AuraConfig::DEFAULT_CURRENT_LIMIT_MA),
          AuraConfig::MIN_CURRENT_LIMIT_MA, AuraConfig::MAX_CURRENT_LIMIT_MA);
      settings.timezoneOffsetMinutes = constrain(
          preferences.getShort("tz", AuraConfig::DEFAULT_TIMEZONE_OFFSET_MINUTES),
          -720, 840);
      saveSettings();
    }
  }

  // 舊版曾把網路名稱與密碼存在 NVS；純藍牙版開機時會主動刪除它們。
  preferences.remove("ssid");
  preferences.remove("pass");
}

// 切換模式並記下切換時間；先切換 LED，設定稍後才寫入快閃記憶體。
void setMode(AuraMode mode, bool restartWake) {
  endDemo();
  // 使用者切換一般模式時，立刻結束可能仍在執行的自我測試。
  selfTestActive = false;
  if (mode != AuraMode::Wake && wakeAlarmRunning) {
    recordWake(2);
    wakeAlarmRunning = false;
    advanceWakeQueue();
  }
  if (mode == AuraMode::Off && settings.mode != AuraMode::Off)
    touchLocked = sleepPlan[1] && !standbyActive;
  if (mode != AuraMode::Off) touchLocked = false;
  bool bedtime = mode == AuraMode::Mood || mode == AuraMode::EyeComfort;
  if (!bedtime) sleepTimerActive = false;
  else if (!sleepTimerActive && sleepPlan[2]) {
    sleepTimerActive = true;
    sleepStarted = millis();
  }
  settings.mode = mode;
  modeEnteredMs = millis();
  if (mode == AuraMode::Wake && restartWake) {
    wakeStartedMs = millis();
  }
  bleStatePublishPending = true;
  scheduleSettingsSave();
  Serial.printf("[MODE] %s\n", modeName(mode));
}

void turnOffFromTouch() {
  // 尚未開始的排程不受一般關燈影響；正在喚醒時，setMode(Off)停止這次喚醒。
  if (settings.mode != AuraMode::Off) setMode(AuraMode::Off);
}

// 依「顏色深淺」調整心情光：0 是深色、50 是標準色、100 是淺色。
AuraRgb moodColor() {
  const AuraRgb base = MOOD_PALETTES[settings.moodPalette];
  if (settings.moodShade < 50) {
    return AuraLedEngine::blend(MOOD_DEEP_PALETTES[settings.moodPalette], base,
                                settings.moodShade / 50.0f);
  }
  return AuraLedEngine::blend(base, MOOD_LIGHT_PALETTES[settings.moodPalette],
                              (settings.moodShade - 50) / 50.0f);
}

// 光球逐顆前進，留下較暗且不熄滅的尾光；每圈 15 秒，圈與圈不額外停頓。
void renderWake(uint32_t nowMs) {
  const uint32_t elapsed = nowMs - wakeStartedMs;
  for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i) {
    leds.setPixel(i, AuraWakePattern::pixel(elapsed, i, sunriseMs(), sleepPlan[3]));
  }
  // 日出已有自己的漸亮曲線，不再重複 Gamma 壓暗，避免初段被取整成全黑。
  // 主亮度及 LedEngine 的安全電流限制仍然有效。
  leds.show(percentToByte(wakePercent), false);
}

// 繪製舒適光：使用暖色溫、限制最高亮度，切換時慢慢淡入。
// App、觸控和 BLE 共用 7～100 刻度；只在最後出光時映射，保留小數。
float bedtimeLevel(uint8_t value) {
  const float t = (constrain(value, MIN_BRIGHTNESS_PERCENT, 100) - MIN_BRIGHTNESS_PERCENT)
                  / float(100 - MIN_BRIGHTNESS_PERCENT);
  return 2.55f * (MIN_BRIGHTNESS_PERCENT +
      t * (AuraConfig::BEDTIME_OUTPUT_MAX_PERCENT - MIN_BRIGHTNESS_PERCENT));
}

void renderEyeComfort(uint32_t nowMs) {
  // RGB LED 無法做出經過認證的高演色白光；這裡只模擬暖色、限制亮度並慢慢淡入。
  // 它是舒適用情境光，不可當作醫療或專業護眼燈具。
  leds.fill(AuraLedEngine::kelvinToRgb(settings.eyeKelvin));
  const uint8_t cappedPercent = min(settings.brightnessPercent,
                                    AuraConfig::EYE_COMFORT_MAX_PERCENT);
  const float fade = constrain((nowMs - modeEnteredMs) /
                                   static_cast<float>(AuraConfig::MODE_FADE_MS),
                               0.0f, 1.0f);
  leds.show(bedtimeLevel(cappedPercent) * fade * sleepFade(nowMs));
}

// 繪製心情光：選擇色盤、套用深淺，同樣限制最大亮度並淡入。
float breathProgress(float phase) {
  return 0.5f + 0.5f * cosf(phase * TWO_PI);
}

void renderMood(uint32_t nowMs) {
  leds.fill(moodColor());
  const uint8_t cappedPercent = min(settings.brightnessPercent,
                                    AuraConfig::MOOD_MAX_PERCENT);
  const float fade = constrain((nowMs - modeEnteredMs) /
                                   static_cast<float>(AuraConfig::MODE_FADE_MS),
                               0.0f, 1.0f);
  float breath = -1.f;
  if (settings.moodBreathing) {
    // 按實際經過時間累加，換週期時接續原本的亮度，不跳回起點。
    static uint32_t previousMs = 0;
    static float phase = 0.0f;
    const uint32_t elapsed = nowMs - previousMs;
    previousMs = nowMs;
    if (elapsed > 500) phase = 0.0f;
    else phase += elapsed / (settings.breathSeconds * 1000.0f);
    if (phase >= 1.0f) phase -= 1.0f;
    breath = breathProgress(phase);
  }
  leds.show(bedtimeLevel(cappedPercent) * fade * sleepFade(nowMs), true, breath, settings.moodPalette == 3);
}

// 關燈時要清空每顆顏色，再送出一次全黑資料。
void renderOff() {
  leds.clear();
  leds.show(0);
}

// 啟動低亮度自我測試，只測前 8 顆 LED，方便確認接線和 RGB 順序。
void startSelfTest() {
  endDemo();
  if (standbyActive) {
    Serial.println(F("[SELFTEST] Ignored while mask is in standby"));
    return;
  }
  selfTestActive = true;
  selfTestStage = 0;
  selfTestStageStartedMs = millis();
  Serial.println(F("[SELFTEST] Starting dim RGB test on first 8 LEDs"));
}

// 每 700 ms 換一種顏色；時間夠長才方便確認接線與顏色是否正確。
void serviceSelfTest(uint32_t nowMs) {
  if (!selfTestActive) return;
  if (nowMs - selfTestStageStartedMs >= 700) {
    ++selfTestStage;
    selfTestStageStartedMs = nowMs;
  }
  if (selfTestStage >= 3) {
    leds.clear();
    leds.show(0);
    selfTestActive = false;
    modeEnteredMs = nowMs;
    Serial.printf("[SELFTEST] %s\n", leds.lastWriteOk() ? "PASS" : "FAIL");
    return;
  }

  const AuraRgb colors[3] = {{255, 0, 0}, {0, 255, 0}, {0, 0, 255}};
  leds.clear();
  for (uint8_t i = 0; i < 8; ++i) leds.setPixel(i, colors[selfTestStage]);
  // 80 經 Gamma 校正後仍是低亮度，但比原本 18 更容易在室內看見。
  // 自我測試只點亮前 8 顆，耗電仍很低；測試時眼罩必須放在桌面上。
  leds.show(80);
}

// 解讀手機送來的 BLE 短指令。
// M=模式、C=一次套用全部設定；B/E/P/S/A/W/L 保留給序列除錯，T=校時。
// R 重新開始喚醒，X 執行自我測試，Q 只要求更新狀態。
bool applyBleControlCommand(String command) {
  command.trim();
  bool saveAfterChange = false;

  // 待機可修改呼吸週期，但不能點亮眼罩。
  if (standbyActive && command != "Q" && command != "M:off" &&
      !command.startsWith("D:") &&
      !command.startsWith("T:") && !command.startsWith("H:") &&
      !command.startsWith("J:") && !command.startsWith("U:") && !command.startsWith("R:")) {
    Serial.printf("[BLE] Ignored during standby: %s\n", command.c_str());
    return false;
  }

  // 一般設定操作也要立刻離開自我測試，避免 LED 最多再等 2.1 秒。
  if (command.startsWith("C:") || command.startsWith("B:") ||
      command.startsWith("E:") || command.startsWith("P:") ||
      command.startsWith("S:") || command.startsWith("A:") ||
      command.startsWith("W:") ||
      command.startsWith("L:")) {
    selfTestActive = false;
  }

  // J: 三組各六位十六進位，從 2020 UTC 起算的分鐘數，尾端補零。
  if (command == "V:0") {
    endDemo();
    demoDone = false;
  } else if (command == "V:1") {
    if (demoLevel || standbyActive || !maskWorn || !proximityRuntimeReady ||
        !leds.ready() || wakeAlarmRunning || settings.mode != AuraMode::Off || selfTestActive) return false;
    demoDone = false;
    demoStart = millis();
    demoLevel = wakePercent;
  } else if (command.startsWith("D:")) {
    // 定時頁可以在未配戴時設定；不開燈、不改排程。
    int value;
    char extra;
    if (sscanf(command.c_str(), "D:%2d%c", &value, &extra) != 1 ||
        value < MIN_BRIGHTNESS_PERCENT || value > MAX_WAKE_PERCENT) return false;
    wakePercent = value;
    if (demoLevel) demoLevel = value;
    saveAfterChange = true;
  } else if (command.startsWith("U:")) {
    int m, lock, timer, soft;
    char extra;
    if (wakeAlarmRunning || settings.mode == AuraMode::Wake ||
        sscanf(command.c_str(), "U:%2d,%1d,%2d,%1d%c", &m, &lock, &timer, &soft, &extra) != 4 ||
        !validPlan(m, lock, timer, soft)) return false;
    uint8_t plan[] = {uint8_t(m),uint8_t(lock),uint8_t(timer),uint8_t(soft)};
    if (preferences.putBytes("sleepPlan", plan, sizeof(plan)) != sizeof(plan)) return false;
    if (timer != sleepPlan[2]) {
      sleepTimerActive = timer && (settings.mode == AuraMode::Mood || settings.mode == AuraMode::EyeComfort);
      sleepStarted = millis();
    }
    memcpy(sleepPlan, plan, sizeof(plan));
    if (!lock) touchLocked = false;
    bleStatePublishPending = true;
  } else if (command.startsWith("J:")) {
    const time_t now = time(nullptr);
    if (wakeAlarmRunning || command.length() != 20 || now < 1700000000) return false;
    uint32_t slots[3] = {};
    for (int i = 0; i < 3; ++i) {
      String field = command.substring(2 + i * 6, 8 + i * 6);
      for (int j = 0; j < 6; ++j) if (!isxdigit(field[j])) return false;
      uint32_t minutes = strtoul(field.c_str(), nullptr, 16);
      if (!minutes) continue;
      slots[i] = 1577836800UL + minutes * 60UL;
      if (slots[i] <= now || (i && (!slots[i-1] || slots[i] <= slots[i-1]))) return false;
    }
    if (!slots[0] || !saveWakeQueue(slots[0], slots[1], slots[2])) return false;
    bleStatePublishPending = true;
  } else if (command.startsWith("H:")) {
    if (command.length() <= 2 || command.length() > 12) return false;
    for (int i = 2; i < command.length(); ++i) if (!isdigit(command[i])) return false;
    const uint32_t target = strtoul(command.substring(2).c_str(), nullptr, 10);
    const time_t now = time(nullptr);
    if (target != 0 && (now < 1700000000 || target <= static_cast<uint32_t>(now))) return false;
    const bool wasWake = settings.mode == AuraMode::Wake;
    if (!saveWakeQueue(target, 0, 0)) return false;
    wakeAlarmRunning = false;
    // 儲存／取消待執行排程不打斷舒適光或心情光；僅停止已在進行的喚醒。
    if (wasWake) setMode(AuraMode::Off);
    bleStatePublishPending = true;
  } else if (command == "M:wake") {
    setMode(AuraMode::Wake, true);
  } else if (command == "M:eye") {
    setMode(AuraMode::EyeComfort);
  } else if (command == "M:mood") {
    setMode(AuraMode::Mood);
  } else if (command == "M:off") {
    setMode(AuraMode::Off);
  } else if (command.startsWith("C:")) {
    unsigned int fieldMask = 0;
    int brightness = 0;
    int eyeKelvin = 0;
    int moodPalette = 0;
    int moodShade = 0;
    int wakeMinutes = 0;
    int wakeLapSeconds = 0;
    int currentLimitMa = 0;
    int moodBreathing = 0;
    const int parsedFields = sscanf(
        command.c_str(), "C:%u,%d,%d,%d,%d,%d,%d,%d,%d", &fieldMask,
        &brightness, &eyeKelvin, &moodPalette, &moodShade, &wakeMinutes,
        &wakeLapSeconds, &currentLimitMa, &moodBreathing);
    if (parsedFields < 8 || fieldMask == 0 || (fieldMask & ~0xFFU) != 0 ||
        ((fieldMask & 0x80U) != 0 && parsedFields < 9)) {
      return false;
    }
    if (fieldMask & 0x01U) {
      settings.brightnessPercent = constrain(brightness, MIN_BRIGHTNESS_PERCENT, 100);
    }
    if (fieldMask & 0x02U) {
      settings.eyeKelvin = constrain(eyeKelvin, 2700, 5000);
    }
    if (fieldMask & 0x04U) {
      settings.moodPalette = constrain(moodPalette, 0, 3);
    }
    if (fieldMask & 0x08U) {
      settings.moodShade = constrain(moodShade, 0, 100);
    }
    if (fieldMask & 0x10U) {
      settings.wakeMinutes = constrain(wakeMinutes, 1, 60);
    }
    if (fieldMask & 0x20U) {
      settings.wakeLapSeconds = constrain(wakeLapSeconds, 3, 20);
    }
    if (fieldMask & 0x40U) {
      settings.currentLimitMa = constrain(currentLimitMa,
                                          AuraConfig::MIN_CURRENT_LIMIT_MA,
                                          AuraConfig::MAX_CURRENT_LIMIT_MA);
      leds.setCurrentLimit(settings.currentLimitMa);
    }
    if (fieldMask & 0x80U) {
      settings.moodBreathing = moodBreathing != 0;
    }
    saveAfterChange = true;
  } else if (command.startsWith("B:")) {
    const int limit = settings.mode == AuraMode::Wake ? MAX_WAKE_PERCENT : 100;
    activePercent() = constrain(command.substring(2).toInt(), MIN_BRIGHTNESS_PERCENT, limit);
    saveAfterChange = true;
  } else if (command.startsWith("E:")) {
    settings.eyeKelvin = constrain(command.substring(2).toInt(), 2700, 5000);
    saveAfterChange = true;
  } else if (command.startsWith("P:")) {
    settings.moodPalette = constrain(command.substring(2).toInt(), 0, 3);
    saveAfterChange = true;
  } else if (command.startsWith("S:")) {
    settings.moodShade = constrain(command.substring(2).toInt(), 0, 100);
    saveAfterChange = true;
  } else if (command == "R:6" || command == "R:10" || command == "R:15") {
    settings.breathSeconds = command.substring(2).toInt();
    saveAfterChange = true;
    bleStatePublishPending = true;
  } else if (command == "A:steady") {
    settings.moodBreathing = false;
    saveAfterChange = true;
  } else if (command == "A:breath") {
    settings.moodBreathing = true;
    saveAfterChange = true;
  } else if (command.startsWith("W:")) {
    const int comma = command.indexOf(',', 2);
    if (comma < 3) return false;
    settings.wakeMinutes = constrain(command.substring(2, comma).toInt(), 1, 60);
    settings.wakeLapSeconds = constrain(command.substring(comma + 1).toInt(), 3, 20);
    saveAfterChange = true;
  } else if (command.startsWith("L:")) {
    settings.currentLimitMa = constrain(command.substring(2).toInt(),
                                        AuraConfig::MIN_CURRENT_LIMIT_MA,
                                        AuraConfig::MAX_CURRENT_LIMIT_MA);
    leds.setCurrentLimit(settings.currentLimitMa);
    saveAfterChange = true;
  } else if (command.startsWith("T:")) {
    const int comma = command.indexOf(',', 2);
    if (comma < 3) return false;
    const uint32_t epoch = strtoul(command.substring(2, comma).c_str(), nullptr, 10);
    if (epoch < 1700000000UL) return false;
    settings.timezoneOffsetMinutes = constrain(command.substring(comma + 1).toInt(),
                                               -720, 840);
    timeval tv{};
    tv.tv_sec = static_cast<time_t>(epoch);
    settimeofday(&tv, nullptr);
    saveAfterChange = true;
    Serial.printf("[TIME] Synced over BLE, epoch=%lu, tz=%d\n",
                  static_cast<unsigned long>(epoch), settings.timezoneOffsetMinutes);
  } else if (command == "R") {
    setMode(AuraMode::Wake, true);
  } else if (command == "X") {
    startSelfTest();
  } else if (command != "Q") {
    return false;
  }

  if (saveAfterChange) scheduleSettingsSave();
  Serial.printf("[BLE] Command accepted: %s\n", command.c_str());
  return true;
}

// BLE 連線／斷線事件。斷線時先設旗標，真正關燈交給主 loop() 處理。
class AuraBleServerCallbacks : public BLEServerCallbacks {
 public:
  void onConnect(BLEServer*) override {
    const bool needsCleanup = bleDisconnectPending;
    if (bleCommandQueue != nullptr) xQueueReset(bleCommandQueue);
    bleConnected = true;
    // Windows 可能在舊斷線事件尚未由 loop 處理前就快速重新連線。
    // 新連線成立後要取消舊旗標，否則第一個模式指令會被舊事件再次關燈。
    bleDisconnectPending = false;
    bleReconnectCleanupPending = needsCleanup;
    Serial.println(F("[BLE] Controller connected"));
  }

  void onDisconnect(BLEServer*) override {
    bleConnected = false;
    bleDisconnectPending = true;
    Serial.println(
        F("[BLE] Controller disconnected; LED shutdown requested; advertising resumed"));
  }
};

// 收到 BLE 文字後先放進佇列，不在藍牙回呼裡直接執行複雜工作。
class AuraBleCommandCallbacks : public BLECharacteristicCallbacks {
 public:
  void onWrite(BLECharacteristic* characteristic) override {
    if (bleCommandQueue == nullptr) return;
    const String value = characteristic->getValue();
    if (value.isEmpty() || value.length() >= sizeof(AuraBleCommand::text)) return;

    AuraBleCommand command{};
    value.toCharArray(command.text, sizeof(command.text));
    if (xQueueSend(bleCommandQueue, &command, 0) != pdTRUE) {
      Serial.printf("[BLE] Command queue full, rejected: %s\n", command.text);
    }
  }
};

// 建立 AuraWake BLE 服務：一個通道收指令，另一個通道讓手機讀狀態。
void configureBle() {
  bleCommandQueue = xQueueCreate(AuraConfig::BLE_COMMAND_QUEUE_DEPTH,
                                 sizeof(AuraBleCommand));
  if (bleCommandQueue == nullptr) {
    Serial.println(F("[BLE] FAIL: command queue allocation"));
    return;
  }

  BLEDevice::init(AuraConfig::BLE_DEVICE_NAME);
  BLEDevice::setMTU(517);
  bleServer = BLEDevice::createServer();
  bleServer->setCallbacks(new AuraBleServerCallbacks());
  bleServer->advertiseOnDisconnect(true);

  BLEService* service = bleServer->createService(AuraConfig::BLE_SERVICE_UUID);
  BLECharacteristic* commandCharacteristic = service->createCharacteristic(
      AuraConfig::BLE_COMMAND_UUID,
      BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  commandCharacteristic->setCallbacks(new AuraBleCommandCallbacks());
  bleStateCharacteristic = service->createCharacteristic(
      AuraConfig::BLE_STATE_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  bleStateCharacteristic->addDescriptor(new BLE2902());
  const String initialState = buildBleStateJson();
  bleStateCharacteristic->setValue(initialState);
  service->start();

  BLEAdvertising* advertising = bleServer->getAdvertising();
  advertising->addServiceUUID(AuraConfig::BLE_SERVICE_UUID);
  advertising->setScanResponse(true);
  advertising->start();
  Serial.printf("[BLE] Advertising as %s (state=%u bytes)\n",
                AuraConfig::BLE_DEVICE_NAME, initialState.length());
}

// 在主 loop() 中處理 BLE 佇列，並定期更新手機可讀取的狀態。
void serviceBle(uint32_t nowMs) {
  if (bleReconnectCleanupPending) {
    // 先清除上一個控制器留下的發光狀態，再處理新連線送來的指令。
    bleReconnectCleanupPending = false;
    selfTestActive = false;
    if (!wakeAlarmRunning && !sleepTimerActive) {
      setMode(AuraMode::Off);
      renderOff();
    }
    bleStatePublishPending = true;
    Serial.println(F("[BLE] Fast reconnect cleanup complete"));
  }

  if (bleDisconnectPending && !bleConnected && !wakeAlarmRunning && !sleepTimerActive) {
    // 藍牙斷線就清空舊指令並關燈，避免無人控制時仍持續發光。
    bleDisconnectPending = false;
    if (bleCommandQueue != nullptr) xQueueReset(bleCommandQueue);
    selfTestActive = false;
    setMode(AuraMode::Off);
    renderOff();
    bleStatePublishPending = true;
    Serial.println(F("[BLE] Disconnect shutdown complete: all LEDs off"));
  } else if (bleDisconnectPending) {
    // 已經有新控制器連回來，不再執行上一個連線留下的關燈要求。
    bleDisconnectPending = false;
  }

  bool commandProcessed = false;
  if (bleCommandQueue != nullptr) {
    AuraBleCommand command{};
    while (xQueueReceive(bleCommandQueue, &command, 0) == pdTRUE) {
      if (!applyBleControlCommand(String(command.text))) {
        Serial.printf("[BLE] Rejected command: %s\n", command.text);
      }
      commandProcessed = true;
    }
  }

  if (commandProcessed) bleStatePublishPending = true;
}

// 要在 renderLeds() 後發布，狀態裡的模式、設定與估算電流才屬於同一幀。
void publishBleState(uint32_t nowMs, bool ledFrameRendered) {
  if (bleStateCharacteristic == nullptr) return;
  const bool publishDue = bleStatePublishPending ||
                          nowMs - lastBleStateUpdateMs >= 750;
  if (!publishDue || !ledFrameRendered) return;
  bleStatePublishPending = false;
  lastBleStateUpdateMs = nowMs;
  bleStateCharacteristic->setValue(buildBleStateJson());
  if (bleConnected) {
    // 網頁若已訂閱通知，就不必等下一次主動讀取才看見新狀態。
    bleStateCharacteristic->notify();
  }
}

// 每一幀依目前模式選擇正確的燈效；自我測試進行時有最高優先權。
uint32_t benchStartUs = 0, benchFrames = 0, benchErrors = 0;
bool renderLeds(uint32_t nowMs) {
  // 僅限序列埠要求且已關燈時測全黑傳輸，正常閃燈、排程與感測優先。
  if (benchStartUs) {
    if (settings.mode != AuraMode::Off || selfTestActive) {
      benchStartUs = 0;
    } else {
      leds.clear();
      if (!leds.show(0)) ++benchErrors;
      ++benchFrames;
      uint32_t us = micros() - benchStartUs;
      if (us >= 3000000UL) {
        Serial.printf("[BLACK] frames=%lu errors=%lu fps=%.1f\n",
                      benchFrames, benchErrors, benchFrames * 1e6f / us);
        benchStartUs = 0;
      }
      return true;
    }
  }
  if (standbyActive) {
    if (nowMs - lastFrameMs >= AuraConfig::FRAME_INTERVAL_MS) {
      lastFrameMs = nowMs;
      renderOff();
      return true;
    }
    return false;
  }
  if (selfTestActive) {
    serviceSelfTest(nowMs);
    return true;
  }
  // 呼吸時由 RMT 傳輸速度控制刷新；其他模式維持原本的 33 ms。
  if (!(settings.mode == AuraMode::Mood && settings.moodBreathing) &&
      nowMs - lastFrameMs < AuraConfig::FRAME_INTERVAL_MS) return false;
  lastFrameMs = nowMs;

  if (demoLevel) {
    const uint32_t elapsed = nowMs - demoStart;
    if (elapsed >= 35000UL) { endDemo(true); return true; }
    for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i)
      leds.setPixel(i, AuraWakePattern::pixel(elapsed, i, 30000UL, sleepPlan[3], 3));
    leds.show(percentToByte(demoLevel), false);
    if (!leds.lastWriteOk()) endDemo();
    return true;
  }
  switch (settings.mode) {
    case AuraMode::Wake:
      renderWake(nowMs);
      break;
    case AuraMode::EyeComfort:
      renderEyeComfort(nowMs);
      break;
    case AuraMode::Mood:
      renderMood(nowMs);
      break;
    case AuraMode::Off:
    default:
      renderOff();
      break;
  }
  return true;
}

// 處理從序列監控視窗輸入的測試指令。
// SENSORS 可看一次感測值；SENSORSTREAM 會每 0.5 秒持續顯示／停止顯示。
void handleSerialCommand(String command) {
  command.trim();
  if (command == "STATE") {
    Serial.println(buildBleStateJson());
  } else if (command == "BLACKBENCH" && settings.mode == AuraMode::Off && !selfTestActive) {
    benchFrames = benchErrors = 0;
    benchStartUs = micros();
    Serial.printf("[LEVEL] 7/34/100 = %.2f/%.2f/%.2f step=%d\n",
        bedtimeLevel(7)/2.55f, bedtimeLevel(34)/2.55f, bedtimeLevel(100)/2.55f,
        AuraConfig::TOUCH_SWIPE_BRIGHTNESS_STEP_PERCENT);
    // 只計算參考案例，不將色光送出。
    const float peak = (86.f/255.f) * (1040.f / (160.f*367.f*20.f/255.f));
    AuraLedEngine::BreathMixer test;
    float worst = 0, sums[3] = {};
    for (int n = 0; n < 2100; ++n) {
      const float scale = peak * (0.3f + 0.7f * breathProgress(n / 2100.f));
      AuraRgb v = test.mix({255,98,14},scale,true);
      sums[0] += v.r - 255*scale;
      sums[1] += v.g - 98*scale;
      sums[2] += v.b - 14*scale;
      if (n%14 == 13) for (auto &sum:sums) {
        worst = max(worst, fabsf(sum)/14.f);
        sum = 0;
      }
    }
    Serial.printf("[BREATH] 140fps simulation max100msError=%.4f\n",worst);
  } else if (command.startsWith("WAKEFRAME:")) {
    // 只計算畫面，不點燈：用來確認第一圈、回圈及完成時的真實動畫演算法。
    const uint32_t elapsed = command.substring(10).toInt();
    uint16_t lit = 0;
    uint16_t maximum = 0;
    uint16_t brightest = 0;
    for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i) {
      const AuraRgb color = AuraWakePattern::pixel(elapsed, i, sunriseMs(), sleepPlan[3]);
      const uint16_t sum = color.r + color.g + color.b;
      if (sum) ++lit;
      if (sum > maximum) { maximum = sum; brightest = i; }
    }
    const AuraRgb first = AuraWakePattern::pixel(elapsed, 0, sunriseMs(), sleepPlan[3]);
    const AuraRgb last = AuraWakePattern::pixel(elapsed, AuraConfig::LED_COUNT - 1, sunriseMs(), sleepPlan[3]);
    Serial.printf("[WAKEFRAME] ms=%lu lit=%u peak=%u first=%u last=%u max=%u\n",
                  elapsed, lit, brightest, first.r, last.r, maximum);
  } else if (command == "SENSORS") {
    printInputStatus();
  } else if (command == "SENSORSTREAM") {
    sensorStreamEnabled = !sensorStreamEnabled;
    Serial.printf("[SENSORS] stream %s\n", sensorStreamEnabled ? "ON" : "OFF");
  } else if (command == "SELFTEST") {
    startSelfTest();
  } else if (command == "OFF") {
    setMode(AuraMode::Off);
  } else if (command == "POWER") {
    turnOffFromTouch();  // 實測長按共用邏輯，免手勢辨識干擾排程測試。
  } else if (command.startsWith("BLE|")) {
    const bool accepted = applyBleControlCommand(command.substring(4));
    Serial.printf("[SERIAL] BLE parser test: %s\n", accepted ? "PASS" : "FAIL");
  } else if (!command.isEmpty()) {
    Serial.println(F(
        "[SERIAL] Commands: BLE|command, STATE, SENSORS, SENSORSTREAM, SELFTEST, OFF"));
  }
}

// 從序列埠逐字收資料；讀到換行才把整行交給 handleSerialCommand()。
void serviceSerial() {
  while (Serial.available() > 0) {
    const char c = static_cast<char>(Serial.read());
    if (c == '\r') continue;
    if (c == '\n') {
      handleSerialCommand(serialLine);
      serialLine = "";
    } else if (serialLine.length() < 128) {
      serialLine += c;
    }
  }
}

// Arduino 開機時只執行一次：讀設定，然後啟動 LED、I²C 輸入與 BLE。
void setup() {
  Serial.begin(AuraConfig::SERIAL_BAUD);
#if ARDUINO_USB_CDC_ON_BOOT
  // 電腦沒有開序列監控時，除錯訊息可略過，不能等 USB 緩衝而卡住燈光。
  Serial.setTxTimeoutMs(0);
#endif
  delay(250);
  Serial.println(F("\n[AURAWAKE] Smart mask booting"));

  preferences.begin("aurawake", false);
  loadSettings();
  // 上電後必須先由紅外線確認已戴上，才允許任何燈光模式。
  settings.mode = AuraMode::Off;
  leds.setCurrentLimit(settings.currentLimitMa);
  const bool ledOk = leds.begin();
  modeEnteredMs = millis();
  wakeStartedMs = millis();

  // 兩塊板都以 3.3V 運作，共用 GPIO6/GPIO7 的 I²C 匯流排。
  Wire.begin(AuraConfig::I2C_SDA_PIN, AuraConfig::I2C_SCL_PIN,
             AuraConfig::I2C_FREQUENCY_HZ);
  Wire.setTimeOut(AuraConfig::I2C_TIMEOUT_MS);
  delay(20);
  const bool proximityOk = proximitySensor.begin(
      Wire, AuraConfig::APDS9930_I2C_ADDRESS);
  const bool sliderOk = touchSlider.begin(
      Wire, AuraConfig::TOUCH_SLIDER_I2C_ADDRESS,
      AuraConfig::TOUCH_SLIDER_READ_COMMAND);

  configureBle();

  startupOk = ledOk && proximityOk && sliderOk;
  Serial.printf(
      "[BOOT] %s (LED=%s, APDS9930=%s, BMS00040=%s, BLE=READY, heap=%u)\n",
                startupOk ? "PASS" : "FAIL", ledOk ? "OK" : "FAIL",
                proximityOk ? "OK" : "FAIL", sliderOk ? "OK" : "FAIL",
                ESP.getFreeHeap());
  Serial.println(F(
      "[SERIAL] Commands: BLE|command, STATE, SENSORS, SENSORSTREAM, SELFTEST, OFF"));
  printInputStatus();
}

// Arduino 主循環：不停處理輸入裝置、序列埠、BLE 與 LED 動畫。
// 最後 delay(1) 只讓系統有時間處理背景工作，不會造成肉眼可見的延遲。
void loop() {
  const uint32_t nowMs = millis();
  serviceInputDevices(nowMs);
  serviceSerial();
  serviceBle(nowMs);
  // 排程儲存在 C3；到點後不依賴手機或網頁持續連線。
  const time_t alarmNow = time(nullptr);
  if (wakeAlarmEpoch && !wakeAlarmRunning && alarmNow > 1700000000) {
    const uint32_t start = wakeAlarmEpoch - leadSeconds();
    if (static_cast<uint32_t>(alarmNow) >= start) {
      if (static_cast<uint32_t>(alarmNow) >= wakeAlarmEpoch || standbyActive) {
        // 未配戴時不點燈；錯過起床時間則取消本次排程。
        if (static_cast<uint32_t>(alarmNow) >= wakeAlarmEpoch) {
          recordWake(3);
          advanceWakeQueue();
          bleStatePublishPending = true;
        }
      } else {
        setMode(AuraMode::Wake);
        wakeAlarmRunning = true;
        wakeStartedMs = nowMs - (static_cast<uint32_t>(alarmNow) - start) * 1000UL;
        Serial.println(F("[WAKE] Scheduled sunrise started"));
      }
    }
  }
  if (sleepTimerActive && !sleepRemaining(millis())) setMode(AuraMode::Off);
  // 最終起床時間後最多再亮十分鐘；避免無人操作一直亮或擋住後續排程。
  if (wakeAlarmRunning && (alarmNow >= wakeAlarmEpoch + 600UL ||
      millis() - wakeStartedMs >= leadSeconds() * 1000UL + 600000UL ||
      (wakeNext && alarmNow >= wakeAlarmEpoch && alarmNow >= wakeNext - leadSeconds()))) {
    recordWake(4);
    wakeAlarmRunning = false;
    advanceWakeQueue();
    setMode(AuraMode::Off);
  }
  const bool ledFrameRendered = renderLeds(millis());
  publishBleState(nowMs, ledFrameRendered);
  serviceSettingsSave(nowMs);
  delay(1);
}
