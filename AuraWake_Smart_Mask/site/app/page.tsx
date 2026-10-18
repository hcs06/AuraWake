"use client";

import { useEffect, useId, useMemo, useRef, useState } from "react";

const SERVICE_UUID = "7b8f0001-6f7a-4a20-9c4a-a7d231fa0001";
const COMMAND_UUID = "7b8f0002-6f7a-4a20-9c4a-a7d231fa0001";
const STATE_UUID = "7b8f0003-6f7a-4a20-9c4a-a7d231fa0001";
const WRITE_PACING_MS = 35;
const FALLBACK_REFRESH_MS = 5000;
const READ_IDLE_GUARD_MS = 800;
const NOTIFICATION_SETTLE_MS = 90;
const CONTROL_FALLBACK_READ_MS = 700;
const CONTROL_SECOND_READ_MS = 1500;
const CONTROL_TIMEOUT_MS = 2300;
const CONTROL_NOTIFICATION_POLL_MS = 50;

type Mode = "wake" | "eye" | "mood" | "off";
type ConnectionStatus = "idle" | "connecting" | "connected" | "unsupported";

type DeviceState = {
  ok?: boolean;
  mode: Mode;
  brightness: number;
  eyeKelvin: number;
  moodPalette: number;
  moodShade: number;
  moodBreathing: boolean;
  wakeAlarmEpoch: number;
  wakeAlarmRunning: boolean;
  wakeMinutes: number;
  wakeLapSeconds: number;
  wakeProgress: number;
  currentLimitMa: number;
  estimatedCurrentMa: number;
  powerScalePercent: number;
  ledReady: boolean;
  lastLedWriteOk: boolean;
  selfTestActive: boolean;
  freeHeap: number;
  proximityReady: boolean;
  proximityRaw: number;
  maskWorn: boolean;
  standby: boolean;
  sliderReady: boolean;
  sliderPosition: number;
  time: {
    epoch: number;
    valid: boolean;
    timezoneOffsetMinutes: number;
    source: string;
  };
};

type BleCharacteristic = {
  properties?: {
    writeWithoutResponse?: boolean;
    write?: boolean;
    notify?: boolean;
    indicate?: boolean;
  };
  value?: DataView | null;
  readValue: () => Promise<DataView>;
  writeValue?: (value: Uint8Array<ArrayBuffer>) => Promise<void>;
  writeValueWithResponse?: (value: Uint8Array<ArrayBuffer>) => Promise<void>;
  writeValueWithoutResponse?: (value: Uint8Array<ArrayBuffer>) => Promise<void>;
  startNotifications?: () => Promise<BleCharacteristic>;
  stopNotifications?: () => Promise<BleCharacteristic>;
  addEventListener?: (type: "characteristicvaluechanged", listener: (event: Event) => void) => void;
  removeEventListener?: (type: "characteristicvaluechanged", listener: (event: Event) => void) => void;
};

type BleService = {
  getCharacteristic: (uuid: string) => Promise<BleCharacteristic>;
};

type BleServer = {
  getPrimaryService: (uuid: string) => Promise<BleService>;
};

type BleDevice = {
  name?: string;
  gatt?: {
    connected: boolean;
    connect: () => Promise<BleServer>;
    disconnect: () => void;
  };
  addEventListener: (type: "gattserverdisconnected", listener: (event: Event) => void) => void;
  removeEventListener: (type: "gattserverdisconnected", listener: (event: Event) => void) => void;
};

type SettingKey =
  | "brightness"
  | "eyeKelvin"
  | "moodPalette"
  | "moodShade"
  | "moodBreathing"
  | "wakeMinutes"
  | "wakeLapSeconds"
  | "currentLimitMa";

type SettingsPatch = Partial<Pick<DeviceState, SettingKey>>;

type BleOperationPriority = "write" | "read";
type BleOperationTag = "settings" | "mode" | "control" | "state-read";

type BleQueuedOperation = {
  generation: number;
  tag: BleOperationTag;
  execute: (generation: number) => Promise<unknown>;
  resolve: (value: unknown) => void;
  reject: (error: unknown) => void;
};

type BleOperationScheduler = {
  running: boolean;
  activePriority: BleOperationPriority | null;
  writes: BleQueuedOperation[];
  reads: BleQueuedOperation[];
};

type CachedNotification = {
  generation: number;
  receivedAt: number;
  modeSequence: number;
  settingsSequence: number;
  controlToken: number;
  state: DeviceState;
};

type PendingModeExpectation = {
  generation: number;
  sequence: number;
  value: Mode;
};

type PendingSettingsExpectation = {
  generation: number;
  sequence: number;
  values: SettingsPatch;
};

function createBleOperationScheduler(): BleOperationScheduler {
  return { running: false, activePriority: null, writes: [], reads: [] };
}

const MODE_BRIGHTNESS_LIMITS: Record<Mode, number> = {
  wake: 100,
  eye: 45,
  mood: 80,
  off: 100,
};

const SETTING_BITS: Record<SettingKey, number> = {
  brightness: 1,
  eyeKelvin: 2,
  moodPalette: 4,
  moodShade: 8,
  wakeMinutes: 16,
  wakeLapSeconds: 32,
  currentLimitMa: 64,
  moodBreathing: 128,
};

type BluetoothNavigator = Navigator & {
  bluetooth?: {
    requestDevice: (options: {
      filters: Array<{ namePrefix: string }>;
      optionalServices: string[];
    }) => Promise<BleDevice>;
  };
};

const defaultState: DeviceState = {
  mode: "off",
  brightness: 35,
  eyeKelvin: 3200,
  moodPalette: 2,
  moodShade: 50,
  moodBreathing: false,
  wakeAlarmEpoch: 0,
  wakeAlarmRunning: false,
  wakeMinutes: 15,
  wakeLapSeconds: 15,
  wakeProgress: 0,
  currentLimitMa: 1200,
  estimatedCurrentMa: 0,
  powerScalePercent: 100,
  ledReady: false,
  lastLedWriteOk: true,
  selfTestActive: false,
  freeHeap: 0,
  proximityReady: false,
  proximityRaw: 0,
  maskWorn: false,
  standby: true,
  sliderReady: false,
  sliderPosition: -1,
  time: {
    epoch: 0,
    valid: false,
    timezoneOffsetMinutes: 480,
    source: "尚未同步",
  },
};

const modeDetails: Array<{ id: Mode; icon: string; title: string; caption: string }> = [
  { id: "wake", icon: "☀", title: "自然喚醒", caption: "循環漸亮" },
  { id: "eye", icon: "◐", title: "舒適護眼", caption: "柔和暖光" },
  { id: "mood", icon: "✦", title: "心情光線", caption: "四色情境" },
  { id: "off", icon: "○", title: "關閉燈光", caption: "保留連線" },
];

const palettes = [
  { name: "靜謐藍", color: "#4d79ff" },
  { name: "森霧綠", color: "#45b88a" },
  { name: "夕陽橘", color: "#ffab4d" },
  { name: "冷灰白", color: "#d9e1e8" },
];

function formatClock(date: Date) {
  return new Intl.DateTimeFormat("zh-TW", {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  }).format(date);
}

