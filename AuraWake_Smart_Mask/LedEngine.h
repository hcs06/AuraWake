#pragma once

#include <Arduino.h>
#include <esp_arduino_version.h>
#include <math.h>

#include "AuraConfig.h"

#if ESP_ARDUINO_VERSION_MAJOR < 3
#error "AuraWake requires ESP32 by Espressif Systems board package 3.x or newer."
#endif

// 一個顏色由紅、綠、藍三個數值組成；每個數值範圍是 0～255。
struct AuraRgb {
  uint8_t r;
  uint8_t g;
  uint8_t b;
};

// 這個類別專門處理 LED：記住每顆顏色、限制電流，最後把資料送到燈帶。
class AuraLedEngine {
 public:
  // 啟動 ESP32-C3 的 RMT 硬體，並先把全部 LED 關掉。
  bool begin() {
    // Gamma 只在開機時計算一次；之後每一幀直接查表，速度會快很多。
    for (uint16_t value = 0; value < 256; ++value) {
      const float normalized = value / 255.0f;
      _gammaLut[value] = static_cast<uint8_t>(
          powf(normalized, 2.2f) * 255.0f + 0.5f);
    }

    _ready = rmtInit(AuraConfig::LED_PIN, RMT_TX_MODE, RMT_MEM_NUM_BLOCKS_1, 10000000);
    clear();
    if (_ready) {
      show(0);
    }
    return _ready;
  }

  // ready() 可確認 RMT 是否啟動成功。
  bool ready() const { return _ready; }

  // 設定最大電流，數值超出安全範圍時會自動拉回範圍內。
  void setCurrentLimit(uint16_t milliAmps) {
    _currentLimitMa = constrain(milliAmps, AuraConfig::MIN_CURRENT_LIMIT_MA,
                                AuraConfig::MAX_CURRENT_LIMIT_MA);
  }

  uint16_t currentLimit() const { return _currentLimitMa; }
  uint16_t estimatedCurrent() const { return _estimatedCurrentMa; }
  uint8_t appliedScalePercent() const { return _appliedScalePercent; }

