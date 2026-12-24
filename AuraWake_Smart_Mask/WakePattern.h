#pragma once
#include "LedEngine.h"

namespace AuraWakePattern {
constexpr uint32_t DURATION_MS = 15UL * 60000UL;
// 固定 60 圈，10 / 15 / 20 分鐘分別每圈 10 / 15 / 20 秒。
constexpr uint32_t LAPS = 60UL;
constexpr uint32_t lapMs(uint32_t duration) { return duration / LAPS; }
constexpr uint32_t LEAD_SECONDS = DURATION_MS / 1000UL + 5UL * 60UL;

// 深紅 → 橘黃 → 白天暖白，沿途不會突然變綠。
inline AuraRgb sunlight(float progress) {
  struct Stop { float position; AuraRgb color; };
  static constexpr Stop stops[] = {
    {0.00f, {255, 8, 0}}, {0.20f, {255, 36, 0}},
    {0.45f, {255, 84, 5}}, {0.70f, {255, 142, 34}},
    {0.88f, {255, 188, 92}}, {1.00f, {255, 245, 230}}
  };
  progress = constrain(progress, 0.0f, 1.0f);
  for (uint8_t i = 1; i < 6; ++i) {
    if (progress <= stops[i].position) {
      return AuraLedEngine::blend(stops[i - 1].color, stops[i].color,
          (progress - stops[i - 1].position) /
          (stops[i].position - stops[i - 1].position));
    }
  }
  return stops[5].color;
}

// 不靠累積畫面：由經過時間直接算出每顆燈，掉幀或晚開始也不會跑錯。
inline AuraRgb pixel(uint32_t elapsed, uint16_t index, uint32_t duration = DURATION_MS, bool soft = false, uint32_t laps = LAPS) {
  if (elapsed == 0) return {0, 0, 0};  // 起點全滅，下一幀第一顆亮起。
  if (elapsed >= duration) return sunlight(1.0f);
  constexpr uint16_t count = AuraConfig::LED_COUNT;
  const uint32_t step = static_cast<uint32_t>(
      static_cast<uint64_t>(elapsed) * count / (duration / laps));
  const uint16_t head = step % count;
  const uint16_t distance = (head + count - index) % count;
  // 第一圈還沒被光球經過的燈必須保持黑色，尾光不能繞到燈帶末端。
  if (step < distance) return {0, 0, 0};
  const uint32_t visitStep = step - distance;
  const uint32_t finalVisitStep = laps * count - 1;
  float progress = visitStep / static_cast<float>(finalVisitStep);
  if (soft) progress *= progress;  // 柔和曲線：前段較暗，終點不變。
  // 每次經過後保留底光。每圈加亮一點；光球和近端尾光比底光亮。
  const float base = 16.0f + 239.0f * progress;
  const float peak = 48.0f + 207.0f * progress;
  float level = base;
  if (distance < AuraConfig::WAKE_TAIL_LENGTH) {
    const float tail = 1.0f - distance /
        static_cast<float>(AuraConfig::WAKE_TAIL_LENGTH);
    level += (peak - base) * tail * tail;
  }
  return AuraLedEngine::scale(sunlight(progress), level / 255.0f);
}
}  // namespace AuraWakePattern