function friendlyBleError(error: unknown) {
  if (error instanceof DOMException && error.name === "NotFoundError") {
    return "未選擇裝置，連線已取消。";
  }
  if (error instanceof Error) return error.message;
  return "藍牙連線失敗，請確認 ESP32-C3 已開機並靠近手機。";
}

function sleep(ms: number) {
  return new Promise<void>((resolve) => window.setTimeout(resolve, ms));
}

function timestampMs() {
  return Date.now();
}

function decodeBleState(value: DataView): DeviceState {
  const bytes = new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
  const text = new TextDecoder().decode(bytes).replace(/\0+$/, "");
  const payload = JSON.parse(text) as { v?: number; d?: unknown[] } | Partial<DeviceState>;

  let decoded: Partial<DeviceState>;
  if ("d" in payload && Array.isArray(payload.d)) {
    if (payload.v !== 1 || payload.d.length < 25) {
      throw new Error("C3 狀態封包版本不相容");
    }
    const d = payload.d;
    decoded = {
      mode: d[0] as Mode,
      brightness: Number(d[1]),
      eyeKelvin: Number(d[2]),
      moodPalette: Number(d[3]),
      moodShade: Number(d[4]),
      wakeMinutes: Number(d[5]),
      wakeLapSeconds: Number(d[6]),
      wakeProgress: Number(d[7]),
      currentLimitMa: Number(d[8]),
      estimatedCurrentMa: Number(d[9]),
      powerScalePercent: Number(d[10]),
      ledReady: Boolean(d[11]),
      lastLedWriteOk: Boolean(d[12]),
      selfTestActive: Boolean(d[13]),
      proximityReady: Boolean(d[14]),
      proximityRaw: Number(d[15]),
      maskWorn: Boolean(d[16]),
      standby: Boolean(d[17]),
      sliderReady: Boolean(d[18]),
      sliderPosition: Number(d[19]),
      time: {
        epoch: Number(d[20]),
        valid: Boolean(d[21]),
        timezoneOffsetMinutes: Number(d[22]),
        source: String(d[23] ?? "尚未同步"),
      },
      freeHeap: Number(d[24]),
      moodBreathing: Boolean(d[25] ?? false),
      wakeAlarmEpoch: Number(d[26] ?? 0),
      wakeAlarmRunning: Boolean(d[27] ?? false),
    };
  } else {
    decoded = payload as Partial<DeviceState>;
  }

  return {
    ...defaultState,
    ...decoded,
    time: { ...defaultState.time, ...(decoded.time ?? {}) },
  };
}