  // clear：清空所有顏色；fill：全部設成同色；setPixel：只設定其中一顆。
  void clear() {
    for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i) {
      _pixels[i] = {0, 0, 0};
    }
  }

  void fill(AuraRgb color) {
    for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i) {
      _pixels[i] = color;
    }
  }

  void setPixel(uint16_t index, AuraRgb color) {
    if (index < AuraConfig::LED_COUNT) {
      _pixels[index] = color;
    }
  }

  // 把目前記住的顏色真正送到 LED。brightness 的範圍是 0～255。
  // 日出使用自己的線性漸亮曲線，所以傳入 gammaCorrect=false；仍會限制電流。
  // 每個通道累積捨入誤差，下一幀補回。整條只計算一次，不按位置分色。
  struct BreathMixer {
    float error[3] = {};
    AuraRgb mix(AuraRgb color, float scale, bool smooth, bool gray = false) {
      const uint8_t rgb[] = {color.r, color.g, color.b};
      uint8_t out[3];
      if (gray && smooth) {
        // 先決定全色亮度，再把小數餘量分給累積誤差最大的通道。
        // 避免低亮度白光的三個通道同時從 1 跳至 2。
        float sum = 0;
        for (int i=0; i<3; ++i) {
          const float want = rgb[i]*scale;
          out[i] = uint8_t(want);
          error[i] += want - out[i];
          sum += error[i];
        }
        int extra = constrain(int(sum+0.5f),0,3);
        bool added[3] = {};
        while (extra-- > 0) {
          int best = -1;
          for (int i=0; i<3; ++i)
            if (!added[i] && out[i]<255 && (best<0 || error[i]>error[best])) best=i;
          if (best<0) break;
          ++out[best];
          added[best]=true;
          error[best]-=1.f;
        }
        return {out[0],out[1],out[2]};
      }
      for (int i = 0; i < 3; ++i) {
        const float target = rgb[i] * scale;
        const float value = target + (smooth ? error[i] : 0.f);
        const int rounded = int(value + 0.5f);
        out[i] = constrain(rounded, 0, 255);
        error[i] = smooth && target > 0 ? value - out[i] : 0.f;
      }
      return {out[0],out[1],out[2]};
    }
  };

  bool show(float brightness, bool gammaCorrect = true, float breath = -1.f, bool gray = false) {
    if (!_ready) return false;

    // 先校正顏色，再算這個畫面在安全電流內最多能亮多少。
    // 使用者的亮度會平均映射到整段安全範圍，不會在高亮度卡成平台。
    uint32_t fullBrightnessChannelSum = 0;
    for (uint16_t i = 0; i < AuraConfig::LED_COUNT; ++i) {
      _correctedPixels[i] = {
          gammaCorrect ? gamma8(_pixels[i].r) : _pixels[i].r,
          gammaCorrect ? gamma8(_pixels[i].g) : _pixels[i].g,
          gammaCorrect ? gamma8(_pixels[i].b) : _pixels[i].b,
      };
      fullBrightnessChannelSum += _correctedPixels[i].r +
                                  _correctedPixels[i].g +
                                  _correctedPixels[i].b;
    }

    // 先扣掉 LED 待機電流，再計算 100% 亮度時允許的安全比例。
    const float idleCurrent = AuraConfig::LED_COUNT * 1.0f;
    const float fullBrightnessDynamicCurrent =
        fullBrightnessChannelSum * 20.0f / 255.0f;
    const float allowedDynamicCurrent = max(0.0f, _currentLimitMa - idleCurrent);
    float safeMaximumScale = 1.0f;
    if (fullBrightnessDynamicCurrent > allowedDynamicCurrent &&
        fullBrightnessDynamicCurrent > 0.0f) {
      safeMaximumScale = allowedDynamicCurrent /
                         fullBrightnessDynamicCurrent;
    }
    _appliedScalePercent = static_cast<uint8_t>(
        safeMaximumScale * 100.0f + 0.5f);
    const float outputScale = (brightness / 255.0f) * safeMaximumScale;
    const bool uniform = breath >= 0.f;
    static BreathMixer mixer;
    static uint32_t lastUs = 0;
    static unsigned stable = 0;
    AuraRgb mood = {};
    if (uniform) {
      const uint32_t now = micros();
      // 不穩定或太暗時停用時間混合，避免慢速補幀及整條明滅。
      stable = (lastUs && now-lastUs <= 10000 && _lastWriteOk) ? min(32U,stable+1) : 0;
      lastUs = now;
      const AuraRgb c = _correctedPixels[0];
      const float minScale = AuraConfig::MOOD_BREATH_MIN_SCALE_PERCENT / 100.f;
      const float scale = outputScale * (minScale + (1.f-minScale)*breath);
      const float dominant = max(c.r,max(c.g,c.b)) * scale;
      // 灰白的能量分散在三色，單一通道低於 4 不代表整條太暗。
      const float sum = (c.r + c.g + c.b) * scale;
      mood = mixer.mix(c, scale, stable >= 12 && (gray ? sum >= 3.f : dominant >= 4.f), gray);
      // 每一幀仍受原本的電流預算約束，包含三通道同時向上捨入時。
      const int budget = int(allowedDynamicCurrent * 255.f / (20.f * AuraConfig::LED_COUNT));
      while (mood.r + mood.g + mood.b > budget) {
        if (mood.r >= mood.g && mood.r >= mood.b) --mood.r;
        else if (mood.g >= mood.b) --mood.g;
        else --mood.b;
      }
    } else {
      stable = lastUs = 0;
      mixer = {};
    }

    size_t symbolIndex = 0;
    uint32_t limitedChannelSum = 0;
    for (uint16_t led = 0; led < AuraConfig::LED_COUNT; ++led) {
      // 不按燈珠位置分散小數亮度；同色輸入在同一幀必須送出相同 RGB。
      const uint8_t r = uniform ? mood.r : static_cast<uint8_t>(
          _correctedPixels[led].r * outputScale);
      const uint8_t g = uniform ? mood.g : static_cast<uint8_t>(
          _correctedPixels[led].g * outputScale);
      const uint8_t b = uniform ? mood.b : static_cast<uint8_t>(
          _correctedPixels[led].b * outputScale);
      limitedChannelSum += r + g + b;

      // WS2812B 的傳送順序不是 RGB，而是 G、R、B；每個位元從最高位開始送。
      encodeByte(g, symbolIndex);
      encodeByte(r, symbolIndex);
      encodeByte(b, symbolIndex);
    }

    _estimatedCurrentMa = static_cast<uint16_t>(
        idleCurrent + limitedChannelSum * 20.0f / 255.0f + 0.5f);

    // 160 顆 LED 約 4.6 ms 可送完；有限等待可避免 RMT 異常時卡死。
    _lastWriteOk = rmtWrite(AuraConfig::LED_PIN, _symbols, symbolIndex,
                            AuraConfig::LED_WRITE_TIMEOUT_MS);
    return _lastWriteOk;
  }

  bool lastWriteOk() const { return _lastWriteOk; }

  // scale：把一個顏色按比例變暗，例如 amount=0.5 就是約一半亮度。
  static AuraRgb scale(AuraRgb color, float amount) {
    amount = constrain(amount, 0.0f, 1.0f);
    return {
        static_cast<uint8_t>(color.r * amount + 0.5f),
        static_cast<uint8_t>(color.g * amount + 0.5f),
        static_cast<uint8_t>(color.b * amount + 0.5f),
    };
  }

  // blend：在兩個顏色之間混色；amount=0 是 from，amount=1 是 to。
  static AuraRgb blend(AuraRgb from, AuraRgb to, float amount) {
    amount = constrain(amount, 0.0f, 1.0f);
    return {
        static_cast<uint8_t>(from.r + (to.r - from.r) * amount + 0.5f),
        static_cast<uint8_t>(from.g + (to.g - from.g) * amount + 0.5f),
        static_cast<uint8_t>(from.b + (to.b - from.b) * amount + 0.5f),
    };
  }

  // 把色溫（Kelvin）換算成 RGB。這只是視覺模擬，不等於真正高演色白光。
  static AuraRgb kelvinToRgb(uint16_t kelvin) {
    float temperature = constrain(kelvin, 1000, 12000) / 100.0f;
    float red;
    float green;
    float blue;

    if (temperature <= 66.0f) {
      red = 255.0f;
      green = 99.4708025861f * logf(temperature) - 161.1195681661f;
      if (temperature <= 19.0f) {
        blue = 0.0f;
      } else {
        blue = 138.5177312231f * logf(temperature - 10.0f) - 305.0447927307f;
      }
    } else {
      red = 329.698727446f * powf(temperature - 60.0f, -0.1332047592f);
      green = 288.1221695283f * powf(temperature - 60.0f, -0.0755148492f);
      blue = 255.0f;
    }

    return {
        static_cast<uint8_t>(constrain(red, 0.0f, 255.0f)),
        static_cast<uint8_t>(constrain(green, 0.0f, 255.0f)),
        static_cast<uint8_t>(constrain(blue, 0.0f, 255.0f)),
    };
  }

 private:
  // Gamma 校正：配合人眼對亮度的感覺，避免低亮度一下子看起來太亮。
  uint8_t gamma8(uint8_t value) const { return _gammaLut[value]; }

  // 把一個 8-bit 數值編碼成 WS2812B 看得懂的高、低電位時間。
  void encodeByte(uint8_t value, size_t& symbolIndex) {
    for (uint8_t bit = 0; bit < 8; ++bit) {
      const bool one = value & (1U << (7U - bit));
      rmt_data_t& symbol = _symbols[symbolIndex++];
      symbol.level0 = 1;
      symbol.duration0 = one ? 8 : 4;   // 高電位維持 0.8 或 0.4 微秒
      symbol.level1 = 0;
      symbol.duration1 = one ? 4 : 8;   // 低電位維持 0.4 或 0.8 微秒
    }
  }

  // _pixels 保存 160 顆顏色；_symbols 保存稍後要由 RMT 送出的波形資料。
  AuraRgb _pixels[AuraConfig::LED_COUNT]{};
  AuraRgb _correctedPixels[AuraConfig::LED_COUNT]{};
  uint8_t _gammaLut[256]{};
  rmt_data_t _symbols[AuraConfig::LED_COUNT * 24]{};
  uint16_t _currentLimitMa = AuraConfig::DEFAULT_CURRENT_LIMIT_MA;
  uint16_t _estimatedCurrentMa = 0;
  uint8_t _appliedScalePercent = 100;
  bool _ready = false;
  bool _lastWriteOk = false;
};
