import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingmanxia/net/update_download_manager.dart';
import 'package:xingmanxia/net/update_checker.dart';

/// Windows 更新安装链回归：可见安装页 + 提前退出反馈 + 首次静默安装。
void main() {
  test('Windows 安装器不传 /S，/D 是最后一个参数', () {
    final args = UpdateDownloadManager.windowsInstallerArgs(r'C:\Apps\XingManXia');
    expect(args, [r'D:\C:\Apps\XingManXia'].map((_) => r'/D=C:\Apps\XingManXia'));
    expect(args.contains('/S'), isFalse,
        reason: '用户必须能看到安装页面，不能再静默下载后「什么都没发生」');
    expect(args.last, r'/D=C:\Apps\XingManXia');
  });

  test('安装器提前退出会留下可见错误，不直接退出 App', () {
    final src = File('lib/net/update_download_manager.dart').readAsStringSync();
    expect(src.contains('process.exitCode'), isTrue);
    expect(src.contains('安装器未能打开'), isTrue);
    expect(src.contains('即将打开安装页面，请按提示完成安装'), isTrue);
  });

  test('NSIS 首次安装无旧目录时也允许继续', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    expect(nsi.contains(r'IfFileExists "$INSTDIR\*.*" 0 f2_old_moved'), isTrue,
        reason: '没有旧安装目录不是「应用仍在后台运行」；首次安装必须跳过备份');
    expect(nsi.contains('Section -Post'), isTrue);
    expect(nsi.contains(r'${PRODUCT_EXE}'), isTrue,
        reason: '安装成功后仍应启动新版');
  });

  test('Windows 资产兜底不会选中 SHA256SUMS / BUILD_INFO', () {
    final picked = UpdateChecker.pickAssetForPlatform(
      [
        {'name': 'SHA256SUMS.windows', 'browser_download_url': 'https://x/sums'},
        {'name': 'BUILD_INFO.windows.txt', 'browser_download_url': 'https://x/info'},
        {'name': 'xingmanxia-windows-1.6.0.zip', 'browser_download_url': 'https://x/zip'},
      ],
      platformKey: 'windows',
      prefer: '.exe',
    );
    expect(picked?.name, endsWith('.zip'));
    expect(picked?.url, 'https://x/zip');
  });

  test('206 缺少 Content-Range 也不能盲目续传', () {
    final src = File('lib/net/update_download_manager.dart').readAsStringSync();
    expect(src.contains('res.statusCode == 206 && received > 0 && crStart != received'),
        isTrue);
  });

  test('NSIS 显式 Unicode，中文安装路径不交给默认值猜', () {
    final nsi = File('windows/installer.nsi').readAsStringSync();
    expect(nsi.contains('Unicode true'), isTrue);
    expect(nsi.contains('\nUnicode true ——'), isFalse,
        reason: 'Unicode 必须是指令行，不能插进注释中间形成坏语法');
  });
}