export default function Home() {
  const [deviceState, setDeviceState] = useState(defaultState);
  const [status, setStatus] = useState<ConnectionStatus>("idle");
  const [deviceName, setDeviceName] = useState("AuraWake-C3");
  const [notice, setNotice] = useState("請先連線智慧眼罩");
  const [now, setNow] = useState(() => new Date());
  const [wakeTime, setWakeTime] = useState("07:00");
  const [activeTab, setActiveTab] = useState<"wake" | "sleep">("wake");
  const pageSwipeStart = useRef<{ x: number; y: number } | null>(null);
  useEffect(() => {
    if (deviceState.mode === "wake") setActiveTab("wake");
    else if (deviceState.mode === "eye" || deviceState.mode === "mood") setActiveTab("sleep");
    // 關燈不切換分頁，也不代表取消定時喚醒。
  }, [deviceState.mode, deviceState.wakeAlarmRunning]);
  const [clockAnchor, setClockAnchor] = useState({ epoch: 0, receivedAt: 0 });
  const deviceStateRef = useRef<DeviceState>(defaultState);
  const deviceRef = useRef<BleDevice | null>(null);
  const commandRef = useRef<BleCharacteristic | null>(null);
  const stateCharacteristicRef = useRef<BleCharacteristic | null>(null);
  const disconnectListenerRef = useRef<((event: Event) => void) | null>(null);
  const bleSchedulerRef = useRef<BleOperationScheduler>(createBleOperationScheduler());
  const connectionGeneration = useRef(0);
  const controlRunToken = useRef(0);
  const controlBusy = useRef(false);
  const modeDrainToken = useRef(0);
  const modeRequestSequence = useRef(0);
  const modeSendRunning = useRef(false);
  const pendingMode = useRef<Mode | null>(null);
  const settingsDrainToken = useRef(0);
  const settingsRequestSequence = useRef(0);
  const settingsSendRunning = useRef(false);
  const pendingSettings = useRef<SettingsPatch>({});
  const stateNotificationListenerRef = useRef<((event: Event) => void) | null>(null);
  const notificationsActiveRef = useRef(false);
  const cachedNotificationRef = useRef<CachedNotification | null>(null);
  const pendingModeExpectationRef = useRef<PendingModeExpectation | null>(null);
  const pendingSettingsExpectationRef = useRef<PendingSettingsExpectation | null>(null);
  const notificationReconcileTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const lastInteractionAtRef = useRef(0);
  const refreshInProgress = useRef(false);

  function detachStateNotifications() {
    const characteristic = stateCharacteristicRef.current;
    const listener = stateNotificationListenerRef.current;
    if (characteristic && listener && characteristic.removeEventListener) {
      characteristic.removeEventListener("characteristicvaluechanged", listener);
    }
    if (notificationsActiveRef.current && characteristic?.stopNotifications) {
      void characteristic.stopNotifications().catch(() => undefined);
    }
    stateNotificationListenerRef.current = null;
    notificationsActiveRef.current = false;
  }

  useEffect(() => {
    const capabilityCheck = window.setTimeout(() => {
      const bluetooth = (navigator as BluetoothNavigator).bluetooth;
      if (!bluetooth || !window.isSecureContext) {
        setStatus("unsupported");
        setNotice("請使用 Android Chrome 並透過 HTTPS 開啟此頁");
      }
    }, 0);
    const clock = window.setInterval(() => setNow(new Date()), 1000);
    return () => {
      window.clearTimeout(capabilityCheck);
      window.clearInterval(clock);
      if (notificationReconcileTimerRef.current) {
        window.clearTimeout(notificationReconcileTimerRef.current);
        notificationReconcileTimerRef.current = null;
      }
      detachStateNotifications();
      const device = deviceRef.current;
      const listener = disconnectListenerRef.current;
      if (device && listener) device.removeEventListener("gattserverdisconnected", listener);
    };
  }, []);

  function applyRealState(next: DeviceState) {
    deviceStateRef.current = next;
    setDeviceState(next);
    if (next.time.valid) setClockAnchor({ epoch: next.time.epoch, receivedAt: timestampMs() });
  }

  function applyOptimisticState(patch: Partial<DeviceState>) {
    const next = { ...deviceStateRef.current, ...patch };
    deviceStateRef.current = next;
    setDeviceState(next);
  }

  function bleIsConnected() {
    return Boolean(
      deviceRef.current?.gatt?.connected &&
      commandRef.current &&
      stateCharacteristicRef.current,
    );
  }

  function lightingReady(state = deviceStateRef.current) {
    return Boolean(state.proximityReady && state.maskWorn && !state.standby);
  }

  function controlsIdle() {
    return !controlBusy.current &&
      !modeSendRunning.current && pendingMode.current === null &&
      !settingsSendRunning.current &&
      Object.keys(pendingSettings.current).length === 0;
  }

  function cancelNotificationReconcile() {
    if (!notificationReconcileTimerRef.current) return;
    window.clearTimeout(notificationReconcileTimerRef.current);
    notificationReconcileTimerRef.current = null;
  }

  function markInteraction() {
    lastInteractionAtRef.current = timestampMs();
    cancelNotificationReconcile();
  }

  function scheduleNotificationReconcile(delayMs: number) {
    cancelNotificationReconcile();
    notificationReconcileTimerRef.current = window.setTimeout(() => {
      notificationReconcileTimerRef.current = null;
      tryApplyCachedNotification();
    }, Math.max(0, delayMs));
  }

  function settingsMatch(latest: DeviceState, requested: SettingsPatch) {
    return (Object.keys(requested) as SettingKey[])
      .every((key) => Number(latest[key]) === Number(requested[key]));
  }

  function tryApplyCachedNotification() {
    const cached = cachedNotificationRef.current;
    if (!cached || cached.generation !== connectionGeneration.current) return false;

    const latest = cached.state;
    const safetyState = !latest.proximityReady || !latest.maskWorn || latest.standby;
    if (!safetyState) {
      if (cached.modeSequence !== modeRequestSequence.current ||
          cached.settingsSequence !== settingsRequestSequence.current ||
          cached.controlToken !== controlRunToken.current) return false;
      if (cached.receivedAt < lastInteractionAtRef.current || !controlsIdle()) return false;
      const expectedMode = pendingModeExpectationRef.current;
      if (expectedMode && expectedMode.generation === cached.generation &&
          expectedMode.sequence === modeRequestSequence.current &&
          latest.mode !== expectedMode.value) return false;
      const expectedSettings = pendingSettingsExpectationRef.current;
      if (expectedSettings && expectedSettings.generation === cached.generation &&
          expectedSettings.sequence === settingsRequestSequence.current &&
          !settingsMatch(latest, expectedSettings.values)) return false;
      const settleRemaining = NOTIFICATION_SETTLE_MS -
        (timestampMs() - lastInteractionAtRef.current);
      if (settleRemaining > 0) {
        scheduleNotificationReconcile(settleRemaining);
        return false;
      }
      pendingModeExpectationRef.current = null;
      pendingSettingsExpectationRef.current = null;
    } else {
      // 配戴安全狀態永遠優先，不讓任何 optimistic 顯示蓋過待機／未配戴。
      pendingModeExpectationRef.current = null;
      pendingSettingsExpectationRef.current = null;
    }

    applyRealState(latest);
    updateReadyNotice(latest);
    return true;
  }

  async function subscribeToStateNotifications(
    characteristic: BleCharacteristic,
    generation: number,
  ) {
    if (!(characteristic.properties?.notify || characteristic.properties?.indicate) ||
        !characteristic.startNotifications || !characteristic.addEventListener) {
      return false;
    }

    const listener = (event: Event) => {
      if (generation !== connectionGeneration.current ||
          characteristic !== stateCharacteristicRef.current) return;
      const target = event.target as BleCharacteristic | null;
      const value = target?.value ?? characteristic.value;
      if (!value) return;
      try {
        cachedNotificationRef.current = {
          generation,
          receivedAt: timestampMs(),
          modeSequence: modeRequestSequence.current,
          settingsSequence: settingsRequestSequence.current,
          controlToken: controlRunToken.current,
          state: decodeBleState(value),
        };
        tryApplyCachedNotification();
      } catch (error) {
        if (generation === connectionGeneration.current) {
          setNotice(`藍牙狀態通知格式錯誤：${friendlyBleError(error)}`);
        }
      }
    };

    stateNotificationListenerRef.current = listener;
    characteristic.addEventListener("characteristicvaluechanged", listener);
    try {
      await characteristic.startNotifications();
      requireCurrentConnection(generation);
      notificationsActiveRef.current = true;
      return true;
    } catch {
      characteristic.removeEventListener?.("characteristicvaluechanged", listener);
      if (stateNotificationListenerRef.current === listener) {
        stateNotificationListenerRef.current = null;
      }
      notificationsActiveRef.current = false;
      return false;
    }
  }

  function updateReadyNotice(state = deviceStateRef.current) {
    if (!bleIsConnected()) {
      setNotice("請先連線 AuraWake-C3");
    } else if (!state.proximityReady) {
      setNotice("紅外線感測器未就緒，為了安全已停用燈光控制");
    } else if (!lightingReady(state)) {
      setNotice(`眼罩目前在待機（紅外線值 ${state.proximityRaw}），戴上後才會開放燈光控制`);
    } else if (state.powerScalePercent < 100) {
      setNotice(`眼罩已連線；LED 已依 ${state.currentLimitMa} mA 安全上限重新映射，亮度滑桿全段仍有效`);
    } else {
      setNotice(`紅外線已確認配戴（數值 ${state.proximityRaw}），現在可以控制燈光`);
    }
  }

  function invalidateBleSession() {
    const oldDevice = deviceRef.current;
    const oldListener = disconnectListenerRef.current;
    if (oldDevice && oldListener) {
      oldDevice.removeEventListener("gattserverdisconnected", oldListener);
    }
    detachStateNotifications();
    cancelNotificationReconcile();
    connectionGeneration.current += 1;
    const cancelled = new Error("藍牙連線已更新，舊指令已取消");
    const oldScheduler = bleSchedulerRef.current;
    oldScheduler.writes.splice(0).forEach((task) => task.reject(cancelled));
    oldScheduler.reads.splice(0).forEach((task) => task.reject(cancelled));
    bleSchedulerRef.current = createBleOperationScheduler();
    pendingMode.current = null;
    modeDrainToken.current += 1;
    modeSendRunning.current = false;
    modeRequestSequence.current += 1;
    pendingSettings.current = {};
    settingsDrainToken.current += 1;
    settingsSendRunning.current = false;
    settingsRequestSequence.current += 1;
    controlRunToken.current += 1;
    controlBusy.current = false;
    refreshInProgress.current = false;
    cachedNotificationRef.current = null;
    pendingModeExpectationRef.current = null;
    pendingSettingsExpectationRef.current = null;
    lastInteractionAtRef.current = 0;
    commandRef.current = null;
    stateCharacteristicRef.current = null;
    deviceRef.current = null;
    disconnectListenerRef.current = null;
    return connectionGeneration.current;
  }

  function requireCurrentConnection(generation: number) {
    if (generation !== connectionGeneration.current) {
      throw new Error("藍牙連線已更新，舊指令已取消");
    }
    if (!bleIsConnected()) throw new Error("藍牙尚未連線");
  }

  async function drainBleOperations(scheduler: BleOperationScheduler) {
    if (scheduler.running) return;
    scheduler.running = true;
    try {
      while (scheduler.writes.length > 0 || scheduler.reads.length > 0) {
        const priority: BleOperationPriority = scheduler.writes.length > 0 ? "write" : "read";
        const task = priority === "write" ? scheduler.writes.shift() : scheduler.reads.shift();
        if (!task) continue;
        scheduler.activePriority = priority;
        try {
          requireCurrentConnection(task.generation);
          task.resolve(await task.execute(task.generation));
        } catch (error) {
          task.reject(error);
        } finally {
          scheduler.activePriority = null;
        }
      }
    } finally {
      scheduler.running = false;
      scheduler.activePriority = null;
      if (scheduler.writes.length > 0 || scheduler.reads.length > 0) {
        void drainBleOperations(scheduler);
      }
    }
  }

  function queueBleOperation<T>(
    operation: (generation: number) => Promise<T>,
    priority: BleOperationPriority,
    tag: BleOperationTag,
    urgent = false,
  ) {
    const generation = connectionGeneration.current;
    const scheduler = bleSchedulerRef.current;
    return new Promise<T>((resolve, reject) => {
      const task: BleQueuedOperation = {
        generation,
        tag,
        execute: operation,
        resolve: (value) => resolve(value as T),
        reject: (error) => reject(error),
      };
      const queue = priority === "write" ? scheduler.writes : scheduler.reads;
      if (urgent) queue.unshift(task); else queue.push(task);
      void drainBleOperations(scheduler);
    });
  }

  function queueBleWrite<T>(
    operation: (generation: number) => Promise<T>,
    tag: Exclude<BleOperationTag, "state-read">,
    urgent = false,
  ) {
    return queueBleOperation(operation, "write", tag, urgent);
  }

  function queueBleRead<T>(operation: (generation: number) => Promise<T>) {
    return queueBleOperation(operation, "read", "state-read");
  }

  async function readBleStateDirect(generation: number) {
    requireCurrentConnection(generation);
    const characteristic = stateCharacteristicRef.current;
    if (!characteristic) throw new Error("尚未建立狀態通道");
    const value = await characteristic.readValue();
    requireCurrentConnection(generation);
    return decodeBleState(value);
  }

  async function writeBleCommandDirect(
    command: string,
    generation: number,
  ) {
    requireCurrentConnection(generation);
    const characteristic = commandRef.current;
    if (!characteristic) throw new Error("尚未建立控制通道");
    const bytes = new TextEncoder().encode(command) as Uint8Array<ArrayBuffer>;
    if (bytes.length > 63) throw new Error("藍牙指令過長");
    // 這塊 ESP32-C3 在 Windows 實測 write-with-response 會回報成功，卻可能沒有
    // 進入 onWrite；no-response 配合狀態通知確認，三種模式皆可在約 110 ms 生效。
    if (characteristic.properties?.writeWithoutResponse && characteristic.writeValueWithoutResponse) {
      await characteristic.writeValueWithoutResponse(bytes);
    } else if (characteristic.properties?.write && characteristic.writeValueWithResponse) {
      await characteristic.writeValueWithResponse(bytes);
    } else if (characteristic.writeValue) {
      await characteristic.writeValue(bytes);
    } else {
      throw new Error("此裝置沒有可用的藍牙寫入方式");
    }
    await sleep(WRITE_PACING_MS);
    requireCurrentConnection(generation);
  }

  function requireLightingReady() {
    if (!bleIsConnected()) {
      setNotice("請先按「連線眼罩」");
      return false;
    }
    const state = deviceStateRef.current;
    if (!lightingReady(state)) {
      setNotice(state.proximityReady
        ? "眼罩目前在待機：請先戴上眼罩，或測試時遮住紅外線感測面約 1 秒"
        : "紅外線感測器未就緒，燈光控制已停用");
      return false;
    }
    return true;
  }

  function buildSettingsCommand(patch: SettingsPatch) {
    const keys = Object.keys(patch) as SettingKey[];
    const fieldMask = keys.reduce((mask, key) => mask | SETTING_BITS[key], 0);
    if (!fieldMask) throw new Error("沒有可傳送的設定欄位");
    const merged = { ...deviceStateRef.current, ...patch };
    return `C:${fieldMask},${merged.brightness},${merged.eyeKelvin},${merged.moodPalette},${merged.moodShade},${merged.wakeMinutes},${merged.wakeLapSeconds},${merged.currentLimitMa},${merged.moodBreathing ? 1 : 0}`;
  }

  async function drainSettingsChanges() {
    if (settingsSendRunning.current) return;
    settingsSendRunning.current = true;
    const runToken = ++settingsDrainToken.current;
    const generation = connectionGeneration.current;
    try {
      while (runToken === settingsDrainToken.current &&
             generation === connectionGeneration.current &&
             Object.keys(pendingSettings.current).length > 0) {
        const batch = pendingSettings.current;
        pendingSettings.current = {};
        try {
          const command = buildSettingsCommand(batch);
          await queueBleWrite(
            (currentGeneration) =>
              writeBleCommandDirect(command, currentGeneration),
            "settings",
          );
        } catch (error) {
          if (runToken === settingsDrainToken.current && generation === connectionGeneration.current) {
            setNotice(`設定失敗：${friendlyBleError(error)}`);
          }
        }
      }
    } finally {
      if (runToken === settingsDrainToken.current) {
        settingsSendRunning.current = false;
        tryApplyCachedNotification();
      }
    }
  }

  function queueSettings(values: SettingsPatch) {
    if (!requireLightingReady()) return;
    markInteraction();
    const normalized = { ...values };
    if (typeof normalized.brightness === "number") {
      normalized.brightness = Math.min(
        MODE_BRIGHTNESS_LIMITS[deviceStateRef.current.mode],
        Math.max(7, normalized.brightness),
      );
    }
    pendingSettings.current = { ...pendingSettings.current, ...normalized };
    settingsRequestSequence.current += 1;
    const previousExpectation = pendingSettingsExpectationRef.current;
    pendingSettingsExpectationRef.current = {
      generation: connectionGeneration.current,
      sequence: settingsRequestSequence.current,
      values: {
        ...(previousExpectation?.generation === connectionGeneration.current
          ? previousExpectation.values
          : {}),
        ...normalized,
      },
    };
    applyOptimisticState(normalized);
    // 立即送出第一筆；傳送中的新值只保留最後一筆，下一個 35 ms 時槽接著送。
    // 這讓拖曳時 LED 會持續跟手，同時不會把每個滑桿事件塞進 BLE 佇列。
    void drainSettingsChanges();
  }

  function cancelPendingSettingsForOff() {
    pendingSettings.current = {};
    pendingSettingsExpectationRef.current = null;
    settingsRequestSequence.current += 1;
    settingsDrainToken.current += 1;
    settingsSendRunning.current = false;

    const scheduler = bleSchedulerRef.current;
    const cancelled = new Error("關燈指令已取消尚未送出的設定");
    const retainedWrites: BleQueuedOperation[] = [];
    scheduler.writes.splice(0).forEach((task) => {
      if (task.tag === "settings") task.reject(cancelled);
      else retainedWrites.push(task);
    });
    scheduler.writes.push(...retainedWrites);
  }

  async function drainModeChanges() {
    if (modeSendRunning.current) return;
    modeSendRunning.current = true;
    const runToken = ++modeDrainToken.current;
    const generation = connectionGeneration.current;
    try {
      while (runToken === modeDrainToken.current &&
             generation === connectionGeneration.current &&
             pendingMode.current !== null) {
        const requestedMode = pendingMode.current;
        pendingMode.current = null;
        try {
          await queueBleWrite(
            (currentGeneration) =>
              writeBleCommandDirect(`M:${requestedMode}`, currentGeneration),
            "mode",
            requestedMode === "off",
          );
        } catch (error) {
          if (runToken === modeDrainToken.current && generation === connectionGeneration.current) {
            setNotice(`切換失敗：${friendlyBleError(error)}`);
          }
        }
      }
    } finally {
      if (runToken === modeDrainToken.current) {
        modeSendRunning.current = false;
        tryApplyCachedNotification();
      }
    }
  }

  function selectMode(mode: Mode) {
    if (!bleIsConnected()) {
      setNotice("請先按「連線眼罩」");
      return;
    }
    if (mode !== "off" && !requireLightingReady()) return;
    if (mode === "off") cancelPendingSettingsForOff();
    markInteraction();
    modeRequestSequence.current += 1;
    pendingMode.current = mode;
    pendingModeExpectationRef.current = {
      generation: connectionGeneration.current,
      sequence: modeRequestSequence.current,
      value: mode,
    };
    applyOptimisticState({ mode, selfTestActive: false });
    setNotice("正在傳送模式指令…");
    void drainModeChanges();
  }

  async function waitForState(
    generation: number,
    predicate: (state: DeviceState) => boolean,
    needsWornMask: boolean,
    requestedAt: number,
  ) {
    let firstFallbackReadDone = false;
    let secondFallbackReadDone = false;
    while (timestampMs() - requestedAt < CONTROL_TIMEOUT_MS) {
      requireCurrentConnection(generation);
      const notification = cachedNotificationRef.current;
      if (notification && notification.generation === generation &&
          notification.receivedAt >= requestedAt) {
        if (needsWornMask && notification.state.standby) {
          throw new Error("眼罩目前在待機，請先讓紅外線感測器確認已戴上");
        }
        if (predicate(notification.state)) return notification.state;
      }

      const elapsed = timestampMs() - requestedAt;
      const shouldRead = (!firstFallbackReadDone && elapsed >= CONTROL_FALLBACK_READ_MS) ||
        (!secondFallbackReadDone && elapsed >= CONTROL_SECOND_READ_MS);
      if (shouldRead) {
        if (!firstFallbackReadDone) {
          firstFallbackReadDone = true;
        } else {
          secondFallbackReadDone = true;
        }
        const latest = await queueBleRead((currentGeneration) =>
          readBleStateDirect(currentGeneration));
        if (needsWornMask && latest.standby) {
          throw new Error("眼罩目前在待機，請先讓紅外線感測器確認已戴上");
        }
        if (predicate(latest)) return latest;
      }
      await sleep(CONTROL_NOTIFICATION_POLL_MS);
    }
    throw new Error("ESP32-C3 沒有在時間內確認這個指令");
  }

  async function runConfirmedControl(
    command: string,
    predicate: (state: DeviceState) => boolean,
    successText: string,
    needsWornMask = false,
  ) {
    if (!bleIsConnected()) {
      setNotice("請先按「連線眼罩」");
      return;
    }
    if (needsWornMask && !requireLightingReady()) return;
    if (controlBusy.current) {
      setNotice("正在處理上一個藍牙指令，請稍候");
      return;
    }
    markInteraction();
    controlBusy.current = true;
    const runToken = ++controlRunToken.current;
    const generation = connectionGeneration.current;
    const requestedAt = lastInteractionAtRef.current;
    setNotice("正在等待 AuraWake-C3 確認指令…");
    try {
      await queueBleWrite(
        (currentGeneration) =>
          writeBleCommandDirect(command, currentGeneration),
        "control",
      );
      // 先等待狀態通知；只有長時間沒收到通知時才做兩次低頻讀取。
      const latest = await waitForState(
        generation,
        predicate,
        needsWornMask,
        requestedAt,
      );
      if (runToken === controlRunToken.current && generation === connectionGeneration.current) {
        applyRealState(latest);
        setNotice(successText);
        return true;
      }
    } catch (error) {
      if (runToken === controlRunToken.current && generation === connectionGeneration.current) {
        setNotice(friendlyBleError(error));
      }
    } finally {
      if (runToken === controlRunToken.current) {
        controlBusy.current = false;
        tryApplyCachedNotification();
      }
    }
  }

  async function refreshState() {
    const scheduler = bleSchedulerRef.current;
    if (!bleIsConnected() || refreshInProgress.current || !controlsIdle() ||
        timestampMs() - lastInteractionAtRef.current < READ_IDLE_GUARD_MS ||
        scheduler.activePriority === "write" || scheduler.writes.length > 0) return;
    const generation = connectionGeneration.current;
    const requestedModeSequence = modeRequestSequence.current;
    const requestedSettingsSequence = settingsRequestSequence.current;
    refreshInProgress.current = true;
    try {
      const latest = await queueBleRead((currentGeneration) =>
        readBleStateDirect(currentGeneration));
      if (generation === connectionGeneration.current &&
          requestedModeSequence === modeRequestSequence.current &&
          requestedSettingsSequence === settingsRequestSequence.current && controlsIdle() &&
          timestampMs() - lastInteractionAtRef.current >= READ_IDLE_GUARD_MS) {
        // 五秒保底讀取是權威狀態；即使先前通知遺失，也不再保留舊 optimistic 值。
        pendingModeExpectationRef.current = null;
        pendingSettingsExpectationRef.current = null;
        cachedNotificationRef.current = null;
        applyRealState(latest);
        updateReadyNotice(latest);
      }
    } catch (error) {
      if (generation === connectionGeneration.current) {
        setNotice(`讀取狀態失敗：${friendlyBleError(error)}`);
      }
    } finally {
      if (generation === connectionGeneration.current) refreshInProgress.current = false;
    }
  }

  useEffect(() => {
    if (status !== "connected") return;
    const timer = window.setInterval(() => void refreshState(), FALLBACK_REFRESH_MS);
    return () => window.clearInterval(timer);
  }, [status]); // eslint-disable-line react-hooks/exhaustive-deps -- refreshState reads current refs; interval lifetime follows connection status.

  function disconnect() {
    const device = deviceRef.current;
    invalidateBleSession();
    device?.gatt?.disconnect();
    setStatus("idle");
    setNotice("藍牙已中斷，可重新連線");
  }

  const connect = async () => {
    if (status === "connected") {
      disconnect();
      return;
    }

    const bluetooth = (navigator as BluetoothNavigator).bluetooth;
    if (!bluetooth || !window.isSecureContext) {
      setStatus("unsupported");
      setNotice("此瀏覽器無法使用 Web Bluetooth，請改用 Android Chrome");
      return;
    }

    const previousDevice = deviceRef.current;
    const previousListener = disconnectListenerRef.current;
    if (previousDevice && previousListener) {
      previousDevice.removeEventListener("gattserverdisconnected", previousListener);
    }
    const generation = invalidateBleSession();
    try {
      setStatus("connecting");
      setNotice("請在清單中選擇 AuraWake-C3");
      const device = await bluetooth.requestDevice({
        filters: [{ namePrefix: "AuraWake" }],
        optionalServices: [SERVICE_UUID],
      });
      if (generation !== connectionGeneration.current) throw new Error("藍牙連線已取消");
      const disconnectListener = () => {
        if (generation !== connectionGeneration.current || device !== deviceRef.current) return;
        if (device.gatt?.connected) return;
        invalidateBleSession();
        setStatus("idle");
        setNotice("藍牙已中斷，可重新連線");
      };
      deviceRef.current = device;
      disconnectListenerRef.current = disconnectListener;
      device.addEventListener("gattserverdisconnected", disconnectListener);
      const server = await device.gatt?.connect();
      if (!server) throw new Error("無法建立 GATT 連線");
      if (generation !== connectionGeneration.current) throw new Error("藍牙連線已取消");
      const service = await server.getPrimaryService(SERVICE_UUID);
      const commandCharacteristic = await service.getCharacteristic(COMMAND_UUID);
      const stateCharacteristic = await service.getCharacteristic(STATE_UUID);
      if (generation !== connectionGeneration.current || !device.gatt?.connected) {
        throw new Error("藍牙連線已取消");
      }
      commandRef.current = commandCharacteristic;
      stateCharacteristicRef.current = stateCharacteristic;
      setDeviceName(device.name || "AuraWake-C3");
      await subscribeToStateNotifications(stateCharacteristic, generation);
      if (generation !== connectionGeneration.current) throw new Error("藍牙連線已取消");
      const latest = await queueBleRead((currentGeneration) =>
        readBleStateDirect(currentGeneration));
      applyRealState(latest);
      setStatus("connected");
      updateReadyNotice(latest);
    } catch (error) {
      if (generation !== connectionGeneration.current) return;
      invalidateBleSession();
      setNotice(friendlyBleError(error));
      setStatus("idle");
    }
  };

  const syncTime = () => {
    const date = new Date();
    const epoch = Math.floor(date.getTime() / 1000);
    const timezoneOffset = -date.getTimezoneOffset();
    void runConfirmedControl(
      `T:${epoch},${timezoneOffset}`,
      (state) => state.time.valid && state.time.source === "phone",
      "已用手機時間校準 ESP32-C3",
    );
  };

  const scheduleWake = async () => {
    const date = new Date();
    const epoch = Math.floor(date.getTime() / 1000);
    const synced = await runConfirmedControl(`T:${epoch},${-date.getTimezoneOffset()}`,
      (state) => state.time.valid, "時間已同步");
    if (!synced || status !== "connected") return;
    const [hours, minutes] = wakeTime.split(":").map(Number);
    const target = new Date();
    target.setHours(hours, minutes, 0, 0);
    if (target.getTime() <= Date.now()) target.setDate(target.getDate() + 1);
    const alarm = Math.floor(target.getTime() / 1000);
    await runConfirmedControl(`H:${alarm}`, (state) => state.wakeAlarmEpoch === alarm,
      "喚醒時間已儲存到眼罩");
  };

  const displayedTime = useMemo(() => {
    if (!deviceState.time.valid) return formatClock(now);
    const elapsed = Math.max(0, Math.floor((now.getTime() - clockAnchor.receivedAt) / 1000));
    return formatClock(new Date((clockAnchor.epoch + elapsed) * 1000));
  }, [clockAnchor.epoch, clockAnchor.receivedAt, deviceState.time.valid, now]);

  const connectionLabel =
    status === "connected" ? "已連線" : status === "connecting" ? "連線中" : status === "unsupported" ? "不支援" : "未連線";
  const isWorn = lightingReady(deviceState);
  const brightnessLimit = MODE_BRIGHTNESS_LIMITS[deviceState.mode];
  const visibleBrightness = Math.max(7, Math.min(deviceState.brightness, brightnessLimit));
  const powerRemapped = deviceState.powerScalePercent < 100;
  const wakeProgressPercent = Math.min(
    100,
    Math.max(0, deviceState.wakeProgress * 100),
  );

  return (
    <main>
      <header className="topbar">
        <a className="brand" href="#top" aria-label="AuraWake 首頁">
          <span className="brand-mark" aria-hidden="true">A</span>
          <span><strong>AuraWake</strong><small>SMART SLEEP MASK</small></span>
        </a>
        <div className="top-status">
          <span className={`status-dot ${status}`} aria-hidden="true" />
          <span>{connectionLabel}</span>
          <time>{displayedTime}</time>
        </div>
      </header>

      <section className="hero" id="top">
        <div className="hero-copy">
          <p className="eyebrow">ESP32-C3 · BLE CONTROL</p>
          <h1>讓光，溫柔地<br /><em>叫醒你。</em></h1>
          <p className="lead">透過手機藍牙控制 160 顆 COB LED，調整自然喚醒、舒適護眼與四色情境光。</p>
          <div className="connection-actions">
            <button className="primary" onClick={connect} disabled={status === "connecting" || status === "unsupported"}>
              <span aria-hidden="true">ᛒ</span>
              {status === "connected" ? "中斷連線" : status === "connecting" ? "正在連線…" : "連線眼罩"}
            </button>
            <span className="device-name">{deviceName}</span>
          </div>
          <p className="notice" role="status">{notice}</p>
        </div>
        <div className="orbital" aria-hidden="true">
          <div className="orbit orbit-one" />
          <div className="orbit orbit-two" />
          <div className={`mask-visual mode-${deviceState.mode} ${deviceState.mode === "mood" && deviceState.moodBreathing ? "is-breathing" : ""}`}>
            <span className="mask-light" />
          </div>
          <span className="orbit-label label-one">160 LED</span>
          <span className="orbit-label label-two">BLE</span>
        </div>
      </section>

      <section className="control-shell" aria-labelledby="mode-heading"
        onTouchStart={(event) => {
          if ((event.target as HTMLElement).closest("input, button, a, select, textarea, [role=slider]")) {
            pageSwipeStart.current = null;
            return;
          }
          const touch = event.touches[0];
          pageSwipeStart.current = touch ? { x: touch.clientX, y: touch.clientY } : null;
        }}
        onTouchEnd={(event) => {
          const start = pageSwipeStart.current;
          pageSwipeStart.current = null;
          const touch = event.changedTouches[0];
          if (!start || !touch) return;
          const dx = touch.clientX - start.x;
          const dy = touch.clientY - start.y;
          if (Math.abs(dx) >= 60 && Math.abs(dx) > Math.abs(dy) * 1.4) {
            setActiveTab(dx < 0 ? "sleep" : "wake");
          }
        }}
        onTouchCancel={() => { pageSwipeStart.current = null; }}>
        <div className="section-heading">
          <div><p className="eyebrow">WAKE / SLEEP</p><h2 id="mode-heading">喚醒與睡前燈光</h2></div>
          <span className="live-chip"><i />即時控制</span>
        </div>

        <div className="function-tabs" role="tablist" aria-label="眼罩功能分頁">
          {(["wake", "sleep"] as const).map((tab) => (
            <button key={tab} id={`tab-${tab}`} type="button" role="tab"
              aria-selected={activeTab === tab} aria-controls="function-panel"
              tabIndex={activeTab === tab ? 0 : -1}
              className={activeTab === tab ? "active" : ""}
              onClick={() => setActiveTab(tab)}
              onKeyDown={(event) => {
                if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
                  event.preventDefault();
                  const next = tab === "wake" ? "sleep" : "wake";
                  setActiveTab(next);
                  document.getElementById(`tab-${next}`)?.focus();
                }
              }}>
              <span>{tab === "wake" ? "☀ 定時喚醒" : "☾ 睡前燈光"}</span>
              <small>{tab === "wake" ? "獨立排程" : "舒適光・心情光"}</small>
            </button>
          ))}
        </div>
        <p className="tab-hint">左右滑動內容空白處或點選分頁切換；調亮度不會切頁。</p>
        <p className="alarm-badge" role="status">{deviceState.wakeAlarmRunning
          ? "☀ 正在喚醒：此時長按關燈會停止這次喚醒。"
          : deviceState.wakeAlarmEpoch > 0
            ? `☀ 喚醒已設定：${new Date(deviceState.wakeAlarmEpoch * 1000).toLocaleString("zh-TW")}。關閉睡前燈光不會取消。`
            : "尚未設定喚醒；請在定時喚醒分頁儲存起床時間。"}</p>
        <div id="function-panel" role="tabpanel" aria-labelledby={`tab-${activeTab}`}>
        <div className={`mode-grid ${activeTab === "wake" ? "wake-mode-grid" : "sleep-mode-grid"}`}>
          {modeDetails.filter((mode) => activeTab === "wake" ? mode.id === "wake" : mode.id !== "wake").map((mode) => (
            <button
              key={mode.id}
              className={`mode-card ${deviceState.mode === mode.id ? "active" : ""}`}
              onClick={() => selectMode(mode.id)}
              disabled={status !== "connected" || (mode.id !== "off" && !isWorn)}
            >
              <span className="mode-icon" aria-hidden="true">{mode.icon}</span>
              <strong>{mode.id === "wake" ? "立即預覽日出" : mode.id === "off" ? deviceState.mode === "wake" ? "停止目前喚醒" : "關閉睡前燈光" : mode.title}</strong>
              <small>{mode.id === "wake" ? "立即播放，不等於設定起床時間" : mode.id === "off" && !deviceState.wakeAlarmRunning ? "保留已設定的喚醒" : mode.caption}</small>
            </button>
          ))}
        </div>

        <div className="settings-grid">
          {activeTab === "wake" && <article className="panel main-panel">
            <PanelTitle index="☀" title="定時喚醒" subtitle="起床前 20 分鐘開始：15 分鐘模擬日出，再保持 5 分鐘白天光。" />
            <label htmlFor="wake-time">最終起床時間</label>
            <input id="wake-time" type="time" value={wakeTime} onChange={(event) => setWakeTime(event.target.value)} disabled={status !== "connected"} />
            <p className="info-note">從全滅開始，光球依序跑過第 1～160 顆，每圈約 15 秒；尚未經過的燈不亮，經過後留下較暗且持續亮著的尾光。每圈逐步加亮、轉向白天色，15 分鐘後維持白天光，直到關燈或拿掉眼罩。起床時間已過會設定為明天。</p>
            <button className="secondary" disabled={status !== "connected" || !wakeTime} onClick={() => void scheduleWake()}>儲存喚醒時間</button>
            {deviceState.wakeAlarmEpoch > 0 && <>
              <p>起床：{new Date(deviceState.wakeAlarmEpoch * 1000).toLocaleString("zh-TW")}<br />
                開始日出：{new Date((deviceState.wakeAlarmEpoch - (deviceState.wakeMinutes + 5) * 60) * 1000).toLocaleString("zh-TW")}<br />
                {deviceState.wakeAlarmRunning ? "日出進行中／完成後持續亮燈" : "等待開始（請保持供電並配戴眼罩）"}</p>
              <button className="secondary" disabled={status !== "connected"} onClick={() => void runConfirmedControl("H:0", (state) => state.wakeAlarmEpoch === 0, "已取消定時喚醒")}>取消定時喚醒</button>
            </>}
            <p className="info-note">儲存排程不會關閉睡前燈光。尚未開始喚醒時，長按只關掉當下燈光，不取消排程。設定後可關閉網頁；C3 若斷電重開，需重新同步手機時間。</p>
          </article>}
          <article className="panel main-panel">
            {activeTab === "wake" && deviceState.mode === "wake" && (
              <>
                <PanelTitle index="01" title="自然喚醒" subtitle="光球逐顆前進，留下不熄滅的尾光；每圈逐步加亮、轉向白天色。" />
                <p className="info-note">15 分鐘日出 · 每圈約 15 秒 · 第 160 顆接回第 1 顆不額外停頓。完成後保持白天光，起床前預留 5 分鐘。觸控滑動只調整整體亮度，長按可關燈。</p>
                <div className="progress-row"><span>喚醒進度</span><strong>{wakeProgressPercent.toFixed(1)}%</strong></div>
                <div className="progress-track"><span style={{ width: `${wakeProgressPercent}%` }} /></div>
                <button
                  className="secondary"
                  disabled={!isWorn || status !== "connected"}
                  onClick={() => void runConfirmedControl("R", (state) => state.mode === "wake", "喚醒循環已重新開始", true)}
                >重新開始循環</button>
                <button className="secondary" disabled={status !== "connected"}
                  onClick={() => selectMode("off")}>停止目前喚醒</button>
              </>
            )}

            {activeTab === "sleep" && deviceState.mode === "eye" && (
              <>
                <PanelTitle index="02" title="舒適護眼" subtitle="限制亮度並慢速淡入，減少近距離眩光。" />
                <Range label="光色溫度" value={deviceState.eyeKelvin} min={2700} max={5000} step={100} suffix=" K" onChange={(value) => {
                  queueSettings({ eyeKelvin: value });
                }} onCommit={(value) => {
                  queueSettings({ eyeKelvin: value });
                }} disabled={!isWorn || status !== "connected"} />
                <div className="temperature-scale"><span>暖黃</span><i /><span>自然白</span></div>
                <p className="info-note">RGB LED 可模擬舒適色溫，但不等同高演色性醫療或專業護眼燈具。</p>
              </>
            )}

            {activeTab === "sleep" && deviceState.mode === "mood" && (
              <>
                <PanelTitle index="03" title="心情光線" subtitle="挑選情境色，再選擇恆亮或柔和呼吸。" />
                <div className="palette-grid">
                  {palettes.map((palette, index) => (
                    <button
                      key={palette.name}
                      className={`palette ${deviceState.moodPalette === index ? "active" : ""}`}
                      disabled={!isWorn || status !== "connected"}
                      onClick={() => queueSettings({ moodPalette: index })}
                    >
                      <span style={{ background: palette.color }} /><small>{palette.name}</small>
                    </button>
                  ))}
                </div>
                <Range label="顏色深淺" value={deviceState.moodShade} min={0} max={100} suffix="%" onChange={(value) => {
                  queueSettings({ moodShade: value });
                }} onCommit={(value) => {
                  queueSettings({ moodShade: value });
                }} disabled={!isWorn || status !== "connected"} />
                <div className="effect-control">
                  <div className="effect-heading">
                    <span>燈光效果</span>
                    <small>{deviceState.moodBreathing ? "約 4 秒一次柔和明暗循環" : "維持目前顏色與亮度"}</small>
                  </div>
                  <div className="effect-options" role="group" aria-label="心情光燈光效果">
                    <button
                      type="button"
                      className={!deviceState.moodBreathing ? "active" : ""}
                      aria-pressed={!deviceState.moodBreathing}
                      disabled={!isWorn || status !== "connected"}
                      onClick={() => queueSettings({ moodBreathing: false })}
                    >
                      <span aria-hidden="true">●</span>
                      <strong>恆亮</strong>
                    </button>
                    <button
                      type="button"
                      className={deviceState.moodBreathing ? "active" : ""}
                      aria-pressed={deviceState.moodBreathing}
                      disabled={!isWorn || status !== "connected"}
                      onClick={() => queueSettings({ moodBreathing: true })}
                    >
                      <span className="breath-symbol" aria-hidden="true">◉</span>
                      <strong>呼吸</strong>
                    </button>
                  </div>
                </div>
              </>
            )}

            {activeTab === "sleep" && deviceState.mode === "off" && (
              <div className="off-state">
                <span aria-hidden="true">○</span>
                <PanelTitle index="00" title="睡前燈光已關閉" subtitle="已設定的喚醒仍會按時啟動；長按可重新開啟睡前燈光。" />
              </div>
            )}
            {activeTab === "wake" && deviceState.mode !== "wake" && (
              <PanelTitle index="☀" title={deviceState.wakeAlarmEpoch > 0 ? "等待喚醒開始" : "設定你的起床時間"}
                subtitle="舒適光、心情光與睡前關燈不會取消喚醒。只有取消排程，或喚醒已開始後手動停止，才會結束這次喚醒。" />
            )}
            {activeTab === "sleep" && deviceState.mode === "wake" && (
              <PanelTitle index="☀" title="目前正在播放喚醒光" subtitle="切換舒適光、心情光或手動關燈會停止目前喚醒；只切換分頁不影響眼罩。" />
            )}
          </article>

          <aside className="panel side-panel">
            <PanelTitle index="MASTER" title="主亮度" subtitle="最低 7%，避免起始光球不亮；完全熄燈請選擇關閉燈光。" />
            <div className="brightness-value"><strong>{visibleBrightness}</strong><span>%</span></div>
            <Range label={deviceState.mode === "eye" ? "亮度（舒適光最高 45%）" : deviceState.mode === "mood" ? "亮度（心情光最高 80%）" : "亮度"} hideValue value={visibleBrightness} min={7} max={brightnessLimit} suffix="%" onChange={(value) => {
              queueSettings({ brightness: value });
            }} onCommit={(value) => {
              queueSettings({ brightness: value });
            }} disabled={!isWorn || status !== "connected"} />
            <div className="metric-list">
              <Metric label="預估電流" value={`${deviceState.estimatedCurrentMa || 0} mA`} />
              <Metric label="安全映射" value={`${deviceState.powerScalePercent || 0}%${powerRemapped ? ` · ${deviceState.currentLimitMa} mA` : ""}`} good={status === "connected"} />
              <Metric label="配戴狀態" value={!deviceState.proximityReady ? "感測器異常" : isWorn ? "已戴上" : "待機"} good={isWorn} />
              <Metric label="滑動控制" value={!deviceState.sliderReady ? "未偵測" : deviceState.sliderPosition >= 0 ? `位置 ${deviceState.sliderPosition}` : "已連線"} good={deviceState.sliderReady} />
              <Metric label="LED 狀態" value={deviceState.ledReady && deviceState.lastLedWriteOk ? "正常" : status === "connected" ? "請檢查" : "待連線"} good={deviceState.ledReady && deviceState.lastLedWriteOk} />
            </div>
            {powerRemapped && <p className="limit-note">LED 已依 {deviceState.currentLimitMa} mA 安全上限重新映射；亮度滑桿全段仍有效。</p>}
          </aside>
        </div>
        </div>
      </section>

      <section className="utility-grid">
        <article className="utility-card">
          <p className="eyebrow">TIME CALIBRATION</p>
          <h2>時間校準器</h2>
          <div className="clock-large">{displayedTime}</div>
          <p>{deviceState.time.valid ? `ESP32 時間來源：${deviceState.time.source}` : "尚未把手機時間寫入 ESP32-C3。"}</p>
          <button className="secondary" disabled={status !== "connected"} onClick={syncTime}>使用手機時間校準</button>
        </article>
        <article className="utility-card safety-card">
          <p className="eyebrow">DEVICE CHECK</p>
          <h2>硬體檢查</h2>
          <p>以低亮度依序測試紅、綠、藍、暖白，確認 160 顆 LED 的資料方向與供電。</p>
          <button
            className="secondary"
            disabled={!isWorn || deviceState.selfTestActive || status !== "connected"}
            onClick={() => void runConfirmedControl("X", (state) => state.selfTestActive, "LED 自我測試已啟動", true)}
          >{deviceState.selfTestActive ? "測試進行中…" : "執行 LED 自我測試"}</button>
          <small>離臉測試時請遮住紅外線感測面，並確認外接 5V LED 電源與 C3 已共地。</small>
        </article>
      </section>

      <footer>
        <span>AuraWake Prototype · ESP32-C3</span>
        <span>建議使用 Android Chrome；iPhone Safari 不支援 Web Bluetooth。</span>
      </footer>
    </main>
  );
}

