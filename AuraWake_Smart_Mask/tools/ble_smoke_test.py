"""End-to-end BLE smoke test for an already flashed AuraWake-C3."""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
import time


DEVICE_NAME = "AuraWake-C3"
SERVICE_UUID = "7b8f0001-6f7a-4a20-9c4a-a7d231fa0001"
COMMAND_UUID = "7b8f0002-6f7a-4a20-9c4a-a7d231fa0001"
STATE_UUID = "7b8f0003-6f7a-4a20-9c4a-a7d231fa0001"


def normalize_state(payload: dict) -> dict:
    """Expand the compact v1 BLE tuple into the web app's named state."""
    values = payload.get("d")
    if not isinstance(values, list):
        return payload
    if payload.get("v") != 1 or len(values) < 25:
        raise RuntimeError("Unsupported AuraWake state packet")
    return {
        "mode": values[0],
        "brightness": values[1],
        "eyeKelvin": values[2],
        "moodPalette": values[3],
        "moodShade": values[4],
        "wakeMinutes": values[5],
        "wakeLapSeconds": values[6],
        "wakeProgress": values[7],
        "currentLimitMa": values[8],
        "estimatedCurrentMa": values[9],
        "powerScalePercent": values[10],
        "ledReady": values[11],
        "lastLedWriteOk": values[12],
        "selfTestActive": values[13],
        "proximityReady": values[14],
        "proximityRaw": values[15],
        "maskWorn": values[16],
        "standby": values[17],
        "sliderReady": values[18],
        "sliderPosition": values[19],
        "time": {
            "epoch": values[20],
            "valid": values[21],
            "timezoneOffsetMinutes": values[22],
            "source": values[23],
        },
        "freeHeap": values[24],
        "moodBreathing": bool(values[25]) if len(values) > 25 else False,
    }


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--dependency-path",
        help="Optional directory containing the temporary bleak installation.",
    )
    parser.add_argument("--scan-seconds", type=float, default=12.0)
    parser.add_argument(
        "--wait-for-worn-seconds",
        type=float,
        default=0.0,
        help="Wait briefly for the proximity sensor to leave standby.",
    )
    parser.add_argument(
        "--write-mode",
        choices=("response", "no-response"),
        default="no-response",
        help="Choose which GATT write mode to verify.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.dependency_path:
        sys.path.insert(0, args.dependency_path)

    from bleak import BleakClient, BleakScanner

    async def smoke_test() -> None:
        print(f"[BLE-TEST] Scanning for {DEVICE_NAME}...")
        device = await BleakScanner.find_device_by_filter(
            lambda candidate, advertisement: (
                candidate.name == DEVICE_NAME
                or advertisement.local_name == DEVICE_NAME
                or SERVICE_UUID in [uuid.lower() for uuid in advertisement.service_uuids]
            ),
            timeout=args.scan_seconds,
        )
        if device is None:
            raise RuntimeError(f"{DEVICE_NAME} was not found")

        print(f"[BLE-TEST] Found {DEVICE_NAME}; connecting...")
        # Windows 會快取舊韌體的 GATT 清單；強制重新探索，否則可能只看到
        # Generic Access / Generic Attribute 而誤判 AuraWake 服務不存在。
        async with BleakClient(
            device,
            timeout=15.0,
            winrt={"use_cached_services": False},
        ) as client:
            if not client.is_connected:
                raise RuntimeError("BLE connection did not complete")
            service = client.services.get_service(SERVICE_UUID)
            if service is None:
                visible_services = ", ".join(
                    service.uuid for service in client.services.services.values()
                )
                raise RuntimeError(
                    "AuraWake service UUID is missing; Windows exposed: "
                    f"{visible_services or '(no services)'}"
                )
            if service.get_characteristic(COMMAND_UUID) is None:
                raise RuntimeError("AuraWake command characteristic is missing")
            if service.get_characteristic(STATE_UUID) is None:
                raise RuntimeError("AuraWake state characteristic is missing")

            write_response = args.write_mode == "response"
            print(f"[BLE-TEST] GATT write mode: {args.write_mode}")
            await asyncio.sleep(0.35)

            async def read_state() -> dict:
                return normalize_state(
                    json.loads(
                        (await client.read_gatt_char(STATE_UUID)).decode("utf-8")
                    )
                )

            async def wait_for_mode(expected: str, timeout: float = 2.0) -> tuple[dict, float]:
                started = time.perf_counter()
                deadline = started + timeout
                # 先留一個以上 LED 幀給 C3 處理寫入，再低頻確認，避免讀取塞滿 GATT。
                await asyncio.sleep(0.08)
                latest = await read_state()
                while latest["mode"] != expected and time.perf_counter() < deadline:
                    await asyncio.sleep(0.15)
                    latest = await read_state()
                elapsed_ms = (time.perf_counter() - started) * 1000
                if latest["mode"] != expected:
                    raise RuntimeError(
                        f"Mode {expected} was not confirmed after {elapsed_ms:.0f} ms: {latest}"
                    )
                return latest, elapsed_ms

            initial = await read_state()
            print(
                "[BLE-TEST] Initial state: "
                f"mode={initial['mode']}, brightness={initial['brightness']}%, "
                f"proximity={initial['proximityRaw']}, standby={initial['standby']}"
            )

            if initial["standby"] and args.wait_for_worn_seconds > 0:
                deadline = time.monotonic() + args.wait_for_worn_seconds
                while initial["standby"] and time.monotonic() < deadline:
                    await asyncio.sleep(0.25)
                    initial = await read_state()

            if initial["standby"]:
                raise RuntimeError(
                    "Lighting latency cannot be tested while the mask is in standby "
                    f"(proximity={initial['proximityRaw']}, worn={initial['maskWorn']})"
                )

            async def write_command(command: bytes | str) -> None:
                payload = command.encode("ascii") if isinstance(command, str) else command
                await client.write_gatt_char(
                    COMMAND_UUID, payload, response=write_response
                )
                # 與 Web App 相同：Windows 兩筆寫入之間保留短暫處理時間。
                await asyncio.sleep(0.04)

            try:
                await write_command(b"B:12")
                for expected_mode in ("mood", "eye", "wake"):
                    await write_command(f"M:{expected_mode}")
                    state, elapsed_ms = await wait_for_mode(expected_mode)
                    print(
                        f"[BLE-TEST] {expected_mode} confirmed in {elapsed_ms:.0f} ms"
                    )

                # 模擬網頁快速切色盤、色深與亮度；每一批設定以單一 C 指令原子套用。
                rapid_commands = (
                    f"C:13,20,{initial['eyeKelvin']},0,10,{initial['wakeMinutes']},"
                    f"{initial['wakeLapSeconds']},{initial['currentLimitMa']}",
                    f"C:13,80,{initial['eyeKelvin']},3,92,{initial['wakeMinutes']},"
                    f"{initial['wakeLapSeconds']},{initial['currentLimitMa']}",
                )
                for command in rapid_commands:
                    await write_command(command)
                deadline = time.perf_counter() + 2.0
                rapid_state = await read_state()
                while time.perf_counter() < deadline and (
                    rapid_state["moodPalette"] != 3
                    or rapid_state["moodShade"] != 92
                    or rapid_state["brightness"] != 80
                ):
                    await asyncio.sleep(0.15)
                    rapid_state = await read_state()
                if (
                    rapid_state["moodPalette"] != 3
                    or rapid_state["moodShade"] != 92
                    or rapid_state["brightness"] != 80
                ):
                    raise RuntimeError(f"Rapid setting mismatch: {rapid_state}")
                print(
                    "[BLE-TEST] Rapid palette/shade/brightness writes passed: "
                    "palette=3, shade=92, brightness=80%"
                )

                # 檢查修正後的亮度曲線：70% 必須明顯比 20% 使用更多 LED 電流。
                low_curve_command = (
                    f"C:13,20,{initial['eyeKelvin']},2,50,{initial['wakeMinutes']},"
                    f"{initial['wakeLapSeconds']},{initial['currentLimitMa']}"
                )
                for command in (b"M:mood", low_curve_command.encode("ascii")):
                    await write_command(command)
                # 等 150 ms 模式淡入完成，再量測穩定的 20% 電流，避免讀到過渡幀。
                await asyncio.sleep(0.25)
                deadline = time.perf_counter() + 3.0
                low_brightness_state = await read_state()
                while time.perf_counter() < deadline and (
                    low_brightness_state["mode"] != "mood"
                    or low_brightness_state["brightness"] != 20
                    or low_brightness_state["moodPalette"] != 2
                    or low_brightness_state["moodShade"] != 50
                    or low_brightness_state["estimatedCurrentMa"] <= 160
                ):
                    await asyncio.sleep(0.12)
                    low_brightness_state = await read_state()
                if (
                    low_brightness_state["mode"] != "mood"
                    or low_brightness_state["brightness"] != 20
                    or low_brightness_state["moodPalette"] != 2
                    or low_brightness_state["moodShade"] != 50
                    or low_brightness_state["estimatedCurrentMa"] <= 160
                ):
                    raise RuntimeError(
                        f"Low brightness state was not confirmed: {low_brightness_state}"
                    )
                high_curve_command = (
                    f"C:13,70,{initial['eyeKelvin']},2,50,{initial['wakeMinutes']},"
                    f"{initial['wakeLapSeconds']},{initial['currentLimitMa']}"
                )
                await write_command(high_curve_command)
                deadline = time.perf_counter() + 3.0
                high_brightness_state = await read_state()
                while time.perf_counter() < deadline and (
                    high_brightness_state["brightness"] != 70
                    or high_brightness_state["estimatedCurrentMa"]
                    <= low_brightness_state["estimatedCurrentMa"] + 200
                ):
                    await asyncio.sleep(0.12)
                    high_brightness_state = await read_state()
                if (
                    high_brightness_state["estimatedCurrentMa"]
                    <= low_brightness_state["estimatedCurrentMa"] + 200
                ):
                    raise RuntimeError(
                        "Brightness curve did not increase enough: "
                        f"20%={low_brightness_state['estimatedCurrentMa']}mA, "
                        f"70%={high_brightness_state['estimatedCurrentMa']}mA"
                    )
                print(
                    "[BLE-TEST] Brightness curve passed: "
                    f"20%={low_brightness_state['estimatedCurrentMa']}mA, "
                    f"70%={high_brightness_state['estimatedCurrentMa']}mA"
                )

                # 使用網站同樣的第九欄指令，確認實機輸出會隨呼吸改變。
                await write_command(
                    f"C:129,20,{initial['eyeKelvin']},2,50,"
                    f"{initial['wakeMinutes']},{initial['wakeLapSeconds']},1200,1"
                )
                await asyncio.sleep(0.3)
                breath_deadline = time.monotonic() + 3.0
                breathing_state = await read_state()
                while not breathing_state["moodBreathing"] and time.monotonic() < breath_deadline:
                    await asyncio.sleep(0.15)
                    breathing_state = await read_state()
                currents = []
                for _ in range(20):
                    breathing_state = await read_state()
                    if not breathing_state["moodBreathing"]:
                        raise RuntimeError("Breathing setting was not confirmed")
                    if not breathing_state["lastLedWriteOk"]:
                        raise RuntimeError("LED write failed during breathing")
                    currents.append(breathing_state["estimatedCurrentMa"])
                    await asyncio.sleep(0.22)
                if max(currents) - min(currents) < 50:
                    raise RuntimeError(f"Breathing output did not vary: {currents}")
                print(f"[BLE-TEST] Breathing output passed: {min(currents)}-{max(currents)}mA estimated")
                await write_command("A:steady")
                await write_command("B:70")
                await asyncio.sleep(0.3)
                steady_state = await read_state()
                steady_deadline = time.monotonic() + 3.0
                while steady_state["moodBreathing"] and time.monotonic() < steady_deadline:
                    await asyncio.sleep(0.15)
                    steady_state = await read_state()
                if steady_state["moodBreathing"]:
                    raise RuntimeError("Steady setting was not confirmed")

                epoch = int(time.time())
                await write_command(f"T:{epoch},480")
                # no-response 由 C3 的狀態回讀作應用層確認；Windows 偶爾會把
                # 最後一筆寫入延後，因此在合理期限內等待，而不是只讀一次舊狀態。
                deadline = time.perf_counter() + 2.3
                state = await read_state()
                while time.perf_counter() < deadline and (
                    not state["time"]["valid"]
                    or abs(state["time"]["epoch"] - epoch) > 5
                ):
                    await asyncio.sleep(0.12)
                    state = await read_state()
                if state["mode"] != "mood" or state["brightness"] != 70:
                    raise RuntimeError(f"State mismatch after writes: {state}")
                if not state["time"]["valid"] or abs(state["time"]["epoch"] - epoch) > 5:
                    raise RuntimeError(f"Time synchronization mismatch: {state['time']}")
                print(
                    "[BLE-TEST] Read/write/time checks passed: "
                    f"mode={state['mode']}, brightness={state['brightness']}%, "
                    f"stateBytes={len(json.dumps(state, ensure_ascii=False).encode('utf-8'))}"
                )
            finally:
                # 還原測試前的設定；藍牙斷線後韌體仍會依安全規則自動關燈。
                restore_commands = (
                    f"C:255,{initial['brightness']},{initial['eyeKelvin']},"
                    f"{initial['moodPalette']},{initial['moodShade']},"
                    f"{initial['wakeMinutes']},{initial['wakeLapSeconds']},"
                    f"{initial['currentLimitMa']},{int(initial['moodBreathing'])}",
                    "M:off",
                )
                for command in restore_commands:
                    await write_command(command)
                await asyncio.sleep(0.7)

        print("BLE_SMOKE_PASS")

    asyncio.run(smoke_test())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
