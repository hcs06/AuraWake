import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'art.dart';
import 'components.dart';
import 'controller.dart';
import 'protocol.dart';

Future<void> devicesPanel(
  BuildContext context,
  Control c, {
  bool scan = false,
}) async {
  if (scan && !c.searching && !c.connecting && !c.linked) c.scan();
  await showPanel<void>(context, DeviceSheet(c));
  await c.stopScan();
}

class DeviceSheet extends StatelessWidget {
  const DeviceSheet(this.c, {super.key});
  final Control c;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final active = c.linked;
      final busy = c.connecting || c.searching;
      final id = c.lastId;
      return MotionSwap(
        (active, busy, c.connecting),
        Sheet('連接眼罩', [
          Center(
            child: MaskStudio(
              c.online ? c.state : const MaskState(),
              width: 190,
            ),
          ),
          const SizedBox(height: 20),
          if (active) ...[
            Surface(
              child: ActionRow(
                Icons.bluetooth_connected_rounded,
                'AuraWake-C3',
                detail: c.state.worn ? '已配戴' : '未配戴',
                trailing: const Icon(Icons.check_circle_rounded, color: accent),
              ),
            ),
            space,
            MainButton('中斷連線', () => c.disconnect()),
          ] else ...[
            if (c.problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  c.problem!,
                  textAlign: TextAlign.center,
                  style: type(16, color: secondary, weight: FontWeight.w500),
                ),
              ),
            if (c.settingsTarget != null && c.problem != null)
              TextButton(onPressed: c.settings, child: const Text('開啟系統設定')),
            if (id != null && !c.devices.contains(id) && !c.connecting) ...[
              Surface(
                child: ActionRow(
                  Icons.bluetooth_rounded,
                  'AuraWake-C3',
                  detail: '上次連線 · ${id.substring(id.length - 5)}',
                  onTap: () => c.connect(id),
                ),
              ),
              space,
            ],
            if (!c.connecting)
              for (final device in c.devices) ...[
                Surface(
                  child: ActionRow(
                    Icons.bluetooth_rounded,
                    'AuraWake-C3',
                    detail: device.substring(device.length - 5),
                    onTap: () => c.connect(device),
                  ),
                ),
                space,
              ],
            MainButton(
              c.connecting
                  ? '正在連接'
                  : c.searching
                  ? '正在搜尋'
                  : '搜尋附近的眼罩',
              busy ? null : c.scan,
              pending: busy,
              icon: Icons.bluetooth_searching_rounded,
            ),
            if (busy)
              TextButton(
                onPressed: c.connecting
                    ? () => c.disconnect(showDemo: true)
                    : c.stopScan,
                child: const Text('取消'),
              ),
          ],
          if (!busy && (!c.demo || c.problem != null || c.devices.isEmpty)) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: () async {
                if (!c.demo) await c.disconnect(showDemo: true);
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(
                c.demo ? '繼續展示模式' : '切換至展示模式',
                style: type(16, color: accent),
              ),
            ),
          ],
        ]),
        alignment: Alignment.bottomCenter,
      );
    },
  );
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet(this.c, {super.key});
  final Control c;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final s = c.state;
      return Sheet('眼罩設定', [
        Surface(
          child: Column(
            children: [
              ActionRow(
                Icons.bluetooth_rounded,
                c.linked ? 'AuraWake-C3' : '連接眼罩',
                detail: c.linked
                    ? '已連線'
                    : c.connecting
                    ? '連接中'
                    : c.demo
                    ? '展示模式'
                    : '尚未連線',
                onTap: () => devicesPanel(context, c),
              ),
              ActionRow(
                Icons.sync_rounded,
                '自動重新連線',
                trailing: Switch(value: c.autoLink, onChanged: c.setAuto),
              ),
              if (c.linked) ...[
                ActionRow(
                  CupertinoIcons.clock,
                  '同步手機時間',
                  detail: s.synced ? '已校時' : '尚未校時',
                  onTap: c.busy
                      ? null
                      : () async {
                          final ok = await c.sync();
                          if (ok && context.mounted) {
                            await showPanel<void>(
                              context,
                              Sheet('時間已同步', [
                                Text(
                                  hhmm(c.now()),
                                  style: type(38),
                                  textAlign: TextAlign.center,
                                ),
                                space,
                              ]),
                            );
                          }
                        },
                ),
              ],
              if (c.lastId != null) ...[
                ActionRow(
                  CupertinoIcons.trash,
                  '忘記眼罩',
                  danger: true,
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        elevation: 0,
                        backgroundColor: panel,
                        shadowColor: Colors.transparent,
                        surfaceTintColor: Colors.transparent,
                        title: const Text('忘記這副眼罩？'),
                        content: const Text('之後需要重新搜尋。眼罩裡的排程會保留。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(d),
                            child: const Text('取消'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(d, true),
                            child: const Text('忘記'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await c.disconnect(showDemo: c.demo, forget: true);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        space,
        Surface(
          child: Column(
            children: [
              ActionRow(
                CupertinoIcons.play_rectangle,
                '展示模式',
                detail: '只模擬眼罩燈光，手機鬧鐘仍會響鈴。',
                trailing: Switch(
                  value: c.demo,
                  onChanged: c.connecting
                      ? null
                      : (v) async {
                          if (v) {
                            await c.disconnect(showDemo: true);
                          } else {
                            await devicesPanel(context, c, scan: true);
                          }
                        },
                ),
              ),
              if (c.demo) ...[
                ActionRow(
                  Icons.bluetooth_connected_rounded,
                  '模擬連線',
                  trailing: Switch(
                    value: c.sim.connected,
                    onChanged: c.simulateLink,
                  ),
                ),
                ActionRow(
                  CupertinoIcons.eye,
                  '模擬配戴',
                  trailing: Switch(
                    value: s.worn,
                    onChanged: c.sim.connected ? c.wear : null,
                  ),
                ),
              ],
            ],
          ),
        ),
        space,
        Surface(
          child: Column(
            children: [
              ActionRow(
                CupertinoIcons.hand_draw,
                '觸控手勢',
                onTap: () => showPanel<void>(
                  context,
                  const Sheet('觸控手勢', [
                    Surface(
                      child: Column(
                        children: [
                          ActionRow(
                            CupertinoIcons.arrow_left_right,
                            '左右滑動',
                            detail: '調整亮度，每次 2%',
                          ),
                          ActionRow(
                            CupertinoIcons.hand_point_right,
                            '輕點一下',
                            detail: '心情光切換恆亮與呼吸',
                          ),
                          ActionRow(
                            Icons.touch_app_outlined,
                            '輕點兩下',
                            detail: '心情光切換下一種顏色',
                          ),
                          ActionRow(
                            Icons.touch_app_outlined,
                            '輕點三下',
                            detail: '切換舒適光與心情光',
                          ),
                          ActionRow(
                            CupertinoIcons.power,
                            '長按一秒',
                            detail: '開啟或關閉燈光',
                          ),
                        ],
                      ),
                    ),
                    space,
                    Text(
                      '開啟睡眠鎖後，關燈會鎖定觸控。長按 3 秒解鎖，放開後再操作。喚醒時自動解鎖，僅支援滑動調整亮度與長按關燈。',
                    ),
                  ]),
                ),
              ),
              ActionRow(
                CupertinoIcons.waveform_path_ecg,
                '裝置狀態',
                onTap: () => showPanel<void>(context, Diagnostics(c)),
              ),
            ],
          ),
        ),
      ]);
    },
  );
}

class Diagnostics extends StatelessWidget {
  const Diagnostics(this.c, {super.key});
  final Control c;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final s = c.state;
      return Sheet(c.demo ? '展示狀態' : '裝置狀態', [
        Surface(
          child: Column(
            children: [
              ActionRow(
                Icons.bluetooth_rounded,
                '連線',
                trailing: Text(c.online ? '已連線' : '已離線'),
              ),
              if (c.online) ...[
                ActionRow(
                  CupertinoIcons.eye,
                  '配戴感測器',
                  trailing: Text(
                    !s.sensor
                        ? '異常'
                        : s.worn
                        ? '已配戴'
                        : '未配戴',
                  ),
                ),
                ActionRow(
                  CupertinoIcons.lightbulb,
                  '燈條',
                  trailing: Text(
                    !s.led
                        ? '異常'
                        : s.lit
                        ? '已開啟'
                        : '已關閉',
                  ),
                ),
                ActionRow(
                  CupertinoIcons.clock,
                  '眼罩時間',
                  trailing: Text(
                    s.synced
                        ? hhmm(
                            DateTime.fromMillisecondsSinceEpoch(s.clock * 1000),
                          )
                        : '待校時',
                  ),
                ),
                if (!c.demo) ...[
                  ActionRow(
                    CupertinoIcons.bolt,
                    '估算電流',
                    trailing: Text('${s.estimatedMa} mA'),
                  ),
                ],
              ],
            ],
          ),
        ),
        if (c.log.isNotEmpty) ...[
          space,
          Text('操作紀錄', style: type(18)),
          space,
          ...c.log.map(
            (event) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                event,
                style: type(15, color: secondary, weight: FontWeight.w500),
              ),
            ),
          ),
        ],
      ]);
    },
  );
}