function PanelTitle({ index, title, subtitle }: { index: string; title: string; subtitle: string }) {
  return <div className="panel-title"><span>{index}</span><div><h3>{title}</h3><p>{subtitle}</p></div></div>;
}

function Range({ label, value, min, max, step = 1, suffix, hideValue = false, disabled = false, onChange, onCommit }: {
  label: string;
  value: number;
  min: number;
  max: number;
  step?: number;
  suffix: string;
  hideValue?: boolean;
  disabled?: boolean;
  onChange: (value: number) => void;
  onCommit: (value: number) => void;
}) {
  const inputId = useId();
  const progress = ((value - min) / (max - min)) * 100;
  const adjust = (direction: -1 | 1) => {
    const next = Math.min(max, Math.max(min, value + direction * step));
    onCommit(next);
  };
  const commitKeyboardValue = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown"].includes(event.key)) {
      onCommit(Number(event.currentTarget.value));
    }
  };
  return (
    <div className="range-control">
      <div className="range-label"><label htmlFor={inputId}>{label}</label>{!hideValue && <output>{value}{suffix}</output>}</div>
      <div className="range-stepper">
        <button type="button" className="range-step-button" onClick={() => adjust(-1)} disabled={disabled || value <= min} aria-label={`減少${label}`}>−</button>
        <input id={inputId} type="range" value={value} min={min} max={max} step={step} disabled={disabled}
          onChange={(event) => {
            const next = Number(event.target.value);
            onChange(next);
          }}
          onPointerUp={(event) => onCommit(Number(event.currentTarget.value))}
          onPointerCancel={(event) => onCommit(Number(event.currentTarget.value))}
          onKeyUp={commitKeyboardValue}
          style={{ "--range-progress": `${progress}%` } as React.CSSProperties} />
        <button type="button" className="range-step-button" onClick={() => adjust(1)} disabled={disabled || value >= max} aria-label={`增加${label}`}>＋</button>
      </div>
    </div>
  );
}

function Metric({ label, value, good = false }: { label: string; value: string; good?: boolean }) {
  return <div className="metric"><span>{label}</span><strong className={good ? "good" : ""}>{value}</strong></div>;
}
