#pragma once

#include <Arduino.h>
#include <Wire.h>

// ============================================================
// AuraWake 輸入裝置
// 這裡只處理 I²C 通訊；要把讀值拿來做什麼，由主程式決定。
// ============================================================

// APDS-9930 紅外線接近感測器。
// VCC 與 VL 都接 3.3V；不可把 VCC 接到 5V。
class AuraApds9930 {
 public:
  // 找到正確晶片後，以較低的紅外線 LED 電流啟動接近感測。
  bool begin(TwoWire& wire, uint8_t address) {
    wire_ = &wire;
    address_ = address;

    uint8_t chipId = 0;
    if (!readByte(REG_ID, chipId) || chipId != EXPECTED_ID) return false;

    // 先關閉感測功能，再設定量測時間、脈衝數與增益。
    if (!writeByte(REG_ENABLE, 0x00)) return false;
    if (!writeByte(REG_PROXIMITY_TIME, 0xFF)) return false;
    if (!writeByte(REG_PROXIMITY_PULSE_COUNT, 0x04)) return false;

    // 12.5mA IR LED、CH1 接收二極體、8 倍接近增益、1 倍環境光增益。
    // 眼罩距離臉很近，先採用最低紅外線電流，再依實測值調整。
    if (!writeByte(REG_CONTROL, 0xEC)) return false;

    // PON 開啟晶片電源，PEN 開啟接近感測。
    if (!writeByte(REG_ENABLE, ENABLE_POWER | ENABLE_PROXIMITY)) return false;
    delay(4);
    ready_ = true;
    return true;
  }

  bool ready() const { return ready_; }

  // 讀取 10 位元接近值：0 表示反射很少，越接近物體通常數值越高。
  bool readProximity(uint16_t& value) {
    if (!ready_) return false;
    uint16_t raw = 0;
    if (!readWord(REG_PROXIMITY_DATA_LOW, raw)) return false;
    value = raw & 0x03FF;
    return true;
  }

 private:
  static constexpr uint8_t EXPECTED_ID = 0x39;
  static constexpr uint8_t COMMAND_SELECT = 0x80;
  static constexpr uint8_t COMMAND_WORD = 0x20;

  static constexpr uint8_t REG_ENABLE = 0x00;
  static constexpr uint8_t REG_PROXIMITY_TIME = 0x02;
  static constexpr uint8_t REG_PROXIMITY_PULSE_COUNT = 0x0E;
  static constexpr uint8_t REG_CONTROL = 0x0F;
  static constexpr uint8_t REG_ID = 0x12;
  static constexpr uint8_t REG_PROXIMITY_DATA_LOW = 0x18;

  static constexpr uint8_t ENABLE_POWER = 0x01;
  static constexpr uint8_t ENABLE_PROXIMITY = 0x04;

  TwoWire* wire_ = nullptr;
  uint8_t address_ = 0;
  bool ready_ = false;

  bool writeByte(uint8_t reg, uint8_t value) {
    wire_->beginTransmission(address_);
    wire_->write(COMMAND_SELECT | reg);
    wire_->write(value);
    return wire_->endTransmission() == 0;
  }

  bool readByte(uint8_t reg, uint8_t& value) {
    wire_->beginTransmission(address_);
    wire_->write(COMMAND_SELECT | reg);
    if (wire_->endTransmission(false) != 0) return false;
    if (wire_->requestFrom(address_, static_cast<uint8_t>(1)) != 1) return false;
    value = wire_->read();
    return true;
  }

  bool readWord(uint8_t reg, uint16_t& value) {
    wire_->beginTransmission(address_);
    wire_->write(COMMAND_SELECT | COMMAND_WORD | reg);
    if (wire_->endTransmission(false) != 0) return false;
    if (wire_->requestFrom(address_, static_cast<uint8_t>(2)) != 2) return false;
    const uint8_t low = wire_->read();
    const uint8_t high = wire_->read();
    value = static_cast<uint16_t>(low) |
            (static_cast<uint16_t>(high) << 8);
    return true;
  }
};

// BMS00040 八段電容式滑條。
class AuraTouchSlider {
 public:
  bool begin(TwoWire& wire, uint8_t address, uint8_t readCommand) {
    wire_ = &wire;
    address_ = address;
    readCommand_ = readCommand;

    // 只送一次位址測試 ACK，不會改變滑條內部設定。
    wire_->beginTransmission(address_);
    ready_ = wire_->endTransmission() == 0;
    return ready_;
  }

  bool ready() const { return ready_; }

  // position 為 0～7；沒有觸碰時為 0xFF。
  bool readPosition(uint8_t& position) {
    if (!ready_) return false;
    wire_->beginTransmission(address_);
    wire_->write(readCommand_);
    if (wire_->endTransmission() != 0) return false;
    if (wire_->requestFrom(address_, static_cast<uint8_t>(1)) != 1) return false;
    position = wire_->read();
    return position == 0xFF || position <= 7;
  }

 private:
  TwoWire* wire_ = nullptr;
  uint8_t address_ = 0;
  uint8_t readCommand_ = 0;
  bool ready_ = false;
};
