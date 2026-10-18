"""實機測試排程；使用即將開始與已進入最後五分鐘的起床時間。"""
import asyncio
import json
import sys
import time

sys.path.insert(0, sys.argv[1])
from bleak import BleakClient, BleakScanner

CMD = "7b8f0002-6f7a-4a20-9c4a-a7d231fa0001"
STATE = "7b8f0003-6f7a-4a20-9c4a-a7d231fa0001"

async def main():
    device = await BleakScanner.find_device_by_filter(
        lambda d, a: d.name == "AuraWake-C3" or a.local_name == "AuraWake-C3" or
        "7b8f0001-6f7a-4a20-9c4a-a7d231fa0001" in a.service_uuids, timeout=12)
    assert device, "找不到 C3"
    async with BleakClient(device, winrt={"use_cached_services": False}) as client:
        async def write(command):
            await client.write_gatt_char(CMD, command.encode(), response=True)
            await asyncio.sleep(.15)
        async def state():
            return json.loads((await client.read_gatt_char(STATE)).decode())["d"]
        initial = await state()
        assert initial[16], "需要紅外線確認配戴"
        try:
            now = int(time.time())
            await write(f"T:{now},480")
            await write("B:12")
            target = int(time.time()) + 1203
            await write(f"H:{target}")
            before = await state()
            assert before[0] == "off" and before[26] == target and not before[27], before
            await asyncio.sleep(4)
            started = await state()
            assert started[0] == "wake" and started[27] and started[5:7] == [15,15], started
            print("PASS: 提前20分鐘開始，固定15分鐘／每圈15秒")
            await client.disconnect()
            await asyncio.sleep(1)
            await client.connect()
            resumed = await state()
            assert resumed[0] == "wake" and resumed[27], resumed
            print("PASS: 斷線再連線仍繼續喚醒")
            await write("H:0")
            # 起床時間只剩兩分鐘：已超過15分鐘日出，應保持完整白天光。
            await write(f"H:{int(time.time())+120}")
            await asyncio.sleep(.9)
            final = await state()
            assert final[0] == "wake" and final[7] == 1 and final[12] and final[9] > 160, final
            await asyncio.sleep(1)
            assert (await state())[0] == "wake"
            print("PASS: 日出完成後保持亮燈，不自動關閉")
            await write("H:0")
            cancelled = await state()
            assert cancelled[0] == "off" and cancelled[26] == 0 and not cancelled[27], cancelled
            print("PASS: 取消排程並關燈")
        finally:
            await write("H:0")
            await write(f"B:{initial[1]}")
            await write(f"T:{int(time.time())},480")
    print("WAKE_SCHEDULE_PASS")

asyncio.run(main())
