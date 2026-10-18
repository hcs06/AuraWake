import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

async function render() {
  const workerUrl = new URL("../dist/server/index.js", import.meta.url);
  workerUrl.searchParams.set("test", `${process.pid}-${Date.now()}`);
  const { default: worker } = await import(workerUrl.href);

  return worker.fetch(
    new Request("http://localhost/", {
      headers: { accept: "text/html", host: "localhost", "x-forwarded-proto": "http" },
    }),
    { ASSETS: { fetch: async () => new Response("Not found", { status: 404 }) } },
    { waitUntil() {}, passThroughOnException() {} },
  );
}

test("renders the AuraWake BLE controller", async () => {
  const response = await render();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /<title>AuraWake｜智慧喚醒眼罩控制<\/title>/i);
  assert.match(html, /連線眼罩/);
  assert.match(html, /自然喚醒/);
  assert.match(html, /舒適護眼/);
  assert.match(html, /心情光線/);
  assert.match(html, /時間校準器/);
  assert.match(html, /aria-label="減少亮度"/);
  assert.match(html, /aria-label="增加亮度"/);
  assert.match(html, /<meta property="og:image" content="http:\/\/localhost\/og\.png"/i);
  assert.match(html, /<meta name="twitter:card" content="summary_large_image"/i);
  assert.doesNotMatch(html, /Your site is taking shape|Building your site/);
});

test("keeps the BLE contract and private Wi-Fi data out of the web app", async () => {
  const source = await readFile(new URL("../app/page.tsx", import.meta.url), "utf8");
  assert.match(source, /7b8f0001-6f7a-4a20-9c4a-a7d231fa0001/);
  assert.match(source, /M:\$\{requestedMode\}/);
  assert.match(source, /T:\$\{epoch\},\$\{timezoneOffset\}/);
  assert.match(source, /Android Chrome/);
  assert.match(source, /WRITE_PACING_MS = 35/);
  assert.match(source, /FALLBACK_REFRESH_MS = 5000/);
  assert.match(source, /READ_IDLE_GUARD_MS = 800/);
  assert.match(source, /function decodeBleState/);
  assert.match(source, /payload\.v !== 1 \|\| payload\.d\.length < 25/);
  assert.match(source, /return `C:\$\{fieldMask\}/);
  assert.match(source, /pendingSettings = useRef<SettingsPatch>/);
  assert.match(source, /writeValueWithoutResponse/);
  assert.match(source, /writeValueWithResponse/);
  assert.ok(
    source.indexOf("writeValueWithoutResponse(bytes)") <
      source.indexOf("writeValueWithResponse(bytes)"),
    "AuraWake-C3 實測必須優先使用 no-response，再以狀態通知確認",
  );
  assert.match(source, /startNotifications/);
  assert.match(source, /stopNotifications/);
  assert.match(source, /characteristicvaluechanged/);
  assert.match(source, /subscribeToStateNotifications/);
  assert.match(source, /cached\.modeSequence !== modeRequestSequence\.current/);
  assert.match(source, /pendingModeExpectationRef/);
  assert.match(source, /pendingSettingsExpectationRef/);
  assert.match(source, /MODE_BRIGHTNESS_LIMITS/);
  assert.match(source, /eye: 45/);
  assert.match(source, /mood: 80/);
  assert.match(source, /moodBreathing: 128/);
  assert.match(source, /merged\.moodBreathing \? 1 : 0/);
  assert.match(source, /queueSettings\(\{ moodBreathing: false \}\)/);
  assert.match(source, /queueSettings\(\{ moodBreathing: true \}\)/);
  assert.match(source, /燈光效果/);
  assert.match(source, />恆亮</);
  assert.match(source, />呼吸</);
  assert.match(source, /proximityReady/);
  assert.match(source, /maskWorn/);
  assert.match(source, /standby/);
  assert.match(source, /sliderReady/);
  assert.match(source, /connectionGeneration = useRef\(0\)/);
  assert.match(source, /modeDrainToken = useRef\(0\)/);
  assert.match(source, /settingsDrainToken = useRef\(0\)/);
  assert.match(source, /createBleOperationScheduler/);
  assert.match(source, /scheduler\.writes\.length > 0 \? "write" : "read"/);
  assert.match(source, /queueBleWrite/);
  assert.match(source, /queueBleRead/);
  assert.match(source, /invalidateBleSession/);
  assert.match(source, /removeEventListener\("gattserverdisconnected"/);
  assert.match(source, /onPointerUp/);
  assert.match(source, /onCommit/);
  assert.match(source, /void drainSettingsChanges\(\)/);
  assert.match(source, /const latest = await waitForState\(\s*generation/);
  assert.match(source, /}, \[status\]\);/);
  assert.match(source, /requestedMode === "off"/);
  assert.match(source, /cancelPendingSettingsForOff/);
  assert.match(source, /重新映射，亮度滑桿全段仍有效/);
  assert.match(source, /wakeProgressPercent\.toFixed\(1\)/);
  assert.match(source, /光球逐顆前進/);
  assert.match(source, /每圈約 15 秒/);
  assert.match(source, /尚未經過的燈不亮/);
  assert.match(source, /再保持 5 分鐘白天光/);
  assert.match(source, /Math.max\(7, normalized.brightness\)/);
  assert.match(source, /min=\{7\} max=\{brightnessLimit\}/);
  assert.match(source, /role="tablist"/);
  assert.match(source, /role="tabpanel"/);
  assert.match(source, /onTouchStart/);
  assert.match(source, /onTouchEnd/);
  assert.match(source, /關閉睡前燈光不會取消/);
  assert.match(source, /儲存排程不會關閉睡前燈光/);
  assert.doesNotMatch(source, /COMMAND_THROTTLE_MS|SETTINGS_COALESCE_MS|CONFIRMATION_DELAY_MS|refreshState = true/);
  assert.doesNotMatch(source, /ssid|password/i);
});
