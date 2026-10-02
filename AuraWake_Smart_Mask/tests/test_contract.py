from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
INO = (ROOT / "AuraWake_Smart_Mask.ino").read_text(encoding="utf-8")
CONFIG = (ROOT / "AuraConfig.h").read_text(encoding="utf-8")
HTML = (ROOT / "demo-app" / "index.html").read_text(encoding="utf-8")
INPUTS = (ROOT / "InputDevices.h").read_text(encoding="utf-8")
LED_ENGINE = (ROOT / "LedEngine.h").read_text(encoding="utf-8")


class AuraWakeContractTests(unittest.TestCase):
    def test_hardware_contract(self):
        self.assertRegex(CONFIG, r"LED_PIN\s*=\s*4")
        self.assertRegex(CONFIG, r"LED_COUNT\s*=\s*160")
        self.assertRegex(CONFIG, r"DEFAULT_CURRENT_LIMIT_MA\s*=\s*1200")
        self.assertRegex(CONFIG, r"MAX_CURRENT_LIMIT_MA\s*=\s*1200")
        self.assertRegex(CONFIG, r"EYE_COMFORT_MAX_PERCENT\s*=\s*45")
        self.assertRegex(CONFIG, r"MOOD_MAX_PERCENT\s*=\s*80")

    def test_i2c_input_hardware_contract(self):
        self.assertRegex(CONFIG, r"I2C_SDA_PIN\s*=\s*6")
        self.assertRegex(CONFIG, r"I2C_SCL_PIN\s*=\s*7")
        self.assertRegex(CONFIG, r"APDS9930_I2C_ADDRESS\s*=\s*0x39")
        self.assertRegex(CONFIG, r"TOUCH_SLIDER_I2C_ADDRESS\s*=\s*0x50")
        self.assertRegex(CONFIG, r"TOUCH_SLIDER_READ_COMMAND\s*=\s*0x0D")
        self.assertIn("#include <Wire.h>", INPUTS)
        self.assertIn("class AuraApds9930", INPUTS)
        self.assertIn("class AuraTouchSlider", INPUTS)
        self.assertIn("REG_PROXIMITY_DATA_LOW", INPUTS)

    def test_slider_controls_brightness_safely(self):
        self.assertNotIn("sliderBrightnessPercent", INO)
        self.assertIn("applySliderSwipeBrightness", INO)
        self.assertIn("brightnessLimitForCurrentMode", INO)
        self.assertIn("settings.brightnessPercent = nextBrightness", INO)
        self.assertRegex(CONFIG, r"TOUCH_SLIDE_MIN_STEPS\s*=\s*2")
        self.assertRegex(
            CONFIG,
            r"TOUCH_SWIPE_BRIGHTNESS_STEP_PERCENT\s*=\s*5",
        )
        self.assertRegex(CONFIG, r"TOUCH_RELEASE_CONFIRM_SAMPLES\s*=\s*2")
        self.assertRegex(CONFIG, r"TOUCH_TAP_MIN_SAMPLES\s*=\s*2")
        self.assertRegex(CONFIG, r"INPUT_POLL_INTERVAL_MS\s*=\s*25")
        self.assertRegex(CONFIG, r"I2C_TIMEOUT_MS\s*=\s*10")
        self.assertIn("INPUT_FAILURE_RETRY_MS", INO)
        self.assertIn("applySliderSwipeBrightness(sliderSwipeDirection)", INO)
        self.assertIn("sliderSwipeDirection = movement > 0 ? 1 : -1;", INO)
        self.assertIn("!sliderTouchHadAnyMovement", INO)
        self.assertIn("ambiguous movement ignored", INO)
        self.assertIn(
            "sliderNoTouchCount >= AuraConfig::TOUCH_RELEASE_CONFIRM_SAMPLES",
            INO,
        )
        self.assertNotIn("sliderBrightnessDirty", INO)
        self.assertIn("tapCount == 2", INO)
        self.assertIn("settings.moodPalette = (settings.moodPalette + 1) % 4", INO)
        self.assertIn("tapCount >= 3", INO)
        self.assertIn("setMode(AuraMode::EyeComfort)", INO)
        self.assertIn("SENSORSTREAM", INO)
        self.assertIn('id="diagSlider"', HTML)
        self.assertIn("next.sliderPosition", HTML)
        self.assertIn(
            "if (previousPosition != nextPosition) bleStatePublishPending = true;",
            INO,
        )

    def test_proximity_standby_safety(self):
        self.assertIn("PROXIMITY_WORN_THRESHOLD", CONFIG)
        self.assertIn("PROXIMITY_REMOVED_THRESHOLD", CONFIG)
        self.assertIn("void updateWearState", INO)
        self.assertIn("void enterStandby", INO)
        self.assertIn("standbyActive = true", INO)
        self.assertIn("settings.mode = AuraMode::Off", INO)
        self.assertIn("if (standbyActive)", INO)
        self.assertIn("Ignored during standby", INO)
        standby = INO[INO.index("void enterStandby("):INO.index("void updateWearState(")]
        self.assertGreaterEqual(standby.count("bleStatePublishPending = true;"), 2)

    def test_proximity_runtime_failure_is_fail_safe(self):
        self.assertRegex(CONFIG, r"PROXIMITY_RUNTIME_TIMEOUT_MS\s*=\s*1000")
        self.assertIn("proximityRuntimeReady", INO)
        self.assertIn("lastProximitySuccessMs", INO)
        state_block = INO[INO.index("String buildBleStateJson"):
                          INO.index("uint8_t brightnessLimitForCurrentMode")]
        self.assertIn('json += proximityRuntimeReady ? F("true")', state_block)
        input_start = INO.index("void serviceInputDevices(")
        input_block = INO[input_start:INO.index("void saveSettings() {", input_start)]
        self.assertIn("PROXIMITY_RUNTIME_TIMEOUT_MS", input_block)
        self.assertIn("proximityRuntimeReady = false", input_block)
        self.assertIn("enterStandby(nowMs)", input_block)
        self.assertIn("const bool recovered = !proximityRuntimeReady", input_block)
        self.assertIn("proximityTransitionStartedMs = 0", input_block)

    def test_modes_and_controls_are_present(self):
        for mode in ("wake", "eye", "mood", "off"):
            self.assertIn(f'data-mode="{mode}"', HTML)
        for control in (
            "brightness",
            "eyeKelvin",
            "moodShade",
            "wakeMinutes",
            "wakeLapSeconds",
        ):
            self.assertIn(f'id="{control}"', HTML)

    def test_bluetooth_contract(self):
        uuids = re.findall(
            r'BLE_(?:SERVICE|COMMAND|STATE)_UUID\[\]\s*=\s*"([^"]+)"', CONFIG
        )
        self.assertEqual(len(uuids), 3)
        for uuid in uuids:
            self.assertIn(uuid, HTML)
        self.assertIn("BLEDevice::init", INO)
        self.assertIn("navigator.bluetooth.requestDevice", HTML)
        for command in ("M:wake", "M:eye", "M:mood", "M:off"):
            self.assertIn(command, INO)

    def test_firmware_is_pure_bluetooth(self):
        for forbidden in (
            "#include <WiFi.h>",
            "#include <WebServer.h>",
            "#include <DNSServer.h>",
            "#include <ESPmDNS.h>",
            "WiFi.",
            "WebServer",
            "DNSServer",
            "MDNS.",
            "configTime(",
            "AURA_WAKE_WEB_UI",
        ):
            self.assertNotIn(forbidden, INO)
        for forbidden in ("AP_SSID", "AP_PASSWORD", "MDNS_HOST", "NTP_SERVER"):
            self.assertNotIn(forbidden, CONFIG)

    def test_demo_is_bluetooth_only(self):
        for forbidden in (
            "fetch(",
            "/api/wifi",
            "wifiPassword",
            "wifiSsid",
            "AuraWake-Setup",
            "192.168.4.1",
        ):
            self.assertNotIn(forbidden, HTML)
        self.assertIn("navigator.bluetooth.requestDevice", HTML)

    def test_demo_serializes_gatt_operations(self):
        self.assertIn("bleOperationQueue", HTML)
        self.assertIn("queueBleOperation", HTML)
        self.assertIn("readBleStateDirect", HTML)
        self.assertIn("writeBleCommandDirect", HTML)
        self.assertIn("writeValueWithResponse", HTML)
        self.assertLess(
            HTML.index("writeValueWithoutResponse(bytes)"),
            HTML.index("writeValueWithResponse(bytes)"),
        )
        self.assertIn("waitForCommandState", HTML)
        self.assertIn("commandStateMatches", HTML)
        self.assertIn("requireLightingReady", HTML)
        self.assertIn("wearPill", HTML)
        self.assertIn("controlNotice", HTML)

    def test_mode_switch_is_responsive(self):
        self.assertRegex(CONFIG, r"MODE_FADE_MS\s*=\s*150")
        self.assertRegex(CONFIG, r"TOUCH_SLIDE_MIN_STEPS\s*=\s*2")
        self.assertIn("scheduleSettingsSave", INO)
        self.assertIn("serviceSettingsSave(nowMs)", INO)
        self.assertIn("path === '/api/mode' && state", HTML)
        self.assertIn("scheduleModeConfirmation(data.mode)", HTML)
        self.assertIn("function scheduleSettingsConfirmation(requestedSettings)", HTML)
        self.assertNotIn("scheduleBrightnessConfirmation", HTML)
        self.assertIn("function backgroundConfirmationCurrent(", HTML)
        self.assertIn("function backgroundControlsIdle()", HTML)
        mode_confirmation = HTML[
            HTML.index("function scheduleModeConfirmation("):
            HTML.index("const settingLabels")
        ]
        self.assertIn("const settingsSequence = settingsRequestSequence;", mode_confirmation)
        self.assertIn("backgroundControlsIdle()", mode_confirmation)
        settings_confirmation = HTML[
            HTML.index("function scheduleSettingsConfirmation("):
            HTML.index("async function writeBleCommandDirect(")
        ]
        self.assertIn("const modeSequence = modeRequestSequence;", settings_confirmation)
        self.assertIn("backgroundControlsIdle()", settings_confirmation)
        self.assertGreaterEqual(HTML.count("latest = await api('/api/state')"), 2)
        self.assertIn("const modeLabels =", HTML)
        self.assertIn("payload.d.length < 25", HTML)
        self.assertIn(r'{\"v\":1,\"d\":[\"', INO)
        self.assertIn("button.dataset.mode !== 'off' && !worn", HTML)
        self.assertIn("setInterval(refresh, 1000)", HTML)

    def test_settings_use_one_reliable_ble_command(self):
        self.assertIn('command.startsWith("C:")', INO)
        self.assertIn('"C:%u,%d,%d,%d,%d,%d,%d,%d,%d"', INO)
        settings_start = HTML.index("else if (path === '/api/settings')")
        settings_end = HTML.index("} else if (path === '/api/time/sync')", settings_start)
        settings_branch = HTML[settings_start:settings_end]
        self.assertEqual(settings_branch.count("commands.push("), 1)
        self.assertRegex(CONFIG, r"BLE_COMMAND_QUEUE_DEPTH\s*=\s*16")
        self.assertIn("Command queue full, rejected", INO)
        self.assertIn("bleDisconnectPending = false;", INO)
        self.assertIn("if (bleDisconnectPending && !bleConnected)", INO)
        self.assertNotIn("class AuraBleStateCallbacks", INO)
        self.assertIn("void publishBleState(uint32_t nowMs, bool ledFrameRendered)", INO)
        self.assertIn("if (!publishDue || !ledFrameRendered) return;", INO)
        self.assertLess(
            INO.index("const bool ledFrameRendered = renderLeds(nowMs);"),
            INO.index("publishBleState(nowMs, ledFrameRendered);"),
        )
        self.assertIn("const fieldMask = Object.keys(data).reduce", HTML)
        self.assertIn("commands.push(`C:${fieldMask}", HTML)
        self.assertIn("let bleConnectionGeneration = 0;", HTML)
        self.assertIn("let controlRunToken = 0;", HTML)
        self.assertIn("function invalidateBleSession()", HTML)
        self.assertIn("controlRunToken += 1;", HTML)
        self.assertIn("controlBusy = false;", HTML)
        self.assertIn("const generation = invalidateBleSession();", HTML)
        self.assertIn("generation !== bleConnectionGeneration", HTML)
        self.assertIn("event?.target?.gatt?.connected", HTML)
        self.assertIn("await new Promise(resolve => setTimeout(resolve, 35))", HTML)
        self.assertIn("if (bleCommandQueue != nullptr) xQueueReset(bleCommandQueue);", INO)

    def test_settings_queue_keeps_latest_rapid_changes(self):
        self.assertIn("let pendingSettings = {};", HTML)
        self.assertIn("let settingsSendRunning = false;", HTML)
        self.assertIn("let settingsDrainToken = 0;", HTML)
        self.assertIn("async function drainSettingsChanges()", HTML)
        self.assertIn("pendingSettings = { ...pendingSettings, ...values };", HTML)
        self.assertRegex(
            HTML,
            r"while \(runToken === settingsDrainToken &&\s*"
            r"generation === bleConnectionGeneration &&\s*"
            r"Object\.keys\(pendingSettings\)\.length > 0\)",
        )
        self.assertIn("await api('/api/settings', 'POST', batch)", HTML)
        self.assertIn("void drainSettingsChanges()", HTML)
        queue_start = HTML.index("function queueSettings(values)")
        queue_end = HTML.index("async function drainModeChanges()")
        self.assertNotIn("runControl(", HTML[queue_start:queue_end])

    def test_pending_settings_are_not_overwritten_by_refresh(self):
        refresh_start = HTML.index("async function refresh(")
        refresh_end = HTML.index("function queueSettings(values)")
        refresh = HTML[refresh_start:refresh_end]
        self.assertIn("settingsSendRunning", refresh)
        self.assertIn("Object.keys(pendingSettings).length", refresh)
        self.assertIn("const generation = bleConnectionGeneration;", refresh)
        self.assertIn("generation === bleConnectionGeneration", refresh)
        self.assertIn("const settingsSequence = settingsRequestSequence;", refresh)
        self.assertIn("const modeSequence = modeRequestSequence;", refresh)
        state_read = refresh.index("const next = await api('/api/state');")
        self.assertGreater(
            refresh.index("settingsSequence === settingsRequestSequence"),
            state_read,
        )
        self.assertGreater(
            refresh.index("modeSequence === modeRequestSequence"),
            state_read,
        )

    def test_web_brightness_caps_match_firmware(self):
        self.assertIn('id="brightnessLabel"', HTML)
        self.assertIn("wake: 100", HTML)
        self.assertIn("eye: 45", HTML)
        self.assertIn("mood: 80", HTML)
        self.assertIn("$('#brightness').max = brightnessLimit", HTML)
        self.assertIn("Math.min(Number(next.brightness), brightnessLimit)", HTML)
        self.assertIn("1200 mA 安全限流中", HTML)

    def test_led_current_limit_maps_brightness_across_safe_output(self):
        self.assertIn("_correctedPixels", LED_ENGINE)
        self.assertIn("_gammaLut", LED_ENGINE)
        self.assertIn("fullBrightnessChannelSum", LED_ENGINE)
        self.assertIn("safeMaximumScale", LED_ENGINE)
        self.assertIn("outputScale", LED_ENGINE)
        self.assertIn("allowedDynamicCurrent", LED_ENGINE)
        self.assertIn("limitedChannelSum", LED_ENGINE)
        self.assertIn("AuraConfig::LED_WRITE_TIMEOUT_MS", LED_ENGINE)
        self.assertNotIn("RMT_WAIT_FOR_EVER", LED_ENGINE)
        self.assertNotIn("gamma8(static_cast<uint8_t>", LED_ENGINE)

    def test_fast_state_feedback_and_single_settings_write(self):
        self.assertIn("BLECharacteristic::PROPERTY_NOTIFY", INO)
        self.assertIn("bleStateCharacteristic->notify()", INO)
        self.assertIn('preferences.putBytes("cfg1"', INO)
        save_block = INO[INO.index("void saveSettings() {"):INO.index("void scheduleSettingsSave")]
        self.assertNotIn("putUChar", save_block)
        self.assertNotIn("putUShort", save_block)
        self.assertNotIn("putShort", save_block)
        self.assertIn("blobNeedsRewrite", INO)
        self.assertIn("stored.currentLimitMa != settings.currentLimitMa", INO)

    def test_wake_progress_is_continuous_and_controls_cancel_self_test(self):
        wake_progress = INO[INO.index("float wakeProgress() {"):INO.index("String buildBleStateJson")]
        render_wake = INO[INO.index("void renderWake("):INO.index("void renderEyeComfort(")]
        set_mode = INO[INO.index("void setMode("):INO.index("AuraRgb moodColor(")]
        self.assertNotIn("completedLaps", wake_progress)
        self.assertNotIn("completedLaps", render_wake)
        self.assertIn("elapsed / static_cast<float>(totalMs)", render_wake)
        self.assertIn("leds.fill(currentBase)", render_wake)
        self.assertIn("% AuraConfig::LED_COUNT", render_wake)
        self.assertNotIn("previousBase", render_wake)
        self.assertIn("selfTestActive = false", set_mode)

    def test_mood_shade_does_not_multiply_brightness_again(self):
        self.assertIn("MOOD_DEEP_PALETTES", INO)
        self.assertIn("MOOD_LIGHT_PALETTES", INO)
        self.assertNotIn("AuraLedEngine::scale(base, 0.28f)", INO)

    def test_mood_supports_steady_and_breathing_effects(self):
        self.assertRegex(CONFIG, r"MOOD_BREATH_PERIOD_MS\s*=\s*4000")
        self.assertRegex(CONFIG, r"MOOD_BREATH_MIN_SCALE_PERCENT\s*=\s*30")
        self.assertIn("bool moodBreathing = false", INO)
        self.assertIn("settings.moodBreathing ? F(\"true\")", INO)
        self.assertIn("if (settings.moodBreathing)", INO)
        self.assertIn("cosf(phase * TWO_PI)", INO)
        self.assertIn('command == "A:steady"', INO)
        self.assertIn('command == "A:breath"', INO)
        self.assertIn("fieldMask & 0x80U", INO)
        self.assertIn("StoredSettingsV2", INO)
        self.assertIn("legacyBlobValid", INO)

    def test_demo_server_does_not_hang_on_browser_preconnect(self):
        server = (ROOT / "tools" / "start_demo.ps1").read_text(encoding="utf-8")
        handler = (ROOT / "tools" / "demo_server.py").read_text(encoding="utf-8")
        self.assertIn("demo_server.py", server)
        self.assertIn("--directory $demoRoot", server)
        self.assertIn("ThreadingHTTPServer", handler)
        self.assertIn('Cache-Control", "no-store', handler)

    def test_time_sync_uses_bluetooth(self):
        self.assertIn('command.startsWith("T:")', INO)
        self.assertIn("settimeofday(&tv, nullptr)", INO)
        self.assertIn("commands.push(`T:${Math.floor", HTML)
        self.assertNotIn("configTime(", INO)

    def test_old_wifi_credentials_are_deleted(self):
        self.assertIn('preferences.remove("ssid")', INO)
        self.assertIn('preferences.remove("pass")', INO)
        self.assertNotIn('preferences.putString("ssid"', INO)
        self.assertNotIn('preferences.putString("pass"', INO)


if __name__ == "__main__":
    unittest.main()
